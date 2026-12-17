use cachebroom_core::{Catalog, Cleaner, Failure, Group, Item, disk_usage};
use serde::Serialize;
use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Mutex, MutexGuard};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

/// Scans and clears. The window only ever names items by id, so it cannot ask for a folder that
/// was not found by a scan.
pub struct Engine {
    home: PathBuf,
    /// Pretend sizes by item id, for screenshots.
    demo_sizes: Option<HashMap<String, u64>>,
    state: Mutex<State>,
}

#[derive(Default)]
struct State {
    groups: Vec<Group>,
    sizes: HashMap<String, u64>,
    scanning: bool,
    clearing: bool,
    last_scan: Option<SystemTime>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct View {
    groups: Vec<GroupView>,
    total: u64,
    scanning: bool,
    /// Milliseconds since 1970.
    last_scan: Option<u64>,
}

/// A group with at least one non-empty item. Largest first, like its items.
#[derive(Serialize)]
struct GroupView {
    id: String,
    name: String,
    icon: String,
    size: u64,
    items: Vec<ItemView>,
}

#[derive(Serialize)]
struct ItemView {
    #[serde(flatten)]
    item: Item,
    size: u64,
}

#[derive(Debug, Serialize)]
pub struct Outcome {
    pub freed: u64,
    pub failures: Vec<Failure>,
}

impl Engine {
    pub fn new(home: PathBuf, demo_sizes: Option<HashMap<String, u64>>) -> Self {
        Self {
            home,
            demo_sizes,
            state: Mutex::default(),
        }
    }

    fn state(&self) -> MutexGuard<'_, State> {
        // The state is plain data that stays usable even if a scan thread panicked.
        self.state
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    pub fn total(&self) -> u64 {
        self.state().sizes.values().sum()
    }

    pub fn view(&self) -> View {
        let state = self.state();
        let mut groups: Vec<GroupView> = state
            .groups
            .iter()
            .filter_map(|group| {
                let mut items: Vec<ItemView> = group
                    .items
                    .iter()
                    .map(|item| ItemView {
                        size: state.sizes.get(&item.id).copied().unwrap_or(0),
                        item: item.clone(),
                    })
                    .filter(|item| item.size > 0)
                    .collect();
                items.sort_by_key(|item| std::cmp::Reverse(item.size));
                (!items.is_empty()).then(|| GroupView {
                    id: group.id.clone(),
                    name: group.name.clone(),
                    icon: group.icon.clone(),
                    size: items.iter().map(|item| item.size).sum(),
                    items,
                })
            })
            .collect();
        groups.sort_by(|a, b| b.size.cmp(&a.size).then_with(|| a.name.cmp(&b.name)));
        View {
            total: groups.iter().map(|group| group.size).sum(),
            groups,
            scanning: state.scanning,
            last_scan: state
                .last_scan
                .and_then(|time| time.duration_since(UNIX_EPOCH).ok())
                .map(|age| age.as_millis() as u64),
        }
    }

    /// Finds and measures everything, calling `changed` as results arrive. Does nothing when a
    /// scan or a clear is already running.
    pub fn scan(&self, changed: impl Fn() + Sync) {
        {
            let mut state = self.state();
            if state.scanning || state.clearing {
                return;
            }
            state.scanning = true;
        }
        changed();

        let groups = Catalog::new(&self.home).discover();
        let items: Vec<Item> = groups
            .iter()
            .flat_map(|group| group.items.clone())
            .collect();
        {
            let mut state = self.state();
            let ids: HashSet<&String> = items.iter().map(|item| &item.id).collect();
            state.sizes.retain(|id, _| ids.contains(id));
            state.groups = groups;
        }

        // A few at a time, so a scan does not saturate the disk.
        let next = AtomicUsize::new(0);
        thread::scope(|scope| {
            for _ in 0..4 {
                scope.spawn(|| {
                    while let Some(item) = items.get(next.fetch_add(1, Ordering::Relaxed)) {
                        let size = self.measure(item);
                        self.state().sizes.insert(item.id.clone(), size);
                        changed();
                    }
                });
            }
        });

        let mut state = self.state();
        state.scanning = false;
        state.last_scan = Some(SystemTime::now());
        drop(state);
        changed();
    }

    pub fn is_stale(&self, after: Duration) -> bool {
        self.state()
            .last_scan
            .is_none_or(|time| time.elapsed().is_ok_and(|elapsed| elapsed > after))
    }

    /// Clears the named items. Waits for a running scan first, so the scan cannot put back sizes
    /// it measured before the files were deleted.
    pub fn clear(&self, ids: &[String], changed: impl Fn()) -> Outcome {
        loop {
            let mut state = self.state();
            if !state.scanning && !state.clearing {
                state.clearing = true;
                break;
            }
            drop(state);
            thread::sleep(Duration::from_millis(100));
        }

        let mut outcome = Outcome {
            freed: 0,
            failures: Vec::new(),
        };
        for item in self.items(ids) {
            let before = self.measure(&item);
            outcome
                .failures
                .extend(Cleaner::new(&self.home).clear(&item.paths));
            let after = disk_usage(&item.paths);
            outcome.freed += before.saturating_sub(after);
            self.state().sizes.insert(item.id, after);
            changed();
        }
        self.state().clearing = false;
        outcome
    }

    pub fn items(&self, ids: &[String]) -> Vec<Item> {
        let state = self.state();
        let items = state.groups.iter().flat_map(|group| &group.items);
        items
            .filter(|item| ids.contains(&item.id))
            .cloned()
            .collect()
    }

    /// Process names to look for, with the group they belong to, for the named items.
    pub fn apps(&self, ids: &[String]) -> Vec<(String, Vec<String>)> {
        let state = self.state();
        let groups = state.groups.iter();
        groups
            .filter(|group| group.items.iter().any(|item| ids.contains(&item.id)))
            .map(|group| (group.name.clone(), group.apps.clone()))
            .collect()
    }

    fn measure(&self, item: &Item) -> u64 {
        match &self.demo_sizes {
            Some(sizes) => sizes.get(&item.id).copied().unwrap_or(0),
            None => disk_usage(&item.paths),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::path::Path;

    fn file(home: &Path, relative: &str, bytes: usize) -> PathBuf {
        let path = home.join(relative);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(&path, vec![1; bytes]).unwrap();
        path
    }

    #[test]
    fn scans_and_clears_only_what_was_asked_for() {
        let home = tempfile::tempdir().unwrap();
        let hooks = file(home.path(), ".cache/pre-commit/a", 2_000_000);
        let model = file(home.path(), ".cache/huggingface/hub/model", 1_000_000);
        let engine = Engine::new(home.path().to_path_buf(), None);

        // Nothing can be cleared before a scan has found it.
        assert_eq!(
            engine
                .clear(&["Python/pre-commit hooks".into()], || ())
                .freed,
            0
        );
        assert!(hooks.exists());

        engine.scan(|| ());
        let view = engine.view();
        let names: Vec<_> = view
            .groups
            .iter()
            .map(|group| group.name.as_str())
            .collect();
        assert_eq!(names, ["Python", "Hugging Face"]);
        assert!(!view.scanning && view.last_scan.is_some());

        let outcome = engine.clear(&["Python/pre-commit hooks".into(), "made/up".into()], || ());
        assert!(outcome.freed >= 2_000_000 && outcome.failures.is_empty());
        assert!(!hooks.exists() && model.exists());
        assert_eq!(engine.view().groups.len(), 1);
    }

    #[test]
    fn clearing_during_a_scan_ends_with_fresh_sizes() {
        let home = tempfile::tempdir().unwrap();
        file(home.path(), ".cache/pre-commit/a", 1_000_000);
        let engine = Engine::new(home.path().to_path_buf(), None);
        engine.scan(|| ());
        thread::scope(|scope| {
            scope.spawn(|| engine.scan(|| ()));
            scope.spawn(|| engine.clear(&["Python/pre-commit hooks".into()], || ()));
        });
        assert_eq!(engine.total(), 0);
    }
}
