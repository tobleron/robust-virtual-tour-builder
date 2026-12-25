use percent_encoding::percent_decode_str;
use serde_json::Value;
use std::collections::HashSet;

fn extract_sanitized_filename(raw_value: &str) -> Option<String> {
    let trimmed = raw_value.trim();
    if trimmed.is_empty() {
        return None;
    }

    let from_file_segment = if let Some((_, after_file)) = trimmed.rsplit_once("/file/") {
        after_file
    } else {
        trimmed
    };

    let without_query = from_file_segment
        .split('?')
        .next()
        .unwrap_or(from_file_segment)
        .split('#')
        .next()
        .unwrap_or(from_file_segment);

    let last_segment = without_query.rsplit('/').next().unwrap_or(without_query);

    if last_segment.is_empty() {
        return None;
    }

    let decoded = percent_decode_str(last_segment)
        .decode_utf8()
        .ok()?
        .to_string();
    crate::api::utils::sanitize_filename(&decoded).ok()
}

pub(crate) fn is_active_inventory_entry(entry: &Value) -> bool {
    let status = entry
        .get("status")
        .and_then(|status| status.as_object())
        .and_then(|obj| obj.get("status"))
        .and_then(|status| status.as_str());
    !matches!(status, Some("Deleted"))
}

fn collect_scene_file_references(scene: &Value, acc: &mut HashSet<String>) {
    // A room name is not a file. Older projects had no `file` field and kept
    // the image name in `name`, so that stays a fallback - but a tour whose
    // rooms are named "Scene 1" and "Scene 2" is not asking for files with
    // those names, and demanding them made a healthy package look broken.
    let has_file_field = ["file", "tinyFile", "originalFile"].iter().any(|prop| {
        scene
            .get(*prop)
            .and_then(|v| v.as_str())
            .map(|raw| !raw.trim().is_empty())
            .unwrap_or(false)
    });
    if !has_file_field
        && let Some(name) = scene.get("name").and_then(|v| v.as_str())
        && let Some(file) = extract_sanitized_filename(name)
    {
        acc.insert(file);
    }

    for prop in ["file", "tinyFile", "originalFile"] {
        if let Some(raw) = scene.get(prop).and_then(|v| v.as_str())
            && let Some(file) = extract_sanitized_filename(raw)
        {
            acc.insert(file);
        }
    }
}

pub fn collect_referenced_project_files(project_val: &Value) -> HashSet<String> {
    let mut referenced = HashSet::new();

    if let Some(raw_logo) = project_val.get("logo").and_then(|v| v.as_str())
        && let Some(file) = extract_sanitized_filename(raw_logo)
    {
        referenced.insert(file);
    }

    if let Some(scenes) = project_val.get("scenes").and_then(|v| v.as_array()) {
        for scene in scenes {
            collect_scene_file_references(scene, &mut referenced);
        }
    }

    if let Some(inventory) = project_val.get("inventory").and_then(|v| v.as_array()) {
        for item in inventory {
            if let Some(entry) = item.get("entry") {
                if !is_active_inventory_entry(entry) {
                    continue;
                }
                if let Some(scene) = entry.get("scene") {
                    collect_scene_file_references(scene, &mut referenced);
                }
            }
        }
    }

    referenced
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn collect_referenced_project_files_includes_logo_and_scene_assets() {
        let project = serde_json::json!({
            "logo": "/api/project/old-session/file/logo_upload",
            "scenes": [
                {
                    "name": "Living Room",
                    "file": "assets/images/living-room.webp",
                    "tinyFile": "assets/images/living-room_tiny.webp",
                    "originalFile": "assets/images/living-room.jpg",
                }
            ],
            "inventory": [],
        });

        let referenced = collect_referenced_project_files(&project);

        assert!(referenced.contains("logo_upload"));
        assert!(referenced.contains("living-room.webp"));
        assert!(referenced.contains("living-room_tiny.webp"));
        assert!(referenced.contains("living-room.jpg"));
        // The room name is a label, not a file the archive has to carry.
        assert!(!referenced.contains("Living Room"));
    }

    #[test]
    fn a_room_name_is_not_a_required_file_but_a_legacy_name_still_is() {
        let named_rooms = serde_json::json!({
            "scenes": [
                { "name": "Scene 1", "file": "/api/project/abc/file/image.jpg" },
                { "name": "Scene 2", "file": "/api/project/abc/file/image.jpg" }
            ],
            "inventory": [],
        });
        let referenced = collect_referenced_project_files(&named_rooms);
        assert_eq!(referenced.len(), 1);
        assert!(referenced.contains("image.jpg"));
        assert!(!referenced.contains("Scene 1"));

        // A project with no file field keeps its image name in `name`.
        let legacy = serde_json::json!({
            "scenes": [{ "name": "living-room.jpg" }],
            "inventory": [],
        });
        let legacy_referenced = collect_referenced_project_files(&legacy);
        assert!(legacy_referenced.contains("living-room.jpg"));
    }
}
