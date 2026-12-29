// @efficiency: service-orchestrator
use super::validate::validate_and_clean_project;
use std::collections::HashSet;
use std::io::{Read, Write};
use zip::write::SimpleFileOptions;

/// Largest accepted `project.json` after decompression.
pub const MAX_PROJECT_JSON_BYTES: u64 = 64 * 1024 * 1024;
/// Largest accepted total size of all entries after decompression (guards against zip bombs).
pub const MAX_UNCOMPRESSED_TOTAL_BYTES: u64 = 4 * 1024 * 1024 * 1024;
/// Largest accepted number of entries in a project archive.
pub const MAX_ARCHIVE_ENTRIES: usize = 20_000;

/// Newest `project.json` layout this server understands. Files without `schemaVersion` are version 1.
pub const SUPPORTED_PROJECT_SCHEMA_VERSION: u64 = 1;

pub(crate) fn check_schema_version(project: &serde_json::Value) -> Result<(), String> {
    match project.get("schemaVersion").and_then(|v| v.as_u64()) {
        Some(v) if v > SUPPORTED_PROJECT_SCHEMA_VERSION => Err(format!(
            "This project was saved by a newer version of the app (project format {}, supported {}). Please update the app.",
            v, SUPPORTED_PROJECT_SCHEMA_VERSION
        )),
        _ => Ok(()),
    }
}

/// Checks the declared entry count and total uncompressed size of an archive.
pub(crate) fn check_archive_budget(
    entry_sizes: impl Iterator<Item = u64>,
    max_entries: usize,
    max_total: u64,
) -> Result<(), String> {
    let mut count = 0usize;
    let mut total = 0u64;
    for size in entry_sizes {
        count += 1;
        total = total.saturating_add(size);
        if count > max_entries {
            return Err(format!(
                "Project archive has too many files (limit {})",
                max_entries
            ));
        }
        if total > max_total {
            return Err(format!(
                "Project archive is too large when unpacked (limit {}MB)",
                max_total / (1024 * 1024)
            ));
        }
    }
    Ok(())
}

/// Processes an uploaded project ZIP and returns a normalized version.
///
/// It extract the `project.json`, validates it, ensures all image paths are
/// consistent (moving them to the `images/` directory), and repacks it.
///
/// # Arguments
/// * `zip_data` - The binary content of the uploaded ZIP file.
///
/// # Returns
/// The binary content of the normalized ZIP file.
///
/// # Errors
/// * Returns a `String` error if the ZIP is malformed or missing `project.json`.
pub fn process_uploaded_project_zip(
    zip_file: std::fs::File,
) -> Result<tempfile::NamedTempFile, String> {
    // Open uploaded ZIP archive
    let mut archive =
        zip::ZipArchive::new(zip_file).map_err(|e| format!("Failed to read ZIP: {}", e))?;

    let mut sizes = Vec::with_capacity(archive.len().min(MAX_ARCHIVE_ENTRIES + 1));
    for i in 0..archive.len() {
        if let Ok(file) = archive.by_index_raw(i) {
            sizes.push(file.size());
        }
    }
    check_archive_budget(
        sizes.into_iter(),
        MAX_ARCHIVE_ENTRIES,
        MAX_UNCOMPRESSED_TOTAL_BYTES,
    )?;

    // 1. Collect list of files in ZIP for validation
    let mut available_files = HashSet::new();
    for i in 0..archive.len() {
        if let Ok(file) = archive.by_index(i)
            && let Ok(name) = file.name()
        {
            available_files.insert(name.to_string());
        }
    }

    // 2. Extract project.json
    let mut project_file = archive
        .by_name("project.json")
        .map_err(|e| format!("Missing project.json: {}", e))?;
    let mut project_json = String::new();
    if project_file.size() > MAX_PROJECT_JSON_BYTES {
        return Err("project.json is too large".to_string());
    }
    (&mut project_file)
        .take(MAX_PROJECT_JSON_BYTES + 1)
        .read_to_string(&mut project_json)
        .map_err(|e| format!("Failed to read project.json: {}", e))?;
    if project_json.len() as u64 > MAX_PROJECT_JSON_BYTES {
        return Err("project.json is too large".to_string());
    }
    drop(project_file);

    let project_data: serde_json::Value =
        serde_json::from_str(&project_json).map_err(|e| format!("Invalid project.json: {}", e))?;

    check_schema_version(&project_data)?;

    // 3. Validate and clean project
    let (mut validated_project, validation_report) =
        validate_and_clean_project(project_data, &available_files)?;

    // Log validation results
    if validation_report.has_issues() {
        tracing::warn!(
            "Project validation found issues: {} broken links removed",
            validation_report.broken_links_removed
        );
    }

    // Add validation report to project data
    validated_project["validationReport"] = serde_json::to_value(&validation_report)
        .map_err(|e| format!("Failed to serialize validation report: {}", e))?;

    // 4. Create response ZIP containing validated project.json + all images normalized in images/
    let output_file =
        tempfile::NamedTempFile::new().map_err(|e| format!("Failed to create temp file: {}", e))?;
    let mut zip_writer = zip::ZipWriter::new(output_file);
    let options = SimpleFileOptions::default()
        .compression_method(zip::CompressionMethod::Stored)
        .unix_permissions(0o755);

    // Add validated project.json
    zip_writer
        .start_file("project.json", options)
        .map_err(|e| e.to_string())?;
    let updated_json =
        serde_json::to_string_pretty(&validated_project).map_err(|e| e.to_string())?;
    zip_writer
        .write_all(updated_json.as_bytes())
        .map_err(|e| e.to_string())?;

    // Copy all image files, normalizing to images/ folder
    for i in 0..archive.len() {
        let mut file = archive
            .by_index(i)
            .map_err(|e| format!("Failed to read file {}: {}", i, e))?;

        let filename = file
            .name()
            .map_err(|e| format!("Invalid file name in archive: {}", e))?
            .to_string();

        // Use hardened sanitization logic
        if let Some(normalized_path) =
            crate::services::media::naming::normalize_project_entry_path(&filename)
        {
            // We already wrote the fresh project.json manually, so skip the original
            if normalized_path == "project.json" {
                continue;
            }

            zip_writer
                .start_file(&normalized_path, options)
                .map_err(|e| e.to_string())?;

            // Cap what is really copied, whatever the entry header claims.
            let mut limited = (&mut file).take(MAX_UNCOMPRESSED_TOTAL_BYTES);
            std::io::copy(&mut limited, &mut zip_writer).map_err(|e| e.to_string())?;
        }
    }

    let mut result_file = zip_writer.finish().map_err(|e| e.to_string())?;

    // Rewind file to beginning for reading by caller
    use std::io::Seek;
    result_file
        .rewind()
        .map_err(|e| format!("Failed to rewind output file: {}", e))?;

    Ok(result_file)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn archive_budget_accepts_normal_archive() {
        assert!(check_archive_budget([10u64, 20, 30].into_iter(), 10, 100).is_ok());
    }

    #[test]
    fn archive_budget_rejects_too_many_entries() {
        assert!(check_archive_budget([1u64; 5].into_iter(), 4, 100).is_err());
    }

    #[test]
    fn archive_budget_rejects_oversized_total() {
        assert!(check_archive_budget([60u64, 60].into_iter(), 10, 100).is_err());
        assert!(check_archive_budget([u64::MAX, u64::MAX].into_iter(), 10, 100).is_err());
    }

    #[test]
    fn schema_version_missing_or_current_is_accepted() {
        assert!(check_schema_version(&serde_json::json!({"scenes": []})).is_ok());
        assert!(check_schema_version(&serde_json::json!({"schemaVersion": 1})).is_ok());
    }

    #[test]
    fn newer_schema_version_is_rejected_with_clear_message() {
        let err = check_schema_version(&serde_json::json!({"schemaVersion": 2})).unwrap_err();
        assert!(err.contains("newer version"));
    }

    #[test]
    fn oversized_project_json_is_rejected() {
        let mut file = tempfile::tempfile().unwrap();
        {
            let mut writer = zip::ZipWriter::new(&mut file);
            let options =
                SimpleFileOptions::default().compression_method(zip::CompressionMethod::Deflated);
            writer.start_file("project.json", options).unwrap();
            let chunk = vec![b' '; 1024 * 1024];
            for _ in 0..(MAX_PROJECT_JSON_BYTES / (1024 * 1024) + 1) {
                writer.write_all(&chunk).unwrap();
            }
            writer.finish().unwrap();
        }
        use std::io::Seek;
        file.rewind().unwrap();
        let result = process_uploaded_project_zip(file);
        assert!(result.unwrap_err().contains("too large"));
    }
}
