use serde_json::Value;
use sha2::{Digest, Sha256};
use std::collections::HashSet;
use std::fs;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use uuid::Uuid;
use zip::write::SimpleFileOptions;

use crate::models::AppError;
use crate::services::project::load::{
    MAX_ARCHIVE_ENTRIES, MAX_PROJECT_JSON_BYTES, MAX_UNCOMPRESSED_TOTAL_BYTES,
    check_archive_budget,
};

/// Record what actually arrived when a package cannot be read. Without this the
/// only record is that the zip was unreadable, which cannot tell a truncated
/// upload from a scrambled one.
fn log_unreadable_package(path: &Path, error: &zip::result::ZipError) {
    let bytes = fs::read(path).unwrap_or_default();
    let head_hex: String = bytes.iter().take(16).map(|b| format!("{b:02x}")).collect();
    let mut hasher = Sha256::new();
    hasher.update(&bytes);
    let sha256 = format!("{:x}", hasher.finalize());
    tracing::error!(
        module = "ProjectImport",
        size = bytes.len(),
        sha256 = %sha256,
        head_hex = %head_hex,
        error = %error,
        "IMPORT_PACKAGE_UNREADABLE"
    );
}

pub fn extract_project_metadata_from_zip(
    path: &PathBuf,
) -> Result<(String, serde_json::Value), AppError> {
    let file = fs::File::open(path).map_err(AppError::IoError)?;
    /* A body that will not open as a zip is an incomplete upload, not a server
    fault: say so in a way the client can show the user. */
    let mut archive = zip::ZipArchive::new(file).map_err(|e| {
        log_unreadable_package(path, &e);
        AppError::CorruptUpload(format!(
            "the project package could not be read ({e}). Re-send the package."
        ))
    })?;
    let mut json_file = archive.by_name("project.json").map_err(|_| {
        AppError::CorruptUpload(
            "the project package has no project.json. Re-send the package.".to_string(),
        )
    })?;
    /* `project.json` is read whole, so its declared size is checked before the
    read and the read itself is capped: a package declaring a 4 GB
    `project.json` would otherwise be an allocation the server cannot refuse. */
    if json_file.size() > MAX_PROJECT_JSON_BYTES {
        return Err(AppError::CorruptUpload(
            "the project package's project.json is too large. Re-send the package.".to_string(),
        ));
    }
    let mut json_str = String::new();
    (&mut json_file)
        .take(MAX_PROJECT_JSON_BYTES + 1)
        .read_to_string(&mut json_str)
        .map_err(AppError::IoError)?;
    if json_str.len() as u64 > MAX_PROJECT_JSON_BYTES {
        return Err(AppError::CorruptUpload(
            "the project package's project.json is too large. Re-send the package.".to_string(),
        ));
    }
    let data: serde_json::Value =
        serde_json::from_str(&json_str).map_err(|e| AppError::InternalError(e.to_string()))?;
    let id_raw = data
        .get("id")
        .and_then(|v| v.as_str())
        .map(|s| s.to_string())
        .unwrap_or_else(|| Uuid::new_v4().to_string());

    let id = crate::api::utils::sanitize_id(&id_raw)
        .map_err(|e| AppError::ValidationError(format!("Invalid project ID in ZIP: {}", e)))?;

    Ok((id, data))
}

/// Extracts a project archive into `project_dir` under the shared archive budget.
///
/// Import reached this function without the budget the save/load path applies,
/// so a small crafted archive could unpack to any size and fill the disk in one
/// request. The declared sizes are now checked before a single byte is written.
pub fn extract_zip_to_project_dir(zip_path: &Path, project_dir: &Path) -> Result<(), String> {
    extract_zip_to_project_dir_with_limits(
        zip_path,
        project_dir,
        MAX_ARCHIVE_ENTRIES,
        MAX_UNCOMPRESSED_TOTAL_BYTES,
    )
}

/// Same as [`extract_zip_to_project_dir`] with explicit limits, so the guard can
/// be tested without building a multi-gigabyte archive.
pub fn extract_zip_to_project_dir_with_limits(
    zip_path: &Path,
    project_dir: &Path,
    max_entries: usize,
    max_total_bytes: u64,
) -> Result<(), String> {
    let file = fs::File::open(zip_path).map_err(|e| e.to_string())?;
    let mut archive = zip::ZipArchive::new(file).map_err(|e| e.to_string())?;

    let mut declared_sizes = Vec::with_capacity(archive.len().min(max_entries.saturating_add(1)));
    for i in 0..archive.len() {
        if let Ok(entry) = archive.by_index_raw(i) {
            declared_sizes.push(entry.size());
        }
    }
    check_archive_budget(declared_sizes.into_iter(), max_entries, max_total_bytes)?;

    for i in 0..archive.len() {
        let mut file = archive.by_index(i).map_err(|e| e.to_string())?;
        let outpath = match file.enclosed_name() {
            Some(path) => {
                let mut safe_path = project_dir.to_path_buf();
                for component in path.components() {
                    if let std::path::Component::Normal(name) = component
                        && let Some(name_str) = name.to_str()
                    {
                        let sanitized = crate::api::utils::sanitize_filename(name_str)
                            .map_err(|e| format!("Invalid path component: {}", e))?;
                        safe_path.push(sanitized);
                    }
                    // Any other component kind is already handled by enclosed_name
                }
                safe_path
            }
            None => continue,
        };

        if file.is_dir() {
            fs::create_dir_all(&outpath).map_err(|e| e.to_string())?;
        } else {
            if let Some(p) = outpath.parent()
                && !p.exists()
            {
                fs::create_dir_all(p).map_err(|e| e.to_string())?;
            }
            let mut outfile = fs::File::create(&outpath).map_err(|e| e.to_string())?;
            std::io::copy(&mut file, &mut outfile).map_err(|e| e.to_string())?;
        }
    }
    Ok(())
}

pub fn create_project_zip_sync(
    zip_path: PathBuf,
    project_json: String,
    summary_content: String,
    temp_images: Vec<(String, PathBuf)>,
    project_path: Option<PathBuf>,
) -> Result<(), std::io::Error> {
    let file = fs::File::create(&zip_path)?;
    let mut zip = zip::ZipWriter::new(file);
    let options = SimpleFileOptions::default()
        .compression_method(zip::CompressionMethod::Stored)
        .unix_permissions(0o755);
    zip.start_file("project.json", options)?;
    zip.write_all(project_json.as_bytes())?;
    zip.start_file("summary.txt", options)?;
    zip.write_all(summary_content.as_bytes())?;
    let mut written_files = HashSet::new();
    for (filename, path) in temp_images {
        zip.start_file(format!("images/{}", filename), options)?;
        let mut f = fs::File::open(&path)?;
        std::io::copy(&mut f, &mut zip)?;
        written_files.insert(filename);
        let _ = fs::remove_file(path);
    }
    if let Some(session_path) = project_path {
        let project_val: Value = serde_json::from_str(&project_json).map_err(|e| {
            std::io::Error::new(
                std::io::ErrorKind::InvalidData,
                format!("Invalid project JSON while packaging zip: {}", e),
            )
        })?;

        let referenced_files = super::reference::collect_referenced_project_files(&project_val);
        for safe_filename in referenced_files {
            if written_files.contains(&safe_filename) {
                continue;
            }

            let img_subdir = session_path.join("images").join(&safe_filename);
            let root_path = session_path.join(&safe_filename);
            let source_path = if img_subdir.exists() {
                Some(img_subdir)
            } else if root_path.exists() {
                Some(root_path)
            } else {
                None
            };

            if let Some(path) = source_path {
                zip.start_file(format!("images/{}", safe_filename), options)?;
                let mut f = fs::File::open(path)?;
                std::io::copy(&mut f, &mut zip)?;
                written_files.insert(safe_filename);
            }
        }
    }
    zip.finish()?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    use std::io::Write;
    use tempfile::tempdir;

    #[test]
    fn truncated_upload_reports_an_incomplete_upload() {
        /* The CI failure this covers: a body that is not a readable zip came
        back as 500 "Zip Compression Failed", the client retried, and the
        user was told nothing useful. */
        let tmp = tempdir().expect("failed to create temp directory");
        let path = tmp.path().join("truncated.vt.zip");
        let mut file = fs::File::create(&path).expect("failed to create file");
        file.write_all(b"PK\x03\x04 not a real archive")
            .expect("failed to write");
        file.sync_all().expect("failed to sync");

        let error = extract_project_metadata_from_zip(&path).expect_err("must not parse");
        match error {
            AppError::CorruptUpload(message) => {
                assert!(
                    message.contains("Re-send the package"),
                    "message must tell the user to re-send: {message}"
                );
            }
            other => panic!("expected CorruptUpload, got {other:?}"),
        }
    }

    #[test]
    fn oversized_package_is_refused_before_anything_is_written() {
        /* Import unpacked without any budget: a small crafted archive could
        fill the disk in one request. The declared size is checked first, and a
        refused package leaves nothing behind for the next import to trip over. */
        let tmp = tempdir().expect("failed to create temp directory");
        let zip_path = tmp.path().join("bomb.vt.zip");
        let project_dir = tmp.path().join("project");
        fs::create_dir_all(&project_dir).expect("failed to create project directory");

        let file = fs::File::create(&zip_path).expect("failed to create zip file");
        let mut zip = zip::ZipWriter::new(file);
        let options = zip::write::SimpleFileOptions::default();
        zip.start_file("images/001.webp", options)
            .expect("failed to start zip file");
        zip.write_all(&[0u8; 512]).expect("failed to write to zip");
        zip.finish().expect("failed to finish zip writing");

        let error = extract_zip_to_project_dir_with_limits(&zip_path, &project_dir, 10, 100)
            .expect_err("a package over the budget must be refused");
        assert!(
            error.contains("too large"),
            "the refusal must say the package is too large, got: {error}"
        );
        assert!(
            !project_dir.join("images").join("001.webp").exists(),
            "nothing may be written when the package is refused"
        );

        // The same archive extracts once it fits the budget.
        extract_zip_to_project_dir_with_limits(&zip_path, &project_dir, 10, 1024)
            .expect("a package inside the budget must extract");
        assert!(project_dir.join("images").join("001.webp").exists());
    }

    #[test]
    fn test_extract_zip_path_traversal() {
        let tmp = tempdir().expect("failed to create temp directory");
        let zip_path = tmp.path().join("malicious.zip");
        let project_dir = tmp.path().join("project");
        fs::create_dir_all(&project_dir).expect("failed to create project directory");

        // Create malicious ZIP
        let file = fs::File::create(&zip_path).expect("failed to create zip file");
        let mut zip = zip::ZipWriter::new(file);
        let options = zip::write::SimpleFileOptions::default();

        // This name is malicious
        zip.start_file("../outside.txt", options)
            .expect("failed to start zip file");
        zip.write_all(b"malicious").expect("failed to write to zip");
        zip.finish().expect("failed to finish zip writing");

        // Extractions should ignore outside.txt or sanitize it to project/outside.txt
        // enclosed_name() actually returns None for "..", so it's skipped.
        extract_zip_to_project_dir(&zip_path, &project_dir).expect("failed to extract zip");

        assert!(!tmp.path().join("outside.txt").exists());
        // Since it's skipped by enclosed_name, it shouldn't even exist in project_dir
        assert!(!project_dir.join("outside.txt").exists());
    }

    #[test]
    fn test_extract_zip_sanitizes_components() {
        let tmp = tempdir().expect("failed to create temp directory");
        let zip_path = tmp.path().join("dodgy.zip");
        let project_dir = tmp.path().join("project");
        fs::create_dir_all(&project_dir).expect("failed to create project directory");

        let file = fs::File::create(&zip_path).expect("failed to create zip file");
        let mut zip = zip::ZipWriter::new(file);
        let options = zip::write::SimpleFileOptions::default();

        zip.start_file("images/safe.webp", options)
            .expect("failed to start zip file");
        zip.write_all(b"safe").expect("failed to write to zip");

        // A backslash is a path separator for the archive reader, so this entry
        // must land in a subdirectory of the project, never outside it.
        zip.start_file("images/dodgy\\file.webp", options)
            .expect("failed to start zip file");
        zip.write_all(b"dodgy").expect("failed to write to zip");

        zip.finish().expect("failed to finish zip writing");

        extract_zip_to_project_dir(&zip_path, &project_dir).expect("failed to extract zip");

        assert!(project_dir.join("images").is_dir());
        assert!(project_dir.join("images").join("safe.webp").exists());

        let dodgy_path = project_dir.join("images").join("dodgy").join("file.webp");
        assert!(
            dodgy_path.exists(),
            "Backslash entry should be extracted under the project directory, at {:?}",
            dodgy_path
        );
        assert!(
            !tmp.path().join("dodgy").exists(),
            "Nothing may be written outside the project directory"
        );
    }

    #[test]
    fn test_create_project_zip_sync_includes_inventory_active_scene_files() {
        let tmp = tempdir().expect("failed to create temp directory");
        let zip_path = tmp.path().join("saved.vt.zip");
        let session_path = tmp.path().join("session-a");
        let images_path = session_path.join("images");
        fs::create_dir_all(&images_path).expect("failed to create images directory");

        fs::write(images_path.join("001.webp"), b"scene-001").expect("failed to write first image");
        fs::write(images_path.join("002.webp"), b"scene-002")
            .expect("failed to write second image");

        // Simulate backend-validated JSON where legacy scenes[] lost one scene,
        // while inventory still has both active entries (frontend load path relies on inventory+order).
        let project_json = json!({
            "tourName": "Test",
            "scenes": [
                {
                    "id": "s1",
                    "name": "001.webp",
                    "file": "/api/project/old/file/001.webp"
                }
            ],
            "inventory": [
                {
                    "id": "s1",
                    "entry": {
                        "scene": {
                            "id": "s1",
                            "name": "001.webp",
                            "file": "/api/project/old/file/001.webp"
                        },
                        "status": "Active"
                    }
                },
                {
                    "id": "s2",
                    "entry": {
                        "scene": {
                            "id": "s2",
                            "name": "002.webp",
                            "file": "/api/project/old/file/002.webp"
                        },
                        "status": "Active"
                    }
                }
            ],
            "sceneOrder": ["s1", "s2"]
        });

        create_project_zip_sync(
            zip_path.clone(),
            serde_json::to_string(&project_json).expect("failed to serialize project json"),
            "summary".to_string(),
            vec![],
            Some(session_path),
        )
        .expect("failed to create project zip");

        let file = fs::File::open(zip_path).expect("failed to open output zip");
        let mut archive = zip::ZipArchive::new(file).expect("failed to parse output zip");
        let mut entries = HashSet::new();
        for i in 0..archive.len() {
            let entry = archive.by_index(i).expect("failed to read zip entry");
            entries.insert(entry.name().expect("valid entry name").to_string());
        }

        assert!(entries.contains("images/001.webp"));
        assert!(entries.contains("images/002.webp"));
    }
}
