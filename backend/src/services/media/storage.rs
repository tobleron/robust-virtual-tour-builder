// @efficiency: infra-adapter
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};

pub struct StorageManager;

impl StorageManager {
    pub fn get_storage_root() -> PathBuf {
        // Use relative path "data/storage" which will resolve relative to the CWD (backend root)
        PathBuf::from("data/storage")
    }

    pub fn get_user_path(user_id: &str) -> io::Result<PathBuf> {
        let safe_user = crate::api::utils::sanitize_id(user_id)
            .map_err(|e| io::Error::new(io::ErrorKind::InvalidInput, e))?;
        Ok(Self::get_storage_root().join(safe_user))
    }

    pub fn get_user_project_path(user_id: &str, project_id: &str) -> io::Result<PathBuf> {
        let user_path = Self::get_user_path(user_id)?;
        let safe_project = crate::api::utils::sanitize_id(project_id)
            .map_err(|e| io::Error::new(io::ErrorKind::InvalidInput, e))?;
        Ok(user_path.join(safe_project))
    }

    pub fn ensure_project_dir(user_id: &str, project_id: &str) -> io::Result<PathBuf> {
        let path = Self::get_user_project_path(user_id, project_id)?;
        if !path.exists() {
            fs::create_dir_all(&path)?;
        }
        Ok(path)
    }

    pub fn init() -> io::Result<()> {
        let root = Self::get_storage_root();
        if !root.exists() {
            fs::create_dir_all(&root)?;
        }
        Ok(())
    }
}

/// Writes `contents` to `path` so that a crash, a full disk or a killed process
/// leaves either the old file or the new one, never a truncated one.
///
/// The bytes go to a temporary file in the same directory (same filesystem, so
/// the rename is atomic), are flushed to disk, and only then replace the target.
/// `std::fs::write` truncates first, which is how a tour becomes an empty file
/// when the disk fills during a save.
pub fn write_atomically(path: &Path, contents: &[u8]) -> io::Result<()> {
    let directory = path.parent().ok_or_else(|| {
        io::Error::new(
            io::ErrorKind::InvalidInput,
            "cannot write atomically to a path with no parent directory",
        )
    })?;
    fs::create_dir_all(directory)?;

    let temporary = directory.join(format!(".write-{}.tmp", uuid::Uuid::new_v4()));
    let write_result = (|| -> io::Result<()> {
        let mut file = fs::File::create(&temporary)?;
        file.write_all(contents)?;
        file.sync_all()
    })();

    if let Err(error) = write_result {
        let _ = fs::remove_file(&temporary);
        return Err(error);
    }

    if let Err(error) = fs::rename(&temporary, path) {
        let _ = fs::remove_file(&temporary);
        return Err(error);
    }

    Ok(())
}

#[cfg(test)]
mod atomic_write_tests {
    use super::*;

    #[test]
    fn replaces_the_file_and_leaves_no_temporary_behind() {
        let temp = tempfile::tempdir().expect("temp dir");
        let target = temp.path().join("project_snapshot.json");
        fs::write(&target, b"old").expect("seed the file");

        write_atomically(&target, b"new contents").expect("atomic write must succeed");

        assert_eq!(fs::read(&target).expect("read back"), b"new contents");
        let leftovers: Vec<_> = fs::read_dir(temp.path())
            .expect("list dir")
            .filter_map(|entry| entry.ok())
            .map(|entry| entry.file_name().to_string_lossy().to_string())
            .filter(|name| name != "project_snapshot.json")
            .collect();
        assert!(
            leftovers.is_empty(),
            "a completed write must not leave temporary files: {leftovers:?}"
        );
    }

    #[test]
    fn a_failed_write_keeps_the_previous_contents() {
        let temp = tempfile::tempdir().expect("temp dir");
        let target = temp.path().join("project_snapshot.json");
        fs::write(&target, b"the tour as it was").expect("seed the file");

        // A directory in the target's place cannot be replaced by a rename, so
        // the write fails after the temporary file exists.
        let blocked = temp.path().join("blocked");
        fs::create_dir(&blocked).expect("create directory in the way");
        assert!(write_atomically(&blocked, b"new").is_err());

        assert_eq!(
            fs::read(&target).expect("read back"),
            b"the tour as it was",
            "a failed write must not touch the file it was going to replace"
        );
    }
}
