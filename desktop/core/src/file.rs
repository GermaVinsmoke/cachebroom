use serde::{Deserialize, Serialize};
use std::sync::LazyLock;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Platform {
    MacOs,
    Linux,
    Windows,
}

impl Platform {
    pub const CURRENT: Platform = if cfg!(windows) {
        Platform::Windows
    } else if cfg!(target_os = "macos") {
        Platform::MacOs
    } else {
        Platform::Linux
    };
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Safety {
    /// Rebuilt or re-downloaded automatically by the tool that owns it.
    Safe,
    /// Can be cleared, but there is a cost worth reading about first (see the item's note).
    Care,
}

/// The shared catalog.json.
#[derive(Deserialize)]
pub(crate) struct CatalogFile {
    pub groups: Vec<GroupSpec>,
    pub chromium: Chromium,
    pub discovery: Discovery,
    pub protected: Protected,
}

#[derive(Deserialize)]
pub(crate) struct GroupSpec {
    pub name: String,
    pub icon: String,
    #[serde(default)]
    pub apps: PerPlatform,
    pub items: Vec<ItemSpec>,
}

#[derive(Deserialize)]
pub(crate) struct ItemSpec {
    pub name: String,
    pub safety: Safety,
    pub note: Option<String>,
    #[serde(default)]
    pub paths: PerPlatform,
    /// Data folders of Chromium-based apps, which all use the same cache folder names.
    #[serde(default)]
    pub chromium: PerPlatform,
}

#[derive(Deserialize)]
pub(crate) struct Chromium {
    pub roots: Roots,
    pub folders: Vec<String>,
}

#[derive(Deserialize)]
pub(crate) struct Roots {
    macos: String,
    linux: String,
    windows: String,
}

impl Roots {
    pub fn on(&self, platform: Platform) -> &str {
        match platform {
            Platform::MacOs => &self.macos,
            Platform::Linux => &self.linux,
            Platform::Windows => &self.windows,
        }
    }
}

#[derive(Deserialize)]
pub(crate) struct Discovery {
    pub roots: PerPlatform,
    pub ignore: PerPlatform,
}

#[derive(Deserialize)]
pub(crate) struct Protected {
    pub all: Vec<String>,
    #[serde(flatten)]
    pub platform: PerPlatform,
}

#[derive(Deserialize, Default)]
#[serde(default)]
pub(crate) struct PerPlatform {
    macos: Vec<String>,
    linux: Vec<String>,
    windows: Vec<String>,
}

impl PerPlatform {
    pub fn on(&self, platform: Platform) -> &[String] {
        match platform {
            Platform::MacOs => &self.macos,
            Platform::Linux => &self.linux,
            Platform::Windows => &self.windows,
        }
    }
}

impl CatalogFile {
    pub fn shared() -> &'static CatalogFile {
        static FILE: LazyLock<CatalogFile> = LazyLock::new(|| {
            serde_json::from_str(include_str!("../../../catalog.json"))
                .expect("catalog.json is built in and checked by the tests")
        });
        &FILE
    }

    /// Home-relative patterns of an item.
    pub fn patterns(&self, item: &ItemSpec, platform: Platform) -> Vec<String> {
        let chromium = item.chromium.on(platform).iter();
        item.paths
            .on(platform)
            .iter()
            .cloned()
            .chain(chromium.flat_map(|folder| self.chromium_patterns(folder, platform)))
            .collect()
    }

    pub fn chromium_patterns(&self, folder: &str, platform: Platform) -> Vec<String> {
        let root = self.chromium.roots.on(platform);
        self.chromium
            .folders
            .iter()
            .map(|cache| format!("{root}/{folder}/{cache}"))
            .collect()
    }
}

/// Whether `name` matches `pattern`, where `*` stands for any run of characters.
pub(crate) fn matches(pattern: &str, name: &str) -> bool {
    let mut parts = pattern.split('*');
    let first = parts.next().unwrap_or_default();
    let Some(mut rest) = name.strip_prefix(first) else {
        return false;
    };
    let mut parts = parts.peekable();
    if parts.peek().is_none() {
        return rest.is_empty();
    }
    while let Some(part) = parts.next() {
        if parts.peek().is_none() {
            return rest.ends_with(part);
        }
        match rest.find(part) {
            Some(at) => rest = &rest[at + part.len()..],
            None => return false,
        }
    }
    true
}

#[cfg(test)]
mod tests {
    use super::matches;

    #[test]
    fn wildcards() {
        assert!(matches("Cache", "Cache"));
        assert!(!matches("Cache", "Cache2"));
        assert!(matches("*", "anything"));
        assert!(matches("*20*", "IdeaIC2025.2"));
        assert!(!matches("*20*", "Toolbox"));
        assert!(matches("* DeviceSupport", "iOS DeviceSupport"));
        assert!(matches("com.apple.*", "com.apple.Safari"));
        assert!(!matches("com.apple.*", "org.apple.x"));
        assert!(!matches("ab*ba", "aba"));
    }
}
