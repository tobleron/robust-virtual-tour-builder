use actix_multipart::Multipart;
use actix_web::{HttpMessage, HttpRequest, HttpResponse, web};
use serde::{Deserialize, Serialize};
use serde_json::json;
use std::io::{Seek, SeekFrom};
use std::path::{Path, PathBuf};

use crate::api::project_multipart;
use crate::models::{AppError, User};
use crate::services::media::StorageManager;
use crate::services::project;

use super::project_snapshot;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SnapshotAssetSyncResponse {
    pub session_id: String,
    pub stored_files: usize,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BulkDeleteDashboardProjectsPayload {
    pub session_ids: Vec<String>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BulkDeleteDashboardProjectsFailure {
    pub session_id: String,
    pub error: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BulkDeleteDashboardProjectsResponse {
    pub ok: bool,
    pub requested_count: usize,
    pub deleted_count: usize,
    pub deleted_session_ids: Vec<String>,
    pub failures: Vec<BulkDeleteDashboardProjectsFailure>,
}

pub(super) fn persist_project_asset(
    project_dir: &Path,
    filename: &str,
    temp_path: &Path,
) -> Result<(), AppError> {
    let safe_filename =
        crate::api::utils::sanitize_filename(filename).map_err(AppError::ValidationError)?;
    let target_path = if safe_filename == "logo_upload" {
        project_dir.join("logo_upload")
    } else {
        let images_dir = project_dir.join("images");
        std::fs::create_dir_all(&images_dir).map_err(AppError::IoError)?;
        images_dir.join(safe_filename)
    };
    std::fs::copy(temp_path, target_path).map_err(AppError::IoError)?;
    Ok(())
}

pub(super) fn find_existing_project_asset(project_dir: &Path, filename: &str) -> Option<PathBuf> {
    let images_path = project_dir.join("images").join(filename);
    if images_path.exists() && images_path.is_file() {
        return Some(images_path);
    }

    let root_path = project_dir.join(filename);
    if root_path.exists() && root_path.is_file() {
        return Some(root_path);
    }

    None
}

/// A project's assets come from that project and nowhere else.
///
/// This used to walk the user's other project directories and copy a file with
/// a matching name into this one, to "repair" a reference whose file was gone.
/// Auto-generated names collide across tours - 001_Untagged.webp, image.jpg -
/// so the walk put another tour's photo into this one, and the app went on
/// saying all changes were saved. That is a confident wrong answer about
/// somebody's listing, which is worse than an honest gap.
///
/// Nothing inside a single project directory is a second copy of an image (the
/// snapshot store holds JSON only), so there is no within-project repair to do
/// here: a referenced file that is gone is reported, and the viewer shows the
/// missing-image card.
pub(super) fn report_missing_project_assets(
    project_dir: &Path,
    project_data: &serde_json::Value,
) -> Result<(), AppError> {
    let referenced_files =
        crate::api::project_logic::reference::collect_referenced_project_files(project_data);
    if referenced_files.is_empty() {
        return Ok(());
    }

    let missing_files: Vec<String> = referenced_files
        .into_iter()
        .filter(|filename| find_existing_project_asset(project_dir, filename).is_none())
        .collect();

    if !missing_files.is_empty() {
        tracing::warn!(
            module = "ProjectAssets",
            project = %project_dir.display(),
            missing = ?missing_files,
            "PROJECT_ASSETS_MISSING"
        );
    }

    Ok(())
}

pub(super) async fn load_project(
    req: HttpRequest,
    payload: Multipart,
) -> Result<HttpResponse, AppError> {
    let user = req
        .extensions()
        .get::<User>()
        .cloned()
        .ok_or(AppError::Unauthorized("Authentication required".into()))?;

    tracing::info!(module = "ProjectManager", user_id = %user.id, "LOAD_PROJECT_START");

    let mut temp_upload = project_multipart::save_multipart_to_tempfile(payload).await?;

    temp_upload
        .seek(SeekFrom::Start(0))
        .map_err(AppError::IoError)?;
    let result_zip_file =
        actix_web::web::block(move || project::process_uploaded_project_zip(temp_upload))
            .await
            .map_err(|error| AppError::InternalError(error.to_string()))??;
    let file = result_zip_file.reopen().map_err(AppError::IoError)?;
    let named_file = actix_files::NamedFile::from_file(file, "project.zip")?;

    tracing::info!(module = "ProjectManager", user_id = %user.id, "LOAD_PROJECT_COMPLETE");

    Ok(named_file.into_response(&req))
}

pub(super) async fn sync_snapshot_assets(
    req: HttpRequest,
    payload: Multipart,
) -> Result<HttpResponse, AppError> {
    let user = req
        .extensions()
        .get::<User>()
        .cloned()
        .ok_or(AppError::Unauthorized("Authentication required".into()))?;

    let (_project_json, session_id_opt, temp_images) =
        project_multipart::parse_save_project_multipart(payload).await?;
    let session_id = session_id_opt
        .filter(|value| !value.trim().is_empty())
        .ok_or_else(|| AppError::ValidationError("Missing session_id for asset sync".into()))?;

    let project_dir =
        StorageManager::ensure_project_dir(&user.id, &session_id).map_err(AppError::IoError)?;

    let mut stored_files = 0usize;
    for (filename, temp_path) in &temp_images {
        persist_project_asset(&project_dir, filename, temp_path)?;
        stored_files += 1;
    }
    for (_, temp_path) in temp_images {
        let _ = std::fs::remove_file(temp_path);
    }

    Ok(HttpResponse::Ok().json(SnapshotAssetSyncResponse {
        session_id,
        stored_files,
    }))
}

pub(super) async fn delete_dashboard_project(
    req: HttpRequest,
    path: actix_web::web::Path<String>,
) -> Result<HttpResponse, AppError> {
    let user = req
        .extensions()
        .get::<User>()
        .cloned()
        .ok_or(AppError::Unauthorized("Authentication required".into()))?;
    let session_id = path.into_inner();
    delete_dashboard_project_dir(&user.id, &session_id)?;

    Ok(HttpResponse::Ok().json(json!({
        "ok": true,
        "sessionId": session_id
    })))
}

fn delete_dashboard_project_dir(user_id: &str, session_id: &str) -> Result<(), AppError> {
    let project_dir =
        StorageManager::get_user_project_path(user_id, session_id).map_err(AppError::IoError)?;

    if project_dir.exists() {
        std::fs::remove_dir_all(project_dir).map_err(AppError::IoError)?;
    }

    Ok(())
}

pub(super) async fn bulk_delete_dashboard_projects(
    req: HttpRequest,
    payload: web::Json<BulkDeleteDashboardProjectsPayload>,
) -> Result<HttpResponse, AppError> {
    let user = req
        .extensions()
        .get::<User>()
        .cloned()
        .ok_or(AppError::Unauthorized("Authentication required".into()))?;

    let mut deleted_session_ids = Vec::new();
    let mut failures = Vec::new();
    let mut seen = std::collections::HashSet::new();

    for raw_session_id in payload.into_inner().session_ids {
        let session_id = raw_session_id.trim().to_string();
        if session_id.is_empty() || !seen.insert(session_id.clone()) {
            continue;
        }

        match delete_dashboard_project_dir(&user.id, &session_id) {
            Ok(()) => deleted_session_ids.push(session_id),
            Err(error) => failures.push(BulkDeleteDashboardProjectsFailure {
                session_id,
                error: match error {
                    AppError::ValidationError(message)
                    | AppError::Unauthorized(message)
                    | AppError::InternalError(message) => message,
                    AppError::IoError(io_error) => io_error.to_string(),
                    other => other.to_string(),
                },
            }),
        }
    }

    let requested_count = deleted_session_ids.len() + failures.len();

    Ok(
        HttpResponse::Ok().json(BulkDeleteDashboardProjectsResponse {
            ok: failures.is_empty(),
            requested_count,
            deleted_count: deleted_session_ids.len(),
            deleted_session_ids,
            failures,
        }),
    )
}

pub(super) async fn cleanup_backend_cache(req: HttpRequest) -> Result<HttpResponse, AppError> {
    let _user = req
        .extensions()
        .get::<User>()
        .cloned()
        .ok_or(AppError::Unauthorized("Authentication required".into()))?;

    let mut removed_files = 0usize;
    let mut removed_dirs = 0usize;
    let temp_dir = PathBuf::from("temp");
    if temp_dir.exists() {
        for entry in std::fs::read_dir(&temp_dir).map_err(AppError::IoError)? {
            let entry = entry.map_err(AppError::IoError)?;
            let path = entry.path();
            if path.is_file() {
                if std::fs::remove_file(&path).is_ok() {
                    removed_files += 1;
                }
            } else if path.is_dir() && std::fs::remove_dir_all(&path).is_ok() {
                removed_dirs += 1;
            }
        }
    }

    Ok(HttpResponse::Ok().json(json!({
        "status": "ok",
        "removedFiles": removed_files,
        "removedDirs": removed_dirs
    })))
}

pub(super) async fn load_dashboard_project(
    req: HttpRequest,
    path: actix_web::web::Path<String>,
) -> Result<HttpResponse, AppError> {
    let user = req
        .extensions()
        .get::<User>()
        .cloned()
        .ok_or(AppError::Unauthorized("Authentication required".into()))?;
    let session_id = path.into_inner();
    let user_root = StorageManager::get_user_path(&user.id).map_err(AppError::IoError)?;
    let project_dir =
        StorageManager::get_user_project_path(&user.id, &session_id).map_err(AppError::IoError)?;
    let project_data = project_snapshot::read_snapshot(&project_dir)?;
    report_missing_project_assets(&project_dir, &project_data)?;
    /* The version this tab is now editing. Without it the first save from a
    freshly opened tab has no baseline and is written unconditionally, which
    is exactly how a second tab silently replaced the first. */
    let updated_at = project_snapshot::current_updated_at(&project_dir);
    Ok(HttpResponse::Ok().json(json!({
        "sessionId": session_id,
        "projectData": project_data,
        "updatedAt": updated_at
    })))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn project_json(filename: &str) -> serde_json::Value {
        serde_json::json!({
            "logo": serde_json::Value::Null,
            "scenes": [{
                "name": "Room 1",
                "file": format!("assets/images/{filename}"),
            }],
            "inventory": [],
        })
    }

    fn temp_root() -> PathBuf {
        std::env::temp_dir().join(format!("vtb-project-assets-{}", uuid::Uuid::new_v4()))
    }

    /* The regression this guards: a tour whose referenced file is gone used to
    have another tour's file with the same name copied into it, so a broker
    opened a client's tour and saw a different listing's room, with the app
    saying all changes were saved. */
    #[test]
    fn a_missing_asset_is_not_copied_in_from_another_project() {
        let root = temp_root();
        let project = root.join("project-a");
        let other_project = root.join("project-b");
        std::fs::create_dir_all(project.join("images")).unwrap();
        std::fs::create_dir_all(other_project.join("images")).unwrap();
        std::fs::write(
            other_project.join("images").join("image.jpg"),
            b"a different tour's photo",
        )
        .unwrap();

        report_missing_project_assets(&project, &project_json("image.jpg")).unwrap();

        assert!(
            !project.join("images").join("image.jpg").exists(),
            "a file from another project must never appear in this one"
        );
        std::fs::remove_dir_all(&root).ok();
    }

    #[test]
    fn a_present_asset_is_left_untouched() {
        let root = temp_root();
        let project = root.join("project-a");
        std::fs::create_dir_all(project.join("images")).unwrap();
        let own_file = project.join("images").join("image.jpg");
        std::fs::write(&own_file, b"this tour's own photo").unwrap();

        report_missing_project_assets(&project, &project_json("image.jpg")).unwrap();

        assert_eq!(
            std::fs::read(&own_file).unwrap(),
            b"this tour's own photo".to_vec()
        );
        std::fs::remove_dir_all(&root).ok();
    }
}
