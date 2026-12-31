//! Boot-time resolution of the two secrets the server signs and encrypts with.
//!
//! Order, per secret: the environment wins, then the file, then generation.
//! The environment first is what keeps an existing deployment untouched - a
//! server that still sets `JWT_SECRET` and `SESSION_KEY` behaves exactly as it
//! did before this module existed, and nobody is logged out by the change.
//!
//! Generation writes the value to `data/secrets/<NAME>.key`, mode 0600, one
//! atomic exclusive create; a loser of the race reads the winner's file rather
//! than overwriting it, so two processes starting together cannot end up with
//! two different keys. That directory lives on the same volume as the database,
//! so a container restart reuses the value and an image rebuild cannot contain
//! it.
//!
//! The refusals exist because a missing file next to a populated database is
//! not a first boot: it is a restore without the secrets, or a first boot on
//! somebody else's data. Both are a decision for the person operating the
//! server, so the server stops and says so instead of quietly logging everybody
//! out. The way through is `VTB_REGENERATE_SECRETS=1`, which is named for what
//! it does and is logged with its consequence.

use std::fmt;
use std::fs::{self, OpenOptions};
use std::io::{self, Read, Write};
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};

/// The shortest value any secret may have, in bytes.
pub const MIN_SECRET_LEN: usize = 64;

/// Set this to accept the consequence: new secrets, every existing session
/// invalid. Named for what it does rather than for what it fixes.
pub const REGENERATE_ENV: &str = "VTB_REGENERATE_SECRETS";

/// Where the generated values live when nothing says otherwise.
pub const DEFAULT_DIR: &str = "data/secrets";

/// What "long enough" means for one secret. Two numbers, because the two
/// secrets have different histories: an environment `SESSION_KEY` shorter than
/// 64 bytes has always been refused, while `JWT_SECRET` has only ever had to be
/// present. Keeping that split is what lets this change land on a running
/// deployment without refusing to start over a value the server accepted
/// yesterday.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Minimums {
    /// The shortest value accepted from the environment.
    pub env: usize,
    /// The shortest value accepted from a file, or written by generation.
    pub stored: usize,
}

/// An environment variable that points the resolver somewhere else, for
/// deployments that keep their data outside the working directory.
pub const DIR_ENV: &str = "SECRETS_DIR";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Source {
    /// Supplied by the environment; nothing was read or written.
    Environment,
    /// Read from the persisted file.
    File,
    /// Generated because neither the environment nor the file had a value.
    Generated,
    /// Generated for this process only, because the value could not be
    /// persisted and this is not production.
    Ephemeral,
}

#[derive(Debug, Clone)]
pub struct Resolved {
    pub value: String,
    pub source: Source,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Refusal {
    /// The variable is set, so an operator typed something, and it is too
    /// short. Never regenerated over: that would hide a typo and log everyone
    /// out at the same time.
    EnvTooShort {
        name: String,
        len: usize,
        min_len: usize,
    },
    /// The file exists and is too short, which means it was written by
    /// something other than this module or truncated.
    FileTooShort {
        name: String,
        path: PathBuf,
        len: usize,
        min_len: usize,
    },
    /// The file exists and cannot be read.
    FileUnreadable {
        name: String,
        path: PathBuf,
        detail: String,
    },
    /// The directory exists but the value cannot be written into it.
    DirNotWritable { dir: PathBuf, detail: String },
    /// No value anywhere, and the database holds data: a restore without the
    /// secrets, or a first boot on someone else's data.
    UnkeysData { name: String, path: PathBuf },
}

impl fmt::Display for Refusal {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Refusal::EnvTooShort { name, len, min_len } => write!(
                f,
                "{name} is set but is {len} bytes; it must be at least {min_len}. \
                 Fix the value, or unset it to let the server manage one."
            ),
            Refusal::FileTooShort {
                name,
                path,
                len,
                min_len,
            } => write!(
                f,
                "the {name} file at {} is {len} bytes; it must be at least {min_len}. \
                 Restore it from backup, or remove it and set {REGENERATE_ENV}=1 to accept \
                 that every existing session becomes invalid.",
                path.display()
            ),
            Refusal::FileUnreadable { name, path, detail } => write!(
                f,
                "the {name} file at {} cannot be read ({detail}). Check its permissions and \
                 restore it from backup if it is damaged.",
                path.display()
            ),
            Refusal::DirNotWritable { dir, detail } => write!(
                f,
                "the secrets directory {} cannot be written ({detail}). It has to live on \
                 storage that survives a restart; point {DIR_ENV} at one.",
                dir.display()
            ),
            Refusal::UnkeysData { name, path } => write!(
                f,
                "no {name} in the environment and no file at {}, but the database holds data. \
                 This is either a restore that did not bring the secrets back or a first boot \
                 on a database that already has users, and neither should be resolved by \
                 logging everybody out silently. Restore {} from backup if you have it. \
                 To accept new secrets and invalidate every existing session, set {REGENERATE_ENV}=1.",
                path.display(),
                path.display()
            ),
        }
    }
}

impl Refusal {
    /// A stable identifier for tests and for logs that get grepped.
    pub fn code(&self) -> &'static str {
        match self {
            Refusal::EnvTooShort { .. } => "env_too_short",
            Refusal::FileTooShort { .. } => "file_too_short",
            Refusal::FileUnreadable { .. } => "file_unreadable",
            Refusal::DirNotWritable { .. } => "dir_not_writable",
            Refusal::UnkeysData { .. } => "unkeys_data",
        }
    }
}

/// Resolves secrets for one boot. Construct it with [`Resolver::from_env`] in
/// production code and with [`Resolver::new`] in tests, so tests never touch
/// the process environment.
pub struct Resolver {
    dir: PathBuf,
    database_present: bool,
    regenerate: bool,
    ephemeral_fallback: bool,
}

impl Resolver {
    pub fn new(
        dir: impl Into<PathBuf>,
        database_present: bool,
        regenerate: bool,
        ephemeral_fallback: bool,
    ) -> Self {
        Self {
            dir: dir.into(),
            database_present,
            regenerate,
            ephemeral_fallback,
        }
    }

    /// `ephemeral_fallback` belongs to the caller because only it knows whether
    /// this is production: a developer whose data directory is not writable
    /// should get a working server and a warning, not a refusal.
    pub fn from_env(database_present: bool, ephemeral_fallback: bool) -> Self {
        let dir = std::env::var(DIR_ENV)
            .ok()
            .map(|value| value.trim().to_string())
            .filter(|value| !value.is_empty())
            .unwrap_or_else(|| DEFAULT_DIR.to_string());
        let regenerate = std::env::var(REGENERATE_ENV)
            .map(|value| {
                let value = value.trim().to_ascii_lowercase();
                value == "1" || value == "true" || value == "yes"
            })
            .unwrap_or(false);
        Self::new(dir, database_present, regenerate, ephemeral_fallback)
    }

    pub fn path_for(&self, name: &str) -> PathBuf {
        self.dir.join(format!("{name}.key"))
    }

    /// Environment, then file, then generation.
    pub fn resolve(&self, name: &str, minimums: Minimums) -> Result<Resolved, Refusal> {
        if let Ok(value) = std::env::var(name) {
            if !value.trim().is_empty() {
                if value.len() < minimums.env {
                    return Err(Refusal::EnvTooShort {
                        name: name.to_string(),
                        len: value.len(),
                        min_len: minimums.env,
                    });
                }
                return Ok(Resolved {
                    value,
                    source: Source::Environment,
                });
            }
        }

        let path = self.path_for(name);
        if path.exists() {
            let mut file = fs::File::open(&path).map_err(|error| Refusal::FileUnreadable {
                name: name.to_string(),
                path: path.clone(),
                detail: error.to_string(),
            })?;
            let mut raw = String::new();
            file.read_to_string(&mut raw)
                .map_err(|error| Refusal::FileUnreadable {
                    name: name.to_string(),
                    path: path.clone(),
                    detail: error.to_string(),
                })?;
            let value = raw.trim().to_string();
            if value.len() < minimums.stored {
                return Err(Refusal::FileTooShort {
                    name: name.to_string(),
                    path,
                    len: value.len(),
                    min_len: minimums.stored,
                });
            }
            return Ok(Resolved {
                value,
                source: Source::File,
            });
        }

        if self.database_present && !self.regenerate {
            return Err(Refusal::UnkeysData {
                name: name.to_string(),
                path,
            });
        }

        let generated = generate_value();
        match self.persist(name, &generated) {
            Ok(value) => Ok(Resolved {
                value,
                source: Source::Generated,
            }),
            Err(refusal) => {
                if self.ephemeral_fallback {
                    tracing::warn!(
                        secret = name,
                        reason = %refusal,
                        "could not persist the generated secret; using it for this process only, \
                         so every restart will log existing sessions out"
                    );
                    Ok(Resolved {
                        value: generated,
                        source: Source::Ephemeral,
                    })
                } else {
                    Err(refusal)
                }
            }
        }
    }

    /// One exclusive create, so a race ends with one file and two processes
    /// that agree. Losing the race is not an error: read the winner's value.
    fn persist(&self, name: &str, value: &str) -> Result<String, Refusal> {
        fs::create_dir_all(&self.dir).map_err(|error| Refusal::DirNotWritable {
            dir: self.dir.clone(),
            detail: error.to_string(),
        })?;
        let path = self.path_for(name);
        match OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(&path)
        {
            Ok(mut file) => {
                file.write_all(value.as_bytes())
                    .and_then(|_| file.write_all(b"\n"))
                    .and_then(|_| file.sync_all())
                    .map_err(|error| Refusal::DirNotWritable {
                        dir: self.dir.clone(),
                        detail: error.to_string(),
                    })?;
                Ok(value.to_string())
            }
            Err(error) if error.kind() == io::ErrorKind::AlreadyExists => {
                let mut raw = String::new();
                fs::File::open(&path)
                    .and_then(|mut file| file.read_to_string(&mut raw))
                    .map_err(|error| Refusal::FileUnreadable {
                        name: name.to_string(),
                        path: path.clone(),
                        detail: error.to_string(),
                    })?;
                Ok(raw.trim().to_string())
            }
            Err(error) => Err(Refusal::DirNotWritable {
                dir: self.dir.clone(),
                detail: error.to_string(),
            }),
        }
    }
}

/// Four v4 UUIDs, dashes removed: 128 hex characters from the operating
/// system's random source. `uuid` is already a dependency, so generating a
/// secret adds no crate to the lock file.
fn generate_value() -> String {
    let mut value = String::with_capacity(128);
    for _ in 0..4 {
        value.push_str(&uuid::Uuid::new_v4().simple().to_string());
    }
    value
}

/// Whether the database file exists and holds anything. A first boot creates
/// an empty file; a deployment with users has a file with content in it. Read
/// without opening a connection, because this runs before the pool is built.
pub fn database_present(database_url: &str) -> bool {
    let trimmed = database_url.trim_start_matches("sqlite://");
    let path = Path::new(trimmed);
    match fs::metadata(path) {
        Ok(meta) => meta.len() > 0,
        Err(_) => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicUsize, Ordering};

    static COUNTER: AtomicUsize = AtomicUsize::new(0);

    struct TempDir(PathBuf);

    impl TempDir {
        fn new() -> Self {
            let n = COUNTER.fetch_add(1, Ordering::SeqCst);
            let dir = std::env::temp_dir().join(format!(
                "vtb-secrets-test-{}-{}-{}",
                std::process::id(),
                n,
                uuid::Uuid::new_v4().simple()
            ));
            fs::create_dir_all(&dir).expect("temp dir");
            TempDir(dir)
        }
        fn path(&self) -> &Path {
            &self.0
        }
    }

    impl Drop for TempDir {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    fn long_value() -> String {
        "a".repeat(MIN_SECRET_LEN)
    }

    /// Both minimums at the same value, which is what SESSION_KEY uses.
    fn same_minimum() -> Minimums {
        Minimums {
            env: MIN_SECRET_LEN,
            stored: MIN_SECRET_LEN,
        }
    }

    /// Each test uses a variable name of its own, because the process
    /// environment is shared by every test thread in the binary.
    fn var(name: &str) -> String {
        format!("VTB_TEST_SECRET_{name}")
    }

    #[test]
    fn environment_wins_and_writes_nothing() {
        let dir = TempDir::new();
        let name = var("ENV_WINS");
        // SAFETY: the variable name is unique to this test.
        unsafe { std::env::set_var(&name, long_value()) };
        let resolver = Resolver::new(dir.path(), false, false, false);

        let resolved = resolver.resolve(&name, same_minimum()).expect("resolved");

        assert_eq!(resolved.source, Source::Environment);
        assert_eq!(resolved.value, long_value());
        assert!(!resolver.path_for(&name).exists());
        unsafe { std::env::remove_var(&name) };
    }

    #[test]
    fn an_environment_value_that_is_too_short_is_refused_not_regenerated() {
        let dir = TempDir::new();
        let name = var("ENV_SHORT");
        unsafe { std::env::set_var(&name, "too-short") };
        let resolver = Resolver::new(dir.path(), false, true, false);

        let refusal = resolver
            .resolve(&name, same_minimum())
            .expect_err("refused");

        assert_eq!(refusal.code(), "env_too_short");
        assert!(refusal.to_string().contains("Fix the value"));
        assert!(
            !resolver.path_for(&name).exists(),
            "a short environment value must never be replaced by a generated file"
        );
        unsafe { std::env::remove_var(&name) };
    }

    #[test]
    fn an_environment_value_below_the_stored_minimum_is_still_accepted_when_its_own_minimum_allows_it()
     {
        let dir = TempDir::new();
        let name = var("JWT_SPLIT");
        unsafe { std::env::set_var(&name, "short-but-set") };
        let resolver = Resolver::new(dir.path(), true, false, false);

        let resolved = resolver
            .resolve(&name, Minimums { env: 1, stored: 32 })
            .expect("accepted");

        assert_eq!(resolved.source, Source::Environment);
        assert_eq!(resolved.value, "short-but-set");
        unsafe { std::env::remove_var(&name) };
    }

    #[test]
    fn a_persisted_value_is_reused_and_identical_on_the_next_boot() {
        let dir = TempDir::new();
        let name = var("REUSE");
        let resolver = Resolver::new(dir.path(), false, false, false);

        let first = resolver.resolve(&name, same_minimum()).expect("generated");
        let second = resolver.resolve(&name, same_minimum()).expect("read back");

        assert_eq!(first.source, Source::Generated);
        assert_eq!(second.source, Source::File);
        assert_eq!(first.value, second.value);
        assert_eq!(first.value.len(), 128);
        assert!(dir.path().join(format!("{name}.key")).exists());
    }

    #[test]
    fn the_generated_file_is_private() {
        use std::os::unix::fs::PermissionsExt;
        let dir = TempDir::new();
        let name = var("MODE");
        let resolver = Resolver::new(dir.path(), false, false, false);

        resolver.resolve(&name, same_minimum()).expect("generated");

        let mode = fs::metadata(resolver.path_for(&name))
            .expect("metadata")
            .permissions()
            .mode()
            & 0o777;
        assert_eq!(mode, 0o600, "the secret file must not be world readable");
    }

    #[test]
    fn a_short_file_is_refused() {
        let dir = TempDir::new();
        let name = var("FILE_SHORT");
        let resolver = Resolver::new(dir.path(), false, true, false);
        fs::write(resolver.path_for(&name), "short").expect("write");

        let refusal = resolver
            .resolve(&name, same_minimum())
            .expect_err("refused");

        assert_eq!(refusal.code(), "file_too_short");
    }

    #[test]
    fn missing_secrets_next_to_a_populated_database_are_refused() {
        let dir = TempDir::new();
        let name = var("UNKEYS");
        let resolver = Resolver::new(dir.path(), true, false, false);

        let refusal = resolver
            .resolve(&name, same_minimum())
            .expect_err("refused");

        assert_eq!(refusal.code(), "unkeys_data");
        let message = refusal.to_string();
        assert!(
            message.contains("restore"),
            "message must name the restore: {message}"
        );
        assert!(message.contains("logging everybody out"), "{message}");
        assert!(
            message.contains(REGENERATE_ENV),
            "message must name the override: {message}"
        );
        assert!(!resolver.path_for(&name).exists());
    }

    #[test]
    fn the_override_generates_new_secrets_over_a_populated_database() {
        let dir = TempDir::new();
        let name = var("OVERRIDE");
        let resolver = Resolver::new(dir.path(), true, true, false);

        let resolved = resolver.resolve(&name, same_minimum()).expect("generated");

        assert_eq!(resolved.source, Source::Generated);
        assert!(resolver.path_for(&name).exists());
    }

    #[test]
    fn an_unwritable_directory_refuses_in_production() {
        let dir = TempDir::new();
        let blocker = dir.path().join("blocked");
        fs::write(&blocker, b"a file where a directory should be").expect("write");
        let name = var("BLOCKED");
        let resolver = Resolver::new(&blocker, false, false, false);

        let refusal = resolver
            .resolve(&name, same_minimum())
            .expect_err("refused");

        assert_eq!(refusal.code(), "dir_not_writable");
        assert!(refusal.to_string().contains(DIR_ENV));
    }

    #[test]
    fn an_unwritable_directory_falls_back_to_an_ephemeral_value_outside_production() {
        let dir = TempDir::new();
        let blocker = dir.path().join("blocked");
        fs::write(&blocker, b"a file where a directory should be").expect("write");
        let name = var("EPHEMERAL");
        let resolver = Resolver::new(&blocker, false, false, true);

        let resolved = resolver.resolve(&name, same_minimum()).expect("ephemeral");

        assert_eq!(resolved.source, Source::Ephemeral);
        assert_eq!(resolved.value.len(), 128);
    }

    #[test]
    fn a_second_writer_keeps_the_first_writers_value() {
        let dir = TempDir::new();
        let name = var("RACE");
        let resolver = Resolver::new(dir.path(), false, false, false);

        // Two resolves stand in for two processes: the first creates the file,
        // the second must read it rather than write its own.
        let first = resolver.resolve(&name, same_minimum()).expect("first");
        let second = resolver.resolve(&name, same_minimum()).expect("second");

        assert_eq!(first.value, second.value);
        let on_disk = fs::read_to_string(resolver.path_for(&name)).expect("read");
        assert_eq!(on_disk.trim(), first.value);
    }

    #[test]
    fn database_presence_reads_the_file_without_connecting() {
        let dir = TempDir::new();
        let empty = dir.path().join("empty.db");
        let populated = dir.path().join("populated.db");
        fs::write(&empty, b"").expect("empty");
        fs::write(&populated, b"SQLite format 3\0").expect("populated");

        assert!(!database_present(&format!("sqlite://{}", empty.display())));
        assert!(database_present(&format!(
            "sqlite://{}",
            populated.display()
        )));
        assert!(!database_present(&format!(
            "sqlite://{}",
            dir.path().join("absent.db").display()
        )));
    }
}
