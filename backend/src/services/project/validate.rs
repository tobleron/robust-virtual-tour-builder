// @efficiency: domain-logic
use crate::models::ValidationReport;
use crate::services::project::validate_utils::{
    archive_contains_file, get_scene_filename, normalize_scene_key, resolve_hotspot_target_id,
    scene_id_or_fallback,
};
use std::collections::{HashMap, HashSet};
///
/// This function performs deep validation:
/// 1. Checks for missing image files.
/// 2. Removes broken links between scenes.
/// 3. Identifies orphaned scenes and unused image files.
/// 4. Ensures required metadata (ID, category, floor) is present.
///
/// # Arguments
/// * `project` - The raw project JSON data.
/// * `available_files` - A set of filenames currently present in the project archive.
///
/// # Returns
/// A tuple containing the cleaned project JSON and a detailed `ValidationReport`.
///
/// # Errors
/// * Returns a `String` error if the root project structure is invalid.
pub fn validate_and_clean_project(
    project: serde_json::Value,
    available_files: &HashSet<String>,
) -> Result<(serde_json::Value, ValidationReport), String> {
    let mut project = project; // Take ownership, now we can mutate locally
    let mut report = ValidationReport::new();

    // Extract scenes array
    let scenes = project["scenes"]
        .as_array_mut()
        .ok_or("Invalid project structure: missing 'scenes' array")?;

    if scenes.is_empty() {
        report.errors.push("Project has no scenes".to_string());
        return Ok((project, report));
    }

    let mut scene_ids = HashSet::new();
    let mut scene_name_to_id = HashMap::new();
    let mut scene_norm_name_to_id = HashMap::new();

    for (idx, scene) in scenes.iter().enumerate() {
        let scene_name = scene["name"].as_str().unwrap_or("unknown").to_string();
        let scene_id = scene_id_or_fallback(scene, idx);
        scene_ids.insert(scene_id.clone());
        scene_name_to_id.insert(scene_name.clone(), scene_id.clone());
        scene_norm_name_to_id.insert(normalize_scene_key(&scene_name), scene_id.clone());
    }

    tracing::info!(
        module = "Validator",
        scene_count = scene_ids.len(),
        "VALIDATION_START"
    );

    let mut incoming_links = HashSet::new();
    // The first scene is the entry point
    if let Some(first_scene) = scenes.first() {
        incoming_links.insert(scene_id_or_fallback(first_scene, 0));
    }

    // Validate and clean each scene
    for (scene_index, scene) in scenes.iter_mut().enumerate() {
        let scene_id = scene_id_or_fallback(scene, scene_index);
        let scene_name = scene["name"].as_str().unwrap_or("unknown").to_string();
        let mut seen_link_ids = HashSet::new();

        // 1. Check if image file exists in ZIP (check root and images/ folder)
        let mut image_found = false;
        if available_files.contains(&scene_name)
            || available_files.contains(&format!("images/{}", scene_name))
        {
            image_found = true;
        }

        // Fallback: Check 'file' property (URL or direct path) if not found by name
        if !image_found && let Some(filename) = get_scene_filename(scene, "file") {
            image_found = archive_contains_file(available_files, &filename);
        }

        if !image_found {
            report.warnings.push(format!(
                "Scene '{}': Image file not found in ZIP",
                scene_name
            ));
        }

        // Clear thumbnail references that point to missing files to prevent 404 floods on import.
        if let Some(tiny_filename) = get_scene_filename(scene, "tinyFile")
            && !archive_contains_file(available_files, &tiny_filename)
        {
            tracing::warn!(
                "Scene '{}': tinyFile '{}' not found in ZIP, clearing reference",
                scene_name,
                tiny_filename
            );
            scene["tinyFile"] = serde_json::Value::Null;
            report.warnings.push(format!(
                "Scene '{}': Missing thumbnail '{}', cleared tinyFile reference",
                scene_name, tiny_filename
            ));
        }

        // 2. Validate hotspots
        if let Some(hotspots) = scene["hotspots"].as_array_mut() {
            let original_count = hotspots.len();
            let mut cleaned_hotspots = Vec::with_capacity(original_count);

            for mut hotspot in hotspots.drain(..) {
                if let Some(resolved_target_id) = resolve_hotspot_target_id(
                    &hotspot,
                    &scene_ids,
                    &scene_name_to_id,
                    &scene_norm_name_to_id,
                ) {
                    incoming_links.insert(resolved_target_id.clone());
                    if hotspot["targetSceneId"].as_str().is_none() {
                        hotspot["targetSceneId"] = serde_json::json!(resolved_target_id);
                    }
                    cleaned_hotspots.push(hotspot);
                } else {
                    let target = hotspot["target"].as_str().unwrap_or("<missing>");
                    tracing::warn!(
                        "Scene '{}': Removing broken link to '{}'",
                        scene_name,
                        target
                    );
                    tracing::debug!(
                        "Scene '{}': unresolved target value '{}' (id='{}')",
                        scene_name,
                        target,
                        scene_id
                    );
                }
            }

            *hotspots = cleaned_hotspots;

            let removed = original_count - hotspots.len();
            if removed > 0 {
                report.broken_links_removed += removed as u32;
                report.warnings.push(format!(
                    "Scene '{}': Removed {} broken link(s)",
                    scene_name, removed
                ));
            }

            // Check for duplicate link IDs
            for hotspot in hotspots.iter() {
                if let Some(link_id) = hotspot["linkId"].as_str()
                    && !seen_link_ids.insert(link_id.to_string())
                {
                    report.warnings.push(format!(
                        "Scene '{}': Duplicate linkId detected: '{}'",
                        scene_name, link_id
                    ));
                }
            }
        }

        // 3. Validate required fields and set defaults
        if scene["id"].is_null() {
            report.warnings.push(format!(
                "Scene '{}': Missing ID, will be auto-generated",
                scene_name
            ));
        }

        if scene["category"].is_null() {
            report
                .warnings
                .push(format!("Scene '{}': Missing category metadata", scene_name));
            scene["category"] = serde_json::json!("indoor");
        }

        if scene["floor"].is_null() {
            report
                .warnings
                .push(format!("Scene '{}': Missing floor metadata", scene_name));
            scene["floor"] = serde_json::json!("ground");
        }

        // 4. Circular AutoForward Check
        if let Some(true) = scene["isAutoForward"].as_bool()
            && let Some(hotspots) = scene["hotspots"].as_array()
            && hotspots.iter().any(|h| {
                resolve_hotspot_target_id(h, &scene_ids, &scene_name_to_id, &scene_norm_name_to_id)
                    .map(|target_id| target_id == scene_id)
                    .unwrap_or(false)
            })
        {
            tracing::warn!(
                "Scene '{}': circular AutoForward detected, disabling",
                scene_name
            );
            scene["isAutoForward"] = serde_json::json!(false);
            report.warnings.push(format!(
                "Scene '{}': circular AutoForward loop detected and disabled",
                scene_name
            ));
        }
    }

    /* 4. Note scenes that no hotspot points at. They stay in the project: an
    unlinked scene is still the user's work, and removing it here lost it on
    import and again on every reload, with nothing shown - a 50-scene package
    came back as a shorter tour that looked complete. The report says which
    scenes are unlinked so the builder can show it instead. */
    for (scene_index, scene) in scenes.iter().enumerate() {
        let scene_id = scene_id_or_fallback(scene, scene_index);
        let scene_name = scene["name"].as_str().unwrap_or("unknown").to_string();
        if !incoming_links.contains(&scene_id) {
            report.orphaned_scenes.push(scene_name.clone());
            report.warnings.push(format!(
                "Scene '{}' is not linked from another scene",
                scene_name
            ));
        }
    }

    let mut used_filenames: HashSet<String> = scenes
        .iter()
        .filter_map(|s| s["name"].as_str())
        .map(|s| s.to_string())
        .collect();

    // Also collect from file references so tiny/original assets are not misclassified as unused.
    for scene in scenes.iter() {
        for key in ["file", "tinyFile", "originalFile"] {
            if let Some(filename) = get_scene_filename(scene, key) {
                used_filenames.insert(filename);
            }
        }
    }

    // 5. Check for orphaned image files in the ZIP (files not used in project)
    for file in available_files {
        if (file.ends_with(".webp")
            || file.ends_with(".jpg")
            || file.ends_with(".jpeg")
            || file.ends_with(".png"))
            && !file.starts_with("project.json")
        {
            let base_name = if file.starts_with("images/") {
                file.strip_prefix("images/").unwrap_or(file)
            } else {
                file
            };

            if !used_filenames.contains(base_name) {
                report.unused_files.push(file.clone());
            }
        }
    }

    // Summary logging
    if report.has_issues() {
        tracing::info!(
            "Validation complete: {} broken links removed, {} warnings, {} errors, {} orphaned scenes, {} unused files",
            report.broken_links_removed,
            report.warnings.len(),
            report.errors.len(),
            report.orphaned_scenes.len(),
            report.unused_files.len()
        );
    } else {
        tracing::info!("Validation complete: No issues found");
    }

    Ok((project, report))
}

#[cfg(test)]
mod tests {
    use super::validate_and_clean_project;
    use serde_json::json;
    use std::collections::HashSet;

    fn scene(id: &str, name: &str, hotspots: serde_json::Value) -> serde_json::Value {
        json!({
            "id": id,
            "name": name,
            "label": name,
            "file": format!("images/{}.jpg", id),
            "hotspots": hotspots,
            "quality": {"score": 8},
            "category": "room",
            "floor": "0",
        })
    }

    fn project(scenes: Vec<serde_json::Value>) -> serde_json::Value {
        json!({"id": "p", "tourName": "T", "scenes": scenes})
    }

    fn files(scenes: &[&str]) -> HashSet<String> {
        scenes.iter().map(|s| format!("images/{}.jpg", s)).collect()
    }

    #[test]
    fn keeps_scenes_that_no_hotspot_points_at() {
        // Three rooms uploaded but not linked yet. Nothing may be dropped: the
        // user's scenes exist whether or not a hotspot reaches them.
        let data = project(vec![
            scene("scene-1", "Scene 1", json!([])),
            scene("scene-2", "Scene 2", json!([])),
            scene("scene-3", "Scene 3", json!([])),
        ]);

        let (cleaned, report) =
            validate_and_clean_project(data, &files(&["scene-1", "scene-2", "scene-3"]))
                .expect("validation should succeed");

        assert_eq!(cleaned["scenes"].as_array().unwrap().len(), 3);
        assert_eq!(report.orphaned_scenes.len(), 2);
        assert!(report.orphaned_scenes.contains(&"Scene 2".to_string()));
        assert!(report.orphaned_scenes.contains(&"Scene 3".to_string()));
    }

    #[test]
    fn a_linked_chain_is_kept_and_reports_no_orphans() {
        let data = project(vec![
            scene("scene-1", "Scene 1", json!([{"targetSceneId": "scene-2"}])),
            scene("scene-2", "Scene 2", json!([{"targetSceneId": "scene-3"}])),
            scene("scene-3", "Scene 3", json!([{"targetSceneId": "scene-1"}])),
        ]);

        let (cleaned, report) =
            validate_and_clean_project(data, &files(&["scene-1", "scene-2", "scene-3"]))
                .expect("validation should succeed");

        assert_eq!(cleaned["scenes"].as_array().unwrap().len(), 3);
        assert!(report.orphaned_scenes.is_empty());
    }
}
