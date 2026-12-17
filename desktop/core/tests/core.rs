//! Every test works in a throwaway home folder.

use cachebroom_core::{Catalog, Cleaner, Platform, Safety, disk_usage};
use std::fs;
use std::path::{Path, PathBuf};
use tempfile::TempDir;

struct Home {
    _folder: TempDir,
    path: PathBuf,
}

impl Home {
    fn new() -> Self {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().to_path_buf();
        Self {
            _folder: folder,
            path,
        }
    }

    fn file(&self, relative: &str) -> PathBuf {
        self.file_of(relative, 10_000)
    }

    fn file_of(&self, relative: &str, bytes: usize) -> PathBuf {
        let path = self.at(relative);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(&path, vec![1; bytes]).unwrap();
        path
    }

    fn at(&self, relative: &str) -> PathBuf {
        relative
            .split('/')
            .fold(self.path.clone(), |path, part| path.join(part))
    }

    fn found(&self, platform: Platform) -> Vec<PathBuf> {
        let groups = Catalog::for_platform(&self.path, platform).discover();
        groups
            .into_iter()
            .flat_map(|g| g.items)
            .flat_map(|i| i.paths)
            .collect()
    }
}

#[cfg(unix)]
fn link_folder(target: &Path, link: &Path) {
    std::os::unix::fs::symlink(target, link).unwrap();
}

/// A junction, because creating symbolic links on Windows needs special rights.
#[cfg(windows)]
fn link_folder(target: &Path, link: &Path) {
    let status = std::process::Command::new("cmd")
        .args(["/C", "mklink", "/J"])
        .args([link, target])
        .status()
        .unwrap();
    assert!(status.success());
}

#[test]
fn groups_known_tools_on_each_platform() {
    let home = Home::new();
    home.file(".cache/pip/x");
    home.file("AppData/Local/pip/Cache/x");
    home.file("AppData/Local/npm-cache/_cacache/x");

    let names = |platform| -> Vec<String> {
        Catalog::for_platform(&home.path, platform)
            .discover()
            .into_iter()
            .map(|g| g.name)
            .collect()
    };
    assert_eq!(names(Platform::Linux), ["Python"]);
    assert_eq!(names(Platform::Windows), ["npm", "Python", "Other caches"]);
}

#[test]
fn leaves_out_data_stored_next_to_caches() {
    let home = Home::new();
    home.file(".cache/huggingface/token");
    home.file(".cache/huggingface/hub/model");
    home.file(".cache/pypoetry/virtualenvs/app/bin/python");
    home.file(".claude/projects/chat.jsonl");
    home.file(".cache/JetBrains/IdeaIC2025.2/LocalHistory/changes");
    assert_eq!(
        home.found(Platform::Linux),
        [home.at(".cache/huggingface/hub")]
    );
}

#[test]
fn windows_browser_caches_exclude_the_profile() {
    let home = Home::new();
    let profile = "AppData/Local/Google/Chrome/User Data/Default";
    home.file(&format!("{profile}/Cache/x"));
    home.file(&format!("{profile}/Login Data"));
    home.file("AppData/Local/JetBrains/Toolbox/apps/x");
    assert_eq!(
        home.found(Platform::Windows),
        [home.at(&format!("{profile}/Cache"))]
    );
}

#[test]
fn unknown_caches_need_care() {
    let home = Home::new();
    home.file(".cache/some-tool/x");
    home.file(".cache/dconf/user");
    let groups = Catalog::for_platform(&home.path, Platform::Linux).discover();
    assert_eq!(groups.len(), 1);
    assert_eq!(groups[0].items.len(), 1);
    assert_eq!(groups[0].items[0].name, "some-tool");
    assert_eq!(groups[0].items[0].safety, Safety::Care);
}

#[test]
fn finds_electron_apps_without_touching_their_data() {
    let home = Home::new();
    home.file(".config/notes/Code Cache/x");
    home.file(".config/notes/Local Storage/important");
    home.file(".config/other/Cache/not-chromium");
    assert_eq!(
        home.found(Platform::Linux),
        [home.at(".config/notes/Code Cache")]
    );
}

/// Guards future catalog entries: everything listed has to be something the cleaner accepts.
#[test]
fn every_catalog_entry_is_clearable() {
    let file: serde_json::Value =
        serde_json::from_str(include_str!("../../../catalog.json")).unwrap();
    for (key, platform) in [("linux", Platform::Linux), ("windows", Platform::Windows)] {
        let home = Home::new();
        let mut expected = 0;
        for item in file["groups"]
            .as_array()
            .unwrap()
            .iter()
            .flat_map(|g| g["items"].as_array().unwrap())
        {
            for pattern in item["paths"][key].as_array().into_iter().flatten() {
                home.file_of(
                    &format!("{}/x", pattern.as_str().unwrap().replace('*', "a20")),
                    1,
                );
                expected += 1;
            }
        }
        let found = home.found(platform);
        assert!(
            expected > 60 && found.len() >= expected,
            "{key}: {} of {expected}",
            found.len()
        );
        let cleaner = Cleaner::for_platform(&home.path, platform);
        for path in found {
            assert_eq!(cleaner.refusal(&path), None, "{}", path.display());
        }
    }
}

#[test]
fn empties_a_folder_and_keeps_its_neighbours() {
    let home = Home::new();
    home.file(".npm/_cacache/a/b/c");
    home.file(".npm/_cacache/.hidden");
    home.file(".npm/keep");
    let target = home.at(".npm/_cacache");
    assert!(disk_usage(&[&target]) >= 20_000);
    assert_eq!(
        Cleaner::new(&home.path).clear(std::slice::from_ref(&target)),
        []
    );
    assert_eq!(fs::read_dir(&target).unwrap().count(), 0);
    assert!(home.at(".npm/keep").exists());
}

#[test]
fn removes_read_only_files_and_folders_like_go_modules() {
    let home = Home::new();
    let file = home.file("go/pkg/mod/example/main.go");
    for path in [file.as_path(), file.parent().unwrap()] {
        let mut permissions = fs::metadata(path).unwrap().permissions();
        permissions.set_readonly(true);
        fs::set_permissions(path, permissions).unwrap();
    }
    assert_eq!(Cleaner::new(&home.path).clear(&[home.at("go/pkg/mod")]), []);
    assert!(!home.at("go/pkg/mod/example").exists());
}

#[test]
fn deletes_links_but_not_what_they_point_at() {
    let home = Home::new();
    home.file("Documents/thesis");
    home.file(".cache/uv/x");
    link_folder(&home.at("Documents"), &home.at(".cache/uv/link"));
    assert_eq!(Cleaner::new(&home.path).clear(&[home.at(".cache/uv")]), []);
    assert!(fs::symlink_metadata(home.at(".cache/uv/link")).is_err());
    assert!(home.at("Documents/thesis").exists());
}

#[test]
fn refuses_unsafe_paths() {
    let home = Home::new();
    let outside = Home::new();
    outside.file("data/keep");
    let kept = [
        "Documents",
        ".ssh",
        ".claude/projects",
        ".cache/huggingface",
    ]
    .map(|folder| home.file(&format!("{folder}/keep")));
    home.file(".npm/_cacache/x");
    link_folder(&outside.path, &home.at(".bun"));

    let unsafe_paths = [
        home.path.clone(),
        home.at("Documents"),
        home.at("DOCUMENTS"),
        home.at(".cache"),
        home.at(".cache/huggingface"),
        home.at(".claude"),
        home.at(".claude/projects"),
        home.at(".ssh"),
        home.at(".npm/../Documents"),
        home.at(".bun/data"),
        outside.at("data"),
    ];
    let failures = Cleaner::new(&home.path).clear(&unsafe_paths);
    assert_eq!(failures.len(), unsafe_paths.len(), "{failures:?}");
    assert!(kept.iter().all(|path| path.exists()) && outside.at("data/keep").exists());
}

#[test]
fn a_missing_folder_is_not_a_failure() {
    let home = Home::new();
    assert_eq!(
        Cleaner::new(&home.path).clear(&[home.at(".npm/_cacache")]),
        []
    );
}

#[cfg(unix)]
#[test]
fn counts_hard_links_once_and_ignores_link_targets() {
    let home = Home::new();
    home.file_of("outside/big", 5_000_000);
    let original = home.file_of("cache/a", 1_000_000);
    fs::hard_link(original, home.at("cache/b")).unwrap();
    link_folder(&home.at("outside"), &home.at("cache/c"));
    let size = disk_usage(&[home.at("cache")]);
    assert!((1_000_000..1_200_000).contains(&size), "{size}");
}

/// A file held open without sharing cannot be deleted on Windows. The rest still has to go.
#[cfg(windows)]
#[test]
fn reports_files_in_use_and_clears_the_rest() {
    use std::os::windows::fs::OpenOptionsExt;
    let home = Home::new();
    let locked = home.file("AppData/Local/uv/cache/locked/file");
    home.file("AppData/Local/uv/cache/other");
    let _open = fs::OpenOptions::new()
        .read(true)
        .share_mode(0)
        .open(&locked)
        .unwrap();
    let failures = Cleaner::new(&home.path).clear(&[home.at("AppData/Local/uv/cache")]);
    assert_eq!(
        failures.iter().map(|f| f.path.clone()).collect::<Vec<_>>(),
        [locked]
    );
    assert!(!home.at("AppData/Local/uv/cache/other").exists());
}
