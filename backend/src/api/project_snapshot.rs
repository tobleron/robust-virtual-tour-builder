use actix_web::{HttpMessage, HttpRequest, HttpResponse, web};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use uuid::Uuid;

use crate::models::{AppError, User};
use crate::services::media::StorageManager;

use super::{
    MAX_MANUAL_SNAPSHOTS, MAX_PROJECT_SNAPSHOTS, SNAPSHOT_FILENAME, SNAPSHOT_HISTORY_DIR,
    project_assets,
};

const LEGACY_PROJECT_FILENAME: &str = "project.json";

/// One lock per project, so saves for the same project serialise and saves for
/// different projects do not wait on each other.
///
/// Process-local on purpose: actix runs its workers as threads inside one
/// process, so this covers every request this server handles. Two server
/// processes sharing the same storage would need a file lock instead. Entries
/// are kept for the life of the process; one small entry per project is the
/// price of not racing to remove them.
static PROJECT_SNAPSHOT_LOCKS: once_cell::sync::Lazy<
    tokio::sync::Mutex<HashMap<String, Arc<tokio::sync::Mutex<()>>>>,
> = once_cell::sync::Lazy::new(|| tokio::sync::Mutex::new(HashMap::new()));

pub(super) fn default_snapshot_origin() -> String {
    "auto".to_string()
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SnapshotSyncPayload {
    pub session_id: Option<String>,
    pub project_data: serde_json::Value,
    pub save_origin: Option<String>,
    /// The version the tab had when it made this edit. Absent means "no
    /// baseline" - a first save, or a client that does not track versions yet -
    /// and the write is unconditional, as every write used to be.
    pub base_updated_at: Option<String>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SnapshotSyncResponse {
    pub session_id: String,
    pub updated_at: String,
    pub scene_count: usize,
    pub hotspot_count: usize,
}

#[derive(Serialize, Deserialize, Clone)]
#[serde(rename_all = "camelCase")]
pub(super) struct SnapshotHistoryEnvelope {
    pub(super) snapshot_id: String,
    pub(super) created_at: String,
    pub(super) tour_name: String,
    pub(super) scene_count: usize,
    pub(super) hotspot_count: usize,
    pub(super) content_hash: String,
    #[serde(default = "default_snapshot_origin")]
    pub(super) origin: String,
    pub(super) project_data: serde_json::Value,
}

/// The part of a history entry the list needs. Deserialising into this skips
/// `projectData` without building it: listing nine snapshots used to parse nine
/// whole tours, allocations and all, on every request.
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub(super) struct SnapshotHistoryMeta {
    pub(super) snapshot_id: String,
    pub(super) created_at: String,
    #[serde(default)]
    pub(super) tour_name: String,
    #[serde(default)]
    pub(super) scene_count: usize,
    #[serde(default)]
    pub(super) hotspot_count: usize,
    #[serde(default)]
    pub(super) content_hash: String,
    #[serde(default = "default_snapshot_origin")]
    pub(super) origin: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SnapshotHistoryItem {
    pub snapshot_id: String,
    pub created_at: String,
    pub tour_name: String,
    pub scene_count: usize,
    pub hotspot_count: usize,
    pub content_hash: String,
    pub origin: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SnapshotRestoreResponse {
    pub session_id: String,
    pub snapshot_id: String,
    pub project_data: serde_json::Value,
}

pub(super) fn count_hotspots(project_data: &serde_json::Value) -> usize {
    project_data
        .get("scenes")
        .and_then(|value| value.as_array())
        .map(|scenes| {
            scenes
                .iter()
                .map(|scene| {
                    scene
                        .get("hotspots")
                        .and_then(|value| value.as_array())
                        .map(|hotspots| hotspots.len())
                        .unwrap_or(0)
                })
                .sum()
        })
        .unwrap_or(0)
}

pub(super) fn scene_count(project_data: &serde_json::Value) -> usize {
    project_data
        .get("scenes")
        .and_then(|value| value.as_array())
        .map(|scenes| scenes.len())
        .unwrap_or(0)
}

pub(super) fn project_tour_name(project_data: &serde_json::Value) -> String {
    project_data
        .get("tourName")
        .and_then(|value| value.as_str())
        .unwrap_or("Untitled Tour")
        .to_string()
}

/// Runs `work` under the lock for one project's snapshot state.
///
/// An autosave and a manual save for the same project both read and rewrite the
/// current snapshot and the history, so two of them running at once can leave
/// the current snapshot holding one tour while the newest history entry holds
/// another. This is the seam that lock lives behind.
pub(super) async fn with_project_lock<F, T>(user_id: &str, project_id: &str, work: F) -> T
where
    F: std::future::Future<Output = T>,
{
    let key = format!("{user_id}/{project_id}");
    let lock = {
        let mut locks = PROJECT_SNAPSHOT_LOCKS.lock().await;
        Arc::clone(
            locks
                .entry(key)
                .or_insert_with(|| Arc::new(tokio::sync::Mutex::new(()))),
        )
    };
    let _guard = lock.lock_owned().await;
    work.await
}

pub(super) fn snapshot_history_dir(project_dir: &Path) -> PathBuf {
    project_dir.join(SNAPSHOT_HISTORY_DIR)
}

pub(super) fn snapshot_content_hash(project_data: &serde_json::Value) -> Result<String, AppError> {
    let serialized = serde_json::to_vec(project_data).map_err(|error| {
        AppError::InternalError(format!("Serialize snapshot hash failed: {}", error))
    })?;
    let mut hasher = Sha256::new();
    hasher.update(serialized);
    Ok(format!("{:x}", hasher.finalize()))
}

pub(super) fn write_current_snapshot(
    project_dir: &Path,
    project_data: &serde_json::Value,
) -> Result<(), AppError> {
    let snapshot_path = project_dir.join(SNAPSHOT_FILENAME);
    let serialized = serde_json::to_string_pretty(project_data).map_err(|error| {
        AppError::InternalError(format!("Serialize snapshot failed: {}", error))
    })?;
    /* Atomic: a crash or a full disk during a save used to leave a truncated
    project_snapshot.json, which is the tour itself. */
    crate::services::media::write_atomically(&snapshot_path, serialized.as_bytes())
        .map_err(AppError::IoError)
}

pub(super) fn load_snapshot_history(
    project_dir: &Path,
) -> Result<Vec<SnapshotHistoryEnvelope>, AppError> {
    let entries = load_snapshot_history_files(project_dir)?
        .into_iter()
        .map(|(_, envelope)| envelope)
        .collect();
    Ok(entries)
}

fn load_snapshot_history_files(
    project_dir: &Path,
) -> Result<Vec<(PathBuf, SnapshotHistoryEnvelope)>, AppError> {
    load_history_files::<SnapshotHistoryEnvelope>(project_dir)
}

/// History entries with only their metadata parsed, newest first.
pub(super) fn load_snapshot_history_meta(
    project_dir: &Path,
) -> Result<Vec<(PathBuf, SnapshotHistoryMeta)>, AppError> {
    load_history_files::<SnapshotHistoryMeta>(project_dir)
}

/// Anything a history file can be read into. Both shapes carry the timestamp
/// the list is sorted by, so the reader stays generic over them.
trait HistoryEntry: serde::de::DeserializeOwned {
    fn created_at(&self) -> &str;
}

impl HistoryEntry for SnapshotHistoryEnvelope {
    fn created_at(&self) -> &str {
        &self.created_at
    }
}

impl HistoryEntry for SnapshotHistoryMeta {
    fn created_at(&self) -> &str {
        &self.created_at
    }
}

fn load_history_files<T>(project_dir: &Path) -> Result<Vec<(PathBuf, T)>, AppError>
where
    T: HistoryEntry,
{
    let history_dir = snapshot_history_dir(project_dir);
    if !history_dir.exists() {
        return Ok(Vec::new());
    }

    let mut entries: Vec<(PathBuf, T)> = Vec::new();
    for entry in std::fs::read_dir(&history_dir).map_err(AppError::IoError)? {
        let entry = entry.map_err(AppError::IoError)?;
        if !entry.file_type().map_err(AppError::IoError)?.is_file() {
            continue;
        }
        let path = entry.path();
        /* One unreadable file must not fail the whole history. Before this, a
        single truncated snapshot (the shape a crash mid-write leaves behind)
        made every later save, list and restore for that project fail. The file
        is kept on disk and skipped, so nothing is thrown away silently. */
        let raw = match std::fs::read_to_string(&path) {
            Ok(raw) => raw,
            Err(error) => {
                tracing::warn!(
                    path = %path.display(),
                    error = %error,
                    "SNAPSHOT_HISTORY_UNREADABLE"
                );
                continue;
            }
        };
        let envelope = match serde_json::from_str::<T>(&raw) {
            Ok(envelope) => envelope,
            Err(error) => {
                tracing::warn!(
                    path = %path.display(),
                    error = %error,
                    "SNAPSHOT_HISTORY_CORRUPT"
                );
                continue;
            }
        };
        entries.push((path, envelope));
    }

    entries.sort_by(|a, b| b.1.created_at().cmp(a.1.created_at()));
    Ok(entries)
}

pub(super) fn prune_snapshot_history(project_dir: &Path) -> Result<(), AppError> {
    /* Automatic snapshots and manual checkpoints have separate budgets. A
    person who takes a checkpoint and then autosaves a few times must not lose
    it: before this, every save pruned purely by age, so an autosave could
    delete the checkpoint it was made against. */
    let file_entries = load_snapshot_history_files(project_dir)?;
    let mut automatic_kept = 0usize;
    let mut manual_kept = 0usize;
    for (path, envelope) in file_entries.into_iter() {
        let keep = if envelope.origin == "manual" {
            manual_kept += 1;
            manual_kept <= MAX_MANUAL_SNAPSHOTS
        } else {
            automatic_kept += 1;
            automatic_kept <= MAX_PROJECT_SNAPSHOTS
        };
        if !keep {
            std::fs::remove_file(path).map_err(AppError::IoError)?;
        }
    }

    Ok(())
}

pub(super) fn persist_snapshot_history(
    project_dir: &Path,
    project_data: &serde_json::Value,
    origin: &str,
) -> Result<SnapshotHistoryEnvelope, AppError> {
    let history_dir = snapshot_history_dir(project_dir);
    std::fs::create_dir_all(&history_dir).map_err(AppError::IoError)?;

    let content_hash = snapshot_content_hash(project_data)?;
    let existing_history = load_snapshot_history_files(project_dir)?;
    if let Some((latest_path, existing_latest)) = existing_history.first()
        && existing_latest.content_hash == content_hash
    {
        if existing_latest.origin == "auto" && origin == "manual" {
            let mut upgraded = existing_latest.clone();
            upgraded.origin = "manual".to_string();
            let serialized = serde_json::to_string_pretty(&upgraded).map_err(|error| {
                AppError::InternalError(format!("Serialize snapshot history failed: {}", error))
            })?;
            crate::services::media::write_atomically(latest_path, serialized.as_bytes())
                .map_err(AppError::IoError)?;
            return Ok(upgraded);
        }
        return Ok(existing_latest.clone());
    }

    let created_at = chrono::Utc::now().to_rfc3339();
    let snapshot_id = Uuid::new_v4().to_string();
    let envelope = SnapshotHistoryEnvelope {
        snapshot_id: snapshot_id.clone(),
        created_at: created_at.clone(),
        tour_name: project_tour_name(project_data),
        scene_count: scene_count(project_data),
        hotspot_count: count_hotspots(project_data),
        content_hash,
        origin: origin.to_string(),
        project_data: project_data.clone(),
    };

    let filename = format!(
        "snapshot_{}_{}.json",
        chrono::Utc::now().format("%Y%m%dT%H%M%S%.3fZ"),
        snapshot_id
    );
    let serialized = serde_json::to_string_pretty(&envelope).map_err(|error| {
        AppError::InternalError(format!("Serialize snapshot history failed: {}", error))
    })?;
    crate::services::media::write_atomically(&history_dir.join(filename), serialized.as_bytes())
        .map_err(AppError::IoError)?;
    prune_snapshot_history(project_dir)?;
    Ok(envelope)
}

#[cfg(test)]
mod tests {
    use super::*;

    /* A broker's autosave and their manual checkpoint can run at the same
    time. Both rewrite the current snapshot and the history, so if they overlap
    the project can end up holding one tour while the history says another.
    This test runs two saves for one project at once and fails if their work
    overlaps at all. */
    #[tokio::test]
    async fn two_saves_for_one_project_do_not_overlap() {
        use std::sync::atomic::{AtomicUsize, Ordering};

        let active = Arc::new(AtomicUsize::new(0));
        let peak = Arc::new(AtomicUsize::new(0));

        let save = |active: Arc<AtomicUsize>, peak: Arc<AtomicUsize>| async move {
            let now = active.fetch_add(1, Ordering::SeqCst) + 1;
            peak.fetch_max(now, Ordering::SeqCst);
            tokio::time::sleep(std::time::Duration::from_millis(50)).await;
            active.fetch_sub(1, Ordering::SeqCst);
        };

        tokio::join!(
            with_project_lock(
                "user-1",
                "project-1",
                save(Arc::clone(&active), Arc::clone(&peak))
            ),
            with_project_lock(
                "user-1",
                "project-1",
                save(Arc::clone(&active), Arc::clone(&peak))
            ),
        );

        assert_eq!(
            peak.load(Ordering::SeqCst),
            1,
            "two saves for the same project must never run at the same time"
        );
    }

    /* A create that gets retried must not leave two tours in the dashboard. The
    same idempotency key has to resolve to the same session, and a different key
    to a different one. */
    #[tokio::test]
    async fn a_retried_create_reuses_the_same_session() {
        let user = format!("idem-test-{}", Uuid::new_v4());
        let key = format!("key-{}", Uuid::new_v4());

        let first = resolve_created_session(&user, Some(&key))
            .await
            .expect("first create");
        let retry = resolve_created_session(&user, Some(&key))
            .await
            .expect("retry");
        let other = resolve_created_session(&user, Some(&format!("{key}-other")))
            .await
            .expect("other create");

        assert_eq!(first, retry, "a retried create must reuse its project");
        assert_ne!(first, other, "a different key must create a new project");

        let _ = std::fs::remove_dir_all(StorageManager::get_user_path(&user).expect("user path"));
    }

    /* The lock is per project: one user's save must not wait behind another
    project's save, or a busy project would slow every other one down.

    The two saves have to meet inside their critical sections, so they wait for
    each other at a barrier. A shared lock would leave the first waiting until
    the timeout, which is a failure with a reason rather than a timing accident:
    the earlier version of this test counted overlapping sleeps on a
    single-threaded runtime and failed whenever one save finished before the
    other started. */
    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn saves_for_different_projects_run_concurrently() {
        let barrier = Arc::new(tokio::sync::Barrier::new(2));

        let save = |barrier: Arc<tokio::sync::Barrier>| async move {
            tokio::time::timeout(std::time::Duration::from_secs(5), barrier.wait())
                .await
                .is_ok()
        };

        let (first, second) = tokio::join!(
            with_project_lock("user-1", "project-1", save(Arc::clone(&barrier))),
            with_project_lock("user-1", "project-2", save(Arc::clone(&barrier))),
        );

        assert!(
            first,
            "project-1 never reached its critical section at the same time as project-2: the lock is not per project"
        );
        assert!(
            second,
            "project-2 never reached its critical section at the same time as project-1: the lock is not per project"
        );
    }

    /* A manual checkpoint is a thing the person deliberately made. Autosaves
    used to prune purely by age, so ten autos after a checkpoint deleted it. */
    #[test]
    fn pruning_keeps_a_manual_checkpoint_among_autosaves() -> Result<(), Box<dyn std::error::Error>>
    {
        let temp = tempfile::tempdir()?;
        let project_dir = temp.path();

        let manual = serde_json::json!({
            "tourName": "Checkpoint",
            "inventory": {},
            "sceneOrder": [],
            "scenes": [],
        });
        let checkpoint = persist_snapshot_history(project_dir, &manual, "manual")?;

        for save in 0..12 {
            let data = serde_json::json!({
                "tourName": format!("Autosave {save}"),
                "inventory": {},
                "sceneOrder": [],
                "scenes": [],
            });
            persist_snapshot_history(project_dir, &data, "auto")?;
        }

        let history = load_snapshot_history(project_dir)?;
        let manual_entries = history
            .iter()
            .filter(|entry| entry.origin == "manual")
            .count();
        let auto_entries = history
            .iter()
            .filter(|entry| entry.origin == "auto")
            .count();

        assert_eq!(
            manual_entries, 1,
            "the manual checkpoint must survive the autosaves that followed it"
        );
        assert_eq!(
            auto_entries, MAX_PROJECT_SNAPSHOTS,
            "automatic snapshots keep their own budget"
        );
        assert!(
            history
                .iter()
                .any(|entry| entry.snapshot_id == checkpoint.snapshot_id),
            "the checkpoint must still be the same snapshot"
        );
        Ok(())
    }

    #[test]
    fn a_corrupt_history_file_does_not_stop_saving() -> Result<(), Box<dyn std::error::Error>> {
        let temp = tempfile::tempdir()?;
        let project_dir = temp.path();
        let project_data = serde_json::json!({
            "tourName": "Corrupt Neighbour",
            "inventory": {},
            "sceneOrder": [],
            "scenes": [],
        });
        persist_snapshot_history(project_dir, &project_data, "auto")?;

        // The shape a crash mid-write leaves behind.
        std::fs::write(
            snapshot_history_dir(project_dir).join("snapshot_broken.json"),
            b"{ truncated",
        )?;

        let history = load_snapshot_history(project_dir)?;
        assert_eq!(
            history.len(),
            1,
            "the readable snapshot must still be listed"
        );

        let second = serde_json::json!({
            "tourName": "Still Saving",
            "inventory": {},
            "sceneOrder": [],
            "scenes": [],
        });
        persist_snapshot_history(project_dir, &second, "manual")?;
        assert_eq!(
            load_snapshot_history(project_dir)?.len(),
            2,
            "saving must keep working next to a corrupt history file"
        );
        Ok(())
    }

    #[test]
    fn persist_snapshot_history_upgrades_auto_origin_for_identical_manual_save()
    -> Result<(), Box<dyn std::error::Error>> {
        let temp = tempfile::tempdir()?;
        let project_dir = temp.path();
        let project_data = serde_json::json!({
            "tourName": "Origin Test",
            "inventory": {},
            "sceneOrder": [],
            "scenes": [],
        });

        let initial = persist_snapshot_history(project_dir, &project_data, "auto")?;
        let upgraded = persist_snapshot_history(project_dir, &project_data, "manual")?;

        assert_eq!(initial.snapshot_id, upgraded.snapshot_id);
        assert_eq!(upgraded.origin, "manual");

        let history = load_snapshot_history(project_dir)?;
        assert_eq!(history.len(), 1);
        assert_eq!(history[0].origin, "manual");

        Ok(())
    }
}

pub(super) fn snapshot_item_from_meta(meta: &SnapshotHistoryMeta) -> SnapshotHistoryItem {
    SnapshotHistoryItem {
        snapshot_id: meta.snapshot_id.clone(),
        created_at: meta.created_at.clone(),
        tour_name: meta.tour_name.clone(),
        scene_count: meta.scene_count,
        hotspot_count: meta.hotspot_count,
        content_hash: meta.content_hash.clone(),
        origin: meta.origin.clone(),
    }
}

pub(super) fn snapshot_item_from_envelope(
    envelope: &SnapshotHistoryEnvelope,
) -> SnapshotHistoryItem {
    SnapshotHistoryItem {
        snapshot_id: envelope.snapshot_id.clone(),
        created_at: envelope.created_at.clone(),
        tour_name: envelope.tour_name.clone(),
        scene_count: envelope.scene_count,
        hotspot_count: envelope.hotspot_count,
        content_hash: envelope.content_hash.clone(),
        origin: envelope.origin.clone(),
    }
}

pub(super) fn read_snapshot(project_dir: &Path) -> Result<serde_json::Value, AppError> {
    let snapshot_path = resolve_snapshot_path(project_dir)?;
    let raw = std::fs::read_to_string(snapshot_path).map_err(AppError::IoError)?;
    serde_json::from_str::<serde_json::Value>(&raw)
        .map_err(|error| AppError::ValidationError(format!("Invalid snapshot JSON: {}", error)))
}

pub(super) fn resolve_snapshot_path(project_dir: &Path) -> Result<PathBuf, AppError> {
    let snapshot_path = project_dir.join(SNAPSHOT_FILENAME);
    if snapshot_path.exists() {
        return Ok(snapshot_path);
    }

    let legacy_path = project_dir.join(LEGACY_PROJECT_FILENAME);
    if legacy_path.exists() {
        return Ok(legacy_path);
    }

    Err(AppError::IoError(std::io::Error::new(
        std::io::ErrorKind::NotFound,
        format!(
            "Neither {} nor {} exists in {}",
            SNAPSHOT_FILENAME,
            LEGACY_PROJECT_FILENAME,
            project_dir.display()
        ),
    )))
}

pub(super) fn validate_snapshot_project(
    project_data: &serde_json::Value,
) -> Result<serde_json::Value, AppError> {
    let obj = project_data.as_object().ok_or_else(|| {
        AppError::ValidationError("Snapshot payload must be a JSON object".into())
    })?;
    if !obj.contains_key("inventory") {
        return Err(AppError::ValidationError(
            "Snapshot payload missing required key: inventory".into(),
        ));
    }
    if !obj.contains_key("sceneOrder") {
        return Err(AppError::ValidationError(
            "Snapshot payload missing required key: sceneOrder".into(),
        ));
    }
    Ok(project_data.clone())
}

const IDEMPOTENCY_DIR: &str = ".idempotency";

/// The key the client sends on every write. Only keys that are safe as a file
/// name are honoured; anything else is treated as absent.
fn idempotency_key(req: &HttpRequest) -> Option<String> {
    req.headers()
        .get("X-Idempotency-Key")
        .and_then(|value| value.to_str().ok())
        .map(|raw| raw.trim().to_string())
        .filter(|key| {
            !key.is_empty()
                && key.len() <= 128
                && key
                    .chars()
                    .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
        })
}

/// A create that gets retried must not make a second project.
///
/// A save with no session id is a create, and the client retries writes when a
/// response is lost - so the same save could arrive twice and leave two tours
/// with the same name in the dashboard. The first request claims the key by
/// creating a file that holds the session id it minted; a retry finds that file
/// and saves into the project that already exists.
async fn resolve_created_session(user_id: &str, key: Option<&str>) -> Result<String, AppError> {
    let key = match key {
        Some(key) => key,
        None => return Ok(Uuid::new_v4().to_string()),
    };
    let user_root = StorageManager::get_user_path(user_id).map_err(AppError::IoError)?;
    let dir = user_root.join(IDEMPOTENCY_DIR);
    std::fs::create_dir_all(&dir).map_err(AppError::IoError)?;
    let path = dir.join(format!("{key}.session"));
    for _ in 0..50 {
        match std::fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&path)
        {
            Ok(mut file) => {
                use std::io::Write;
                let session_id = Uuid::new_v4().to_string();
                file.write_all(session_id.as_bytes())
                    .map_err(AppError::IoError)?;
                return Ok(session_id);
            }
            Err(err) if err.kind() == std::io::ErrorKind::AlreadyExists => {
                if let Ok(existing) = std::fs::read_to_string(&path) {
                    let existing = existing.trim();
                    if !existing.is_empty() {
                        return Ok(existing.to_string());
                    }
                }
                // The winner has created the file but not written the id yet.
                tokio::time::sleep(std::time::Duration::from_millis(10)).await;
            }
            Err(err) => return Err(AppError::IoError(err)),
        }
    }
    Ok(Uuid::new_v4().to_string())
}

/// The version of the project on disk, as the snapshot history records it.
/// Empty when the project has no history yet.
pub(super) fn current_updated_at(project_dir: &Path) -> String {
    load_snapshot_history(project_dir)
        .ok()
        .and_then(|history| history.first().map(|entry| entry.created_at.clone()))
        .unwrap_or_default()
}

pub(super) async fn sync_snapshot(
    req: HttpRequest,
    payload: web::Json<SnapshotSyncPayload>,
) -> Result<HttpResponse, AppError> {
    let user = req
        .extensions()
        .get::<User>()
        .cloned()
        .ok_or(AppError::Unauthorized("Authentication required".into()))?;

    let payload = payload.into_inner();
    let validated_project = validate_snapshot_project(&payload.project_data)?;
    let session_id = match payload.session_id.filter(|id| !id.trim().is_empty()) {
        Some(session_id) => session_id,
        None => resolve_created_session(&user.id, idempotency_key(&req).as_deref()).await?,
    };

    let project_dir =
        StorageManager::ensure_project_dir(&user.id, &session_id).map_err(AppError::IoError)?;
    let base_updated_at = payload.base_updated_at.clone();
    let history_entry = with_project_lock(&user.id, &session_id, async {
        /* Two tabs on one tour: without this the second save silently replaced
           the first, and both tabs said "All changes saved". */
        if let Some(base) = base_updated_at
            .as_deref()
            .map(str::trim)
            .filter(|base| !base.is_empty())
        {
            let current = load_snapshot_history(&project_dir)
                .ok()
                .and_then(|history| history.first().map(|entry| entry.created_at.clone()));
            if let Some(current) = current.as_deref()
                && current != base
            {
                return Err(AppError::Conflict(format!(
                    "This tour was changed somewhere else. The version on screen was based on {base}, and the server holds {current}."
                )));
            }
        }
        write_current_snapshot(&project_dir, &validated_project)?;
        persist_snapshot_history(
            &project_dir,
            &validated_project,
            payload.save_origin.as_deref().unwrap_or("auto"),
        )
    })
    .await?;

    let response = SnapshotSyncResponse {
        session_id,
        updated_at: history_entry.created_at,
        scene_count: scene_count(&validated_project),
        hotspot_count: count_hotspots(&validated_project),
    };

    Ok(HttpResponse::Ok().json(response))
}

pub(super) async fn list_project_snapshots(
    req: HttpRequest,
    path: web::Path<String>,
) -> Result<HttpResponse, AppError> {
    let user = req
        .extensions()
        .get::<User>()
        .cloned()
        .ok_or(AppError::Unauthorized("Authentication required".into()))?;
    let session_id = path.into_inner();
    let project_dir =
        StorageManager::get_user_project_path(&user.id, &session_id).map_err(AppError::IoError)?;

    let history = load_snapshot_history(&project_dir)?
        .into_iter()
        .map(|entry| snapshot_item_from_envelope(&entry))
        .collect::<Vec<_>>();

    Ok(HttpResponse::Ok().json(history))
}

pub(super) async fn load_project_snapshot(
    req: HttpRequest,
    path: web::Path<(String, String)>,
) -> Result<HttpResponse, AppError> {
    let user = req
        .extensions()
        .get::<User>()
        .cloned()
        .ok_or(AppError::Unauthorized("Authentication required".into()))?;
    let (session_id, snapshot_id) = path.into_inner();
    let user_root = StorageManager::get_user_path(&user.id).map_err(AppError::IoError)?;
    let project_dir =
        StorageManager::get_user_project_path(&user.id, &session_id).map_err(AppError::IoError)?;

    let history = load_snapshot_history(&project_dir)?;
    let snapshot = history
        .into_iter()
        .find(|entry| entry.snapshot_id == snapshot_id)
        .ok_or_else(|| AppError::ValidationError("Snapshot not found".into()))?;

    project_assets::repair_missing_project_assets(
        &user_root,
        &project_dir,
        &snapshot.project_data,
    )?;

    Ok(HttpResponse::Ok().json(SnapshotRestoreResponse {
        session_id,
        snapshot_id,
        project_data: snapshot.project_data,
    }))
}

pub(super) async fn restore_project_snapshot(
    req: HttpRequest,
    path: web::Path<(String, String)>,
) -> Result<HttpResponse, AppError> {
    let user = req
        .extensions()
        .get::<User>()
        .cloned()
        .ok_or(AppError::Unauthorized("Authentication required".into()))?;
    let (session_id, snapshot_id) = path.into_inner();
    let project_dir =
        StorageManager::get_user_project_path(&user.id, &session_id).map_err(AppError::IoError)?;

    let history = load_snapshot_history(&project_dir)?;
    let restored = history
        .into_iter()
        .find(|entry| entry.snapshot_id == snapshot_id)
        .ok_or_else(|| AppError::ValidationError("Snapshot not found".into()))?;

    let latest_entry = with_project_lock(&user.id, &session_id, async {
        write_current_snapshot(&project_dir, &restored.project_data)?;
        persist_snapshot_history(&project_dir, &restored.project_data, "manual")
    })
    .await?;

    Ok(HttpResponse::Ok().json(SnapshotRestoreResponse {
        session_id,
        snapshot_id: latest_entry.snapshot_id,
        project_data: restored.project_data,
    }))
}
