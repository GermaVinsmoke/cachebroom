# Contributing

The most useful contribution is a cache CacheBroom does not know yet. That usually means editing
one file, `catalog.json`, which both apps read.

## Add a cache

```json
{
  "name": "pip downloads",
  "safety": "safe",
  "paths": {
    "macos": ["Library/Caches/pip"],
    "linux": [".cache/pip"],
    "windows": ["AppData/Local/pip/Cache"]
  }
}
```

- Paths are relative to the home folder. `*` matches within one folder name.
- **Point at the narrowest folder that is only cache.** Many tools keep other things beside it.
  `~/.cache/huggingface` holds your login token, so only `hub`, `datasets` and `xet` are listed.
- Use `"safe"` only if the tool rebuilds or downloads the contents again by itself. Otherwise use
  `"care"` and add a `"note"` saying what it costs to clear.
- If the folder sits next to something precious, add that to `"protected"`. Neither app will clear
  a protected folder or any parent of one.
- `"chromium"` lists data folders of Electron apps, which share the same cache folder names.
- Link to the tool's documentation for the location in your pull request.

The tests check that every entry can be found and is not protected.

## Layout

| Folder | What it is |
|---|---|
| `catalog.json` | Cache locations and protected folders, for all platforms |
| `macos/` | Mac app in Swift and SwiftUI |
| `desktop/core/` | Finds, measures and clears caches on Linux and Windows, in Rust |
| `desktop/app/`, `desktop/ui/` | Tray app and its window, with Tauri |

The scanning and deletion rules exist twice, in `macos/Sources/CacheCore` and `desktop/core`. A
change to one needs the same change in the other.

## Build and test

macOS, with Xcode or the Command Line Tools:

```bash
macos/scripts/test.sh
macos/scripts/build-app.sh
```

Linux and Windows, with [Rust](https://rustup.rs) and the
[Tauri prerequisites](https://tauri.app/start/prerequisites/):

```bash
cd desktop
cargo test
cargo run
```

Tests only delete inside temporary folders.

## Screenshots

Use the demo home folder, so screenshots show nobody's real files:

```bash
python3 scripts/demo_home.py /tmp/demo linux
cd desktop && HOME=/tmp/demo CACHEBROOM_DEMO_SIZES=/tmp/demo/sizes.json cargo run
```

On macOS, make it with `macos` instead of `linux`, then run
`CACHEBROOM_DEMO_SIZES=/tmp/demo/sizes.json macos/.build/debug/CacheBroom --snapshot <folder>`.

## Release

1. Set the version in `desktop/Cargo.toml` and run `cargo check` there to update `Cargo.lock`.
2. Commit, then tag it: `git tag v1.2.3 && git push --tags`.
3. GitHub builds the installers into a draft release. Try them, then publish the draft.
