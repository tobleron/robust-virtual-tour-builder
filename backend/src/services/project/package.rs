// @efficiency-role: service-orchestrator
#[path = "package_assets.rs"]
mod package_assets;
#[path = "package_output.rs"]
mod package_output;

use serde_json::Value;
use std::collections::HashMap;
use zip::ZipWriter;
use zip::write::SimpleFileOptions;

use crate::services::project::package_utils;

const WEBP_QUALITY: f32 = 80.0;
const MAX_EXPORT_SOURCE_WIDTH: u32 = 4096;
const MAX_EXPORT_SOURCE_HEIGHT: u32 = 4096;
const TARGETS: [(&str, &str, u32); 3] = [
    ("4k", "tour_4k", 4096),
    ("2k", "tour_2k", 2048),
    ("hd", "tour_hd", 1280),
];

type ProcessedResult = Result<Vec<ResolutionArtifact>, String>;

#[derive(Debug)]
struct ResolutionArtifact {
    resolution_key: &'static str,
    file_name: String,
    data: Vec<u8>,
}

fn target_dimensions(src_w: u32, src_h: u32, max_width: u32) -> (u32, u32) {
    package_utils::target_dimensions(src_w, src_h, max_width)
}

fn write_zip_file(
    zip: &mut ZipWriter<std::fs::File>,
    options: SimpleFileOptions,
    path: &str,
    data: &[u8],
) -> Result<(), String> {
    package_utils::write_zip_file(zip, options, path, data)
}

fn create_root_index(
    include_web_only: bool,
    include_desktop: bool,
    include_desktop_landscape_touch_hd: bool,
    include_desktop_landscape_touch_2k: bool,
    include_desktop_landscape_touch_4k: bool,
) -> String {
    package_utils::create_root_index(
        include_web_only,
        include_desktop,
        include_desktop_landscape_touch_hd,
        include_desktop_landscape_touch_2k,
        include_desktop_landscape_touch_4k,
    )
}

fn create_web_only_deployment_readme() -> String {
    package_utils::create_web_only_deployment_readme()
}

fn create_desktop_readme() -> String {
    package_utils::create_desktop_readme()
}

fn create_desktop_landscape_touch_readme(folder_name: &str, resolution_label: &str) -> String {
    package_utils::create_desktop_landscape_touch_readme(folder_name, resolution_label)
}

fn rewrite_tour_html_for_subfolder(web_html: &str, resolution_key: &str) -> String {
    package_utils::rewrite_tour_html_for_subfolder(web_html, resolution_key)
}

fn rewrite_web_only_index_html(index_html: &str) -> String {
    package_utils::rewrite_web_only_index_html(index_html)
}

fn build_desktop_blob_html(
    desktop_html: &str,
    assets_2k: &[(String, Vec<u8>)],
    logo_asset: Option<&(String, Vec<u8>)>,
) -> String {
    package_utils::build_desktop_blob_html(desktop_html, assets_2k, logo_asset)
}

/// Creates a production-ready tour package ZIP.
/// Why a package was not produced.
///
/// The difference matters to the person waiting: a tour that is missing an
/// image is something they can fix, and it must come back as a client error
/// carrying that sentence. Everything else is a fault on this side.
#[derive(Debug)]
pub enum PackageError {
    Content(String),
    Internal(String),
}

impl From<String> for PackageError {
    fn from(value: String) -> Self {
        PackageError::Internal(value)
    }
}

impl PackageError {
    /// A tour the person can fix, rather than a fault on this side.
    pub fn is_content(&self) -> bool {
        matches!(self, PackageError::Content(_))
    }

    pub fn message(&self) -> &str {
        match self {
            PackageError::Content(message) | PackageError::Internal(message) => message,
        }
    }
}

pub fn create_tour_package(
    image_files: Vec<(String, std::path::PathBuf)>,
    fields: HashMap<String, String>,
    output_zip_path: std::path::PathBuf,
) -> Result<(), PackageError> {
    {
        let selected_profiles = package_assets::selected_profiles(&fields);
        let package_assets = package_assets::collect_package_assets(&image_files)?;

        let file = std::fs::File::create(&output_zip_path).map_err(|e| e.to_string())?;
        let mut zip = zip::ZipWriter::new(file);
        let options = SimpleFileOptions::default()
            .compression_method(zip::CompressionMethod::Stored)
            .unix_permissions(0o755);

        package_output::write_root_launcher(&mut zip, options, &selected_profiles)?;
        package_output::write_shared_assets(
            &mut zip,
            options,
            &selected_profiles,
            &package_assets,
        )?;
        package_output::write_image_assets(
            &mut zip,
            options,
            &selected_profiles,
            &package_assets.artifacts_by_resolution,
        )?;
        package_output::write_tour_htmls(&mut zip, options, &fields, &selected_profiles)?;
        package_output::write_supporting_files(
            &mut zip,
            options,
            &fields,
            &selected_profiles,
            &package_assets,
        )?;
        package_output::write_project_metadata(&mut zip, options, &fields)?;
        zip.finish().map_err(|e| e.to_string())?;
    }

    validate_package_contents(&output_zip_path, &fields)?;

    // Cleanup temp files.
    for (_, path) in image_files {
        let _ = std::fs::remove_file(path);
    }

    Ok(())
}

/// Refuses a package that would open with a room missing.
///
/// The tour data names the image each scene uses. If one of those images is not
/// in the archive the tour opens with an empty room, which is worse for the
/// person showing it than an export that refused and said why.
/// The name a room's image takes inside the package: the room name with its
/// extension replaced. This mirrors the client's ExportNaming.imageName; the two
/// must agree or the archive and its manifest drift apart.
fn scene_image_name(name: &str) -> String {
    let trimmed = name.trim();
    let base = match trimmed.rsplit_once('.') {
        Some((stem, extension)) if !stem.is_empty() && !extension.contains('/') => stem,
        _ => trimmed,
    };
    format!("{base}.webp")
}

/// Two rooms with the same name resolve to the same image name: one image would
/// stand for both, or one would overwrite the other. The client refuses this
/// before it uploads, but the client is not the only possible producer - a
/// script posting the same multipart has to get the same answer.
fn duplicate_scene_image_names(project: &Value) -> Vec<String> {
    // A project carries its rooms twice: once in `scenes` and once inside
    // `inventory`. Counting both made every room look like a duplicate, so the
    // rooms are gathered by identity first - one entry per room, whichever list
    // it came from - and only then grouped by the image name each would take.
    let mut rooms_by_id: HashMap<String, String> = HashMap::new();
    let mut collect = |scene: &Value| {
        if let Some(name) = scene.get("name").and_then(|value| value.as_str()) {
            let identity = scene
                .get("id")
                .and_then(|value| value.as_str())
                .unwrap_or(name)
                .to_string();
            rooms_by_id
                .entry(identity)
                .or_insert_with(|| name.trim().to_string());
        }
    };

    if let Some(scenes) = project.get("scenes").and_then(|value| value.as_array()) {
        for scene in scenes {
            collect(scene);
        }
    }
    if let Some(inventory) = project.get("inventory").and_then(|value| value.as_array()) {
        for item in inventory {
            if let Some(entry) = item.get("entry") {
                if !crate::api::project_logic::reference::is_active_inventory_entry(entry) {
                    continue;
                }
                if let Some(scene) = entry.get("scene") {
                    collect(scene);
                }
            }
        }
    }

    let mut counts: HashMap<String, usize> = HashMap::new();
    let mut rooms: HashMap<String, String> = HashMap::new();
    for name in rooms_by_id.values() {
        let image = scene_image_name(name);
        *counts.entry(image.clone()).or_insert(0) += 1;
        rooms.entry(image).or_insert_with(|| name.clone());
    }

    let mut duplicates: Vec<String> = counts
        .iter()
        .filter(|(_, count)| **count > 1)
        .filter_map(|(image, _)| rooms.get(image).cloned())
        .collect();
    duplicates.sort();
    duplicates.dedup();
    duplicates
}

fn validate_package_contents(
    zip_path: &std::path::Path,
    fields: &HashMap<String, String>,
) -> Result<(), PackageError> {
    let Some(project_data) = fields.get("project_data") else {
        return Ok(());
    };
    let project: serde_json::Value = serde_json::from_str(project_data)
        .map_err(|error| format!("The export metadata could not be read: {error}"))?;

    let duplicates = duplicate_scene_image_names(&project);
    if !duplicates.is_empty() {
        return Err(PackageError::Content(format!(
            "These rooms would share one image in the package: {}. A package names each room's image after the room, so one image would stand for both. Rename one of them and export again.",
            duplicates.join(", ")
        )));
    }

    let referenced =
        crate::api::project_logic::reference::collect_referenced_project_files(&project);
    if referenced.is_empty() {
        return Ok(());
    }

    let file = std::fs::File::open(zip_path).map_err(|error| error.to_string())?;
    let mut archive = zip::ZipArchive::new(file).map_err(|error| error.to_string())?;
    let mut entries: Vec<String> = Vec::with_capacity(archive.len());
    for index in 0..archive.len() {
        if let Ok(entry) = archive.by_index_raw(index)
            && let Ok(name) = entry.name()
        {
            entries.push(name.to_string());
        }
    }

    let mut missing: Vec<String> = referenced
        .into_iter()
        .filter(|name| {
            let suffix = format!("/{name}");
            !entries
                .iter()
                .any(|entry| entry == name || entry.ends_with(&suffix))
        })
        .collect();
    missing.sort();

    if missing.is_empty() {
        return Ok(());
    }

    Err(PackageError::Content(format!(
        "The export is missing {} image(s) the tour uses: {}. It was not produced because the tour would open with empty rooms.",
        missing.len(),
        missing.join(", ")
    )))
}

#[cfg(test)]
mod package_content_tests {
    use super::*;

    fn write_zip(path: &std::path::Path, entries: &[(&str, &[u8])]) {
        let file = std::fs::File::create(path).expect("create zip");
        let mut zip = zip::ZipWriter::new(file);
        let options = SimpleFileOptions::default();
        for (name, bytes) in entries {
            zip.start_file(*name, options).expect("start entry");
            std::io::Write::write_all(&mut zip, bytes).expect("write entry");
        }
        zip.finish().expect("finish zip");
    }

    #[test]
    fn a_package_missing_a_scene_image_is_refused() {
        let temp = tempfile::tempdir().expect("temp dir");
        let zip_path = temp.path().join("tour.zip");
        write_zip(&zip_path, &[("web_only/4k/images/001.webp", b"scene")]);

        let mut fields = HashMap::new();
        fields.insert(
            "project_data".to_string(),
            r#"{"scenes":[{"name":"images/001.webp"}]}"#.to_string(),
        );
        validate_package_contents(&zip_path, &fields).expect("a complete package must pass");

        fields.insert(
            "project_data".to_string(),
            r#"{"scenes":[{"name":"images/002.webp"}]}"#.to_string(),
        );
        let error = validate_package_contents(&zip_path, &fields)
            .expect_err("a missing scene image must be refused");
        assert!(
            error.message().contains("002.webp"),
            "the refusal must name the missing image: {}",
            error.message()
        );
        assert!(
            matches!(error, PackageError::Content(_)),
            "a missing image is the caller's to fix, not a server fault"
        );
    }

    #[test]
    fn a_room_listed_in_scenes_and_inventory_is_one_room() {
        // A real project carries every room twice. Counting both lists made
        // every room look like a duplicate and refused correct tours.
        let temp = tempfile::tempdir().expect("temp dir");
        let zip_path = temp.path().join("tour.zip");
        write_zip(
            &zip_path,
            &[
                ("web_only/4k/images/Lobby.webp", b"lobby"),
                ("web_only/4k/images/Terrace.webp", b"terrace"),
            ],
        );

        let mut fields = HashMap::new();
        fields.insert(
            "project_data".to_string(),
            r#"{
                "scenes": [
                    {"id": "scene-1", "name": "Lobby", "file": "Lobby.webp"},
                    {"id": "scene-2", "name": "Terrace", "file": "Terrace.webp"}
                ],
                "inventory": [
                    {"entry": {"status": {"status": "Active"}, "scene": {"id": "scene-1", "name": "Lobby", "file": "Lobby.webp"}}},
                    {"entry": {"status": {"status": "Active"}, "scene": {"id": "scene-2", "name": "Terrace", "file": "Terrace.webp"}}}
                ]
            }"#
            .to_string(),
        );

        validate_package_contents(&zip_path, &fields)
            .expect("two differently named rooms in a normal project must pass");
    }

    #[test]
    fn two_rooms_with_one_name_are_refused_by_name() {
        let temp = tempfile::tempdir().expect("temp dir");
        let zip_path = temp.path().join("tour.zip");
        write_zip(&zip_path, &[("web_only/4k/images/Kitchen.webp", b"scene")]);

        let mut fields = HashMap::new();
        fields.insert(
            "project_data".to_string(),
            r#"{"scenes":[{"name":"Kitchen"},{"name":"Kitchen"}]}"#.to_string(),
        );

        let error = validate_package_contents(&zip_path, &fields)
            .expect_err("two rooms with one name must be refused");
        assert!(
            matches!(error, PackageError::Content(_)),
            "a duplicate room name is the caller's to fix"
        );
        assert!(
            error.message().contains("Kitchen"),
            "the refusal must name the room: {}",
            error.message()
        );
    }
}
