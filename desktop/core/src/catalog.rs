use crate::file::{CatalogFile, Platform, Safety, matches};
use serde::Serialize;
use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};

/// One clearable entry, e.g. "npx packages". It may cover several folders.
#[derive(Debug, Clone, Serialize)]
pub struct Item {
    pub id: String,
    pub name: String,
    pub paths: Vec<PathBuf>,
    pub safety: Safety,
    pub note: Option<String>,
}

/// A tool or app that owns caches, e.g. "npm".
#[derive(Debug, Clone, Serialize)]
pub struct Group {
    pub id: String,
    pub name: String,
    /// Icon name from catalog.json. Each app draws its own version.
    pub icon: String,
    /// Process names that should be quit before clearing.
    pub apps: Vec<String>,
    pub items: Vec<Item>,
}

/// Finds the caches that exist, using the shared catalog.json.
#[derive(Debug, Clone)]
pub struct Catalog {
    home: PathBuf,
    platform: Platform,
}

impl Catalog {
    pub fn new(home: impl Into<PathBuf>) -> Self {
        Self::for_platform(home, Platform::CURRENT)
    }

    pub fn for_platform(home: impl Into<PathBuf>, platform: Platform) -> Self {
        Self {
            home: home.into(),
            platform,
        }
    }

    /// Groups whose folders exist right now.
    pub fn discover(&self) -> Vec<Group> {
        let file = CatalogFile::shared();
        let mut groups = Vec::new();
        for spec in &file.groups {
            let items: Vec<Item> = spec
                .items
                .iter()
                .filter_map(|item| {
                    let patterns = file.patterns(item, self.platform);
                    let paths: Vec<_> = patterns.iter().flat_map(|p| self.expand(p)).collect();
                    (!paths.is_empty()).then(|| Item {
                        id: format!("{}/{}", spec.name, item.name),
                        name: item.name.clone(),
                        paths,
                        safety: item.safety,
                        note: item.note.clone(),
                    })
                })
                .collect();
            if !items.is_empty() {
                groups.push(Group {
                    id: spec.name.clone(),
                    name: spec.name.clone(),
                    icon: spec.icon.clone(),
                    apps: spec.apps.on(self.platform).to_vec(),
                    items,
                });
            }
        }
        groups.extend(self.discover_chromium_apps());
        groups.extend(self.discover_others());
        groups
    }

    /// Electron apps that are not in the catalog, recognised by their "Code Cache" folder.
    fn discover_chromium_apps(&self) -> Vec<Group> {
        let file = CatalogFile::shared();
        let root = file.chromium.roots.on(self.platform);
        let claimed = self.claimed_names(root);
        self.children(root)
            .into_iter()
            .filter(|name| !claimed.contains(&name.to_lowercase()))
            .filter(|name| is_real_dir(&self.home.join(root).join(name).join("Code Cache")))
            .map(|name| {
                let patterns = file.chromium_patterns(&name, self.platform);
                Group {
                    id: format!("app:{name}"),
                    name: capitalised(&name),
                    icon: "app".into(),
                    apps: match self.platform {
                        Platform::Windows => vec![format!("{name}.exe")],
                        _ => vec![name.clone()],
                    },
                    items: vec![Item {
                        id: format!("app:{name}/cache"),
                        name: "App cache".into(),
                        paths: patterns.iter().flat_map(|p| self.expand(p)).collect(),
                        safety: Safety::Safe,
                        note: None,
                    }],
                }
            })
            .collect()
    }

    /// Everything else in the conventional cache folders, minus what the system manages itself.
    fn discover_others(&self) -> Option<Group> {
        let discovery = &CatalogFile::shared().discovery;
        let ignored = discovery.ignore.on(self.platform);
        let mut items = Vec::new();
        for root in discovery.roots.on(self.platform) {
            let claimed = self.claimed_names(root);
            for name in self.children(root) {
                let path = self.home.join(root).join(&name);
                if name.starts_with('.')
                    || claimed.contains(&name.to_lowercase())
                    || ignored.iter().any(|pattern| matches(pattern, &name))
                    || !is_real_dir(&path)
                {
                    continue;
                }
                items.push(Item {
                    id: format!("other:{root}/{name}"),
                    name,
                    paths: vec![path],
                    safety: Safety::Care,
                    note: Some("Not a tool CacheBroom recognises. Check it first.".into()),
                });
            }
        }
        (!items.is_empty()).then(|| Group {
            id: "other".into(),
            name: "Other caches".into(),
            icon: "unknown".into(),
            apps: Vec::new(),
            items,
        })
    }

    /// First path component below `root` of every catalogued pattern. The whole folder is kept out
    /// of automatic discovery, so the parts the catalog leaves out on purpose stay hidden.
    fn claimed_names(&self, root: &str) -> HashSet<String> {
        let file = CatalogFile::shared();
        let prefix = format!("{root}/");
        file.groups
            .iter()
            .flat_map(|group| &group.items)
            .flat_map(|item| file.patterns(item, self.platform))
            .filter_map(|pattern| {
                let rest = pattern.strip_prefix(&prefix)?;
                Some(rest.split('/').next().unwrap_or_default().to_lowercase())
            })
            .collect()
    }

    /// Resolves `*` components and drops anything missing or reached through a link.
    fn expand(&self, pattern: &str) -> Vec<PathBuf> {
        let mut found = vec![String::new()];
        for component in pattern.split('/') {
            found = found
                .iter()
                .flat_map(|base| {
                    let names = if component.contains('*') {
                        let mut names = self.children(base);
                        names.retain(|name| !name.starts_with('.') && matches(component, name));
                        names
                    } else {
                        vec![component.to_string()]
                    };
                    names.into_iter().map(move |name| {
                        if base.is_empty() {
                            name
                        } else {
                            format!("{base}/{name}")
                        }
                    })
                })
                .filter(|relative| is_real_dir(&join(&self.home, relative)))
                .collect();
        }
        found
            .iter()
            .map(|relative| join(&self.home, relative))
            .collect()
    }

    fn children(&self, relative: &str) -> Vec<String> {
        let mut names: Vec<String> = fs::read_dir(join(&self.home, relative))
            .into_iter()
            .flatten()
            .flatten()
            .filter_map(|entry| entry.file_name().into_string().ok())
            .collect();
        names.sort();
        names
    }
}

/// Joins component by component, so Windows paths do not end up with mixed separators.
pub(crate) fn join(home: &Path, relative: &str) -> PathBuf {
    let mut path = home.to_path_buf();
    path.extend(relative.split('/').filter(|part| !part.is_empty()));
    path
}

/// A folder that is not a symbolic link or Windows junction.
fn is_real_dir(path: &Path) -> bool {
    fs::symlink_metadata(path).is_ok_and(|info| info.is_dir())
}

fn capitalised(name: &str) -> String {
    let mut characters = name.chars();
    characters
        .next()
        .map(|first| first.to_uppercase().chain(characters).collect())
        .unwrap_or_default()
}
