use std::collections::HashSet;
use std::fs::{self, Metadata};
use std::path::Path;

/// Bytes used below `paths`. Links are not followed, other volumes are skipped, and a hard-linked
/// file is counted once.
pub fn disk_usage<P: AsRef<Path>>(paths: &[P]) -> u64 {
    let mut seen = HashSet::new();
    paths
        .iter()
        .map(|path| usage(path.as_ref(), &mut seen))
        .sum()
}

fn usage(root: &Path, seen: &mut HashSet<(u64, u64)>) -> u64 {
    let Ok(root_info) = fs::symlink_metadata(root) else {
        return 0;
    };
    let mut total = 0;
    let mut pending = vec![root.to_path_buf()];
    while let Some(folder) = pending.pop() {
        for entry in fs::read_dir(folder).into_iter().flatten().flatten() {
            let Ok(info) = entry.metadata() else { continue };
            if info.is_dir() {
                if same_volume(&root_info, &info) {
                    total += size(&info);
                    pending.push(entry.path());
                }
            } else if first_sight(&info, seen) {
                total += size(&info);
            }
        }
    }
    total
}

#[cfg(unix)]
fn size(info: &Metadata) -> u64 {
    std::os::unix::fs::MetadataExt::blocks(info) * 512
}

#[cfg(unix)]
fn first_sight(info: &Metadata, seen: &mut HashSet<(u64, u64)>) -> bool {
    use std::os::unix::fs::MetadataExt;
    info.nlink() < 2 || seen.insert((info.dev(), info.ino()))
}

#[cfg(unix)]
pub(crate) fn same_volume(a: &Metadata, b: &Metadata) -> bool {
    use std::os::unix::fs::MetadataExt;
    a.dev() == b.dev()
}

// Windows does not report allocated size or link identity with the directory listing, and asking
// for them file by file is slow. File length is close enough. Volumes mounted in a folder are
// junctions there, which are already treated as links.

#[cfg(windows)]
fn size(info: &Metadata) -> u64 {
    if info.is_dir() { 0 } else { info.len() }
}

#[cfg(windows)]
fn first_sight(_: &Metadata, _: &mut HashSet<(u64, u64)>) -> bool {
    true
}

#[cfg(windows)]
pub(crate) fn same_volume(_: &Metadata, _: &Metadata) -> bool {
    true
}
