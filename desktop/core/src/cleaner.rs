use crate::file::{CatalogFile, Platform};
use crate::usage::same_volume;
use serde::Serialize;
use std::fs::{self, Metadata};
use std::io::{self, ErrorKind};
use std::path::{Component, Path, PathBuf};

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct Failure {
    pub path: PathBuf,
    pub reason: String,
}

/// Permanently deletes the contents of cache folders. The folders themselves stay in place.
#[derive(Debug, Clone)]
pub struct Cleaner {
    home: PathBuf,
    platform: Platform,
}

impl Cleaner {
    pub fn new(home: impl Into<PathBuf>) -> Self {
        Self::for_platform(home, Platform::CURRENT)
    }

    pub fn for_platform(home: impl Into<PathBuf>, platform: Platform) -> Self {
        Self {
            home: home.into(),
            platform,
        }
    }

    /// Why `path` must not be cleared, or `None` when it may be.
    pub fn refusal(&self, path: &Path) -> Option<&'static str> {
        let outside = Some("Outside your home folder");
        let Ok(relative) = path.strip_prefix(&self.home) else {
            return outside;
        };
        let mut parts = Vec::new();
        for component in relative.components() {
            match component {
                Component::Normal(part) => parts.push(part.to_string_lossy().to_lowercase()),
                _ => return outside,
            }
        }
        if parts.is_empty() {
            return outside;
        }

        // Compared in lower case because Windows and macOS file systems ignore case.
        let candidate = parts.join("/");
        let protected = &CatalogFile::shared().protected;
        for item in protected
            .all
            .iter()
            .chain(protected.platform.on(self.platform))
        {
            let item = item.to_lowercase();
            if item == candidate || item.starts_with(&format!("{candidate}/")) {
                return Some("Protected folder");
            }
        }

        let (Ok(real_home), Ok(real)) = (self.home.canonicalize(), path.canonicalize()) else {
            return Some("Not found");
        };
        let expected = real_home.join(relative);
        if real.to_string_lossy().to_lowercase() != expected.to_string_lossy().to_lowercase() {
            return Some("Reached through a link");
        }
        None
    }

    /// Deletes everything inside each folder, carrying on past files that cannot be removed.
    pub fn clear(&self, paths: &[PathBuf]) -> Vec<Failure> {
        let mut failures = Vec::new();
        for path in paths {
            match self.refusal(path) {
                None => {
                    if let Ok(info) = fs::symlink_metadata(path) {
                        remove_contents(path, &info, &info, &mut failures);
                    }
                }
                // Already gone is the outcome that was asked for.
                Some("Not found") => {}
                Some(reason) => failures.push(Failure {
                    path: path.clone(),
                    reason: reason.into(),
                }),
            }
        }
        failures
    }
}

/// Empties `folder`. Returns whether nothing is left in it.
fn remove_contents(
    folder: &Path,
    info: &Metadata,
    root: &Metadata,
    failures: &mut Vec<Failure>,
) -> bool {
    make_writable(folder, info);
    let entries = match fs::read_dir(folder) {
        Ok(entries) => entries,
        Err(error) => return note(folder, Err(error), failures),
    };
    let mut emptied = true;
    for entry in entries.flatten() {
        let path = entry.path();
        // Does not follow links: a link to a folder is deleted as a link.
        let info = match entry.metadata() {
            Ok(info) => info,
            Err(error) => {
                emptied &= note(&path, Err(error), failures);
                continue;
            }
        };
        emptied &= if !info.is_dir() {
            note(&path, remove_file_or_link(&path, &info), failures)
        } else if !same_volume(root, &info) {
            failures.push(Failure {
                path,
                reason: "On another volume".into(),
            });
            false
        } else {
            // A folder that still holds an undeletable file was already reported through it.
            remove_contents(&path, &info, root, failures)
                && note(&path, fs::remove_dir(&path), failures)
        };
    }
    emptied
}

/// Records a failure, treating "already gone" as success.
fn note(path: &Path, result: io::Result<()>, failures: &mut Vec<Failure>) -> bool {
    match result {
        Ok(()) => true,
        Err(error) if error.kind() == ErrorKind::NotFound => true,
        Err(error) => {
            failures.push(Failure {
                path: path.to_path_buf(),
                reason: error.to_string(),
            });
            false
        }
    }
}

/// Go's module cache is read-only, so its folders need write access before they can be emptied.
#[cfg(unix)]
fn make_writable(folder: &Path, info: &Metadata) {
    use std::os::unix::fs::PermissionsExt;
    let mode = info.permissions().mode();
    if mode & 0o700 != 0o700 {
        // If this fails, deleting the contents fails too and is reported there.
        let _ = fs::set_permissions(folder, fs::Permissions::from_mode(mode | 0o700));
    }
}

/// Windows refuses to delete anything marked read-only, files and folders alike.
#[cfg(windows)]
fn make_writable(path: &Path, info: &Metadata) {
    let mut permissions = info.permissions();
    if permissions.readonly() {
        #[allow(clippy::permissions_set_readonly_false)]
        permissions.set_readonly(false);
        // If this fails, deleting fails too and is reported there.
        let _ = fs::set_permissions(path, permissions);
    }
}

#[cfg(unix)]
fn remove_file_or_link(path: &Path, _: &Metadata) -> io::Result<()> {
    fs::remove_file(path)
}

#[cfg(windows)]
fn remove_file_or_link(path: &Path, info: &Metadata) -> io::Result<()> {
    use std::os::windows::fs::FileTypeExt;
    if info.file_type().is_symlink_dir() {
        return fs::remove_dir(path);
    }
    // Changing a link's permissions would change those of its target.
    if !info.file_type().is_symlink() {
        make_writable(path, info);
    }
    fs::remove_file(path)
}
