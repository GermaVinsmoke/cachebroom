<p align="center"><img src="docs/icon.png" width="96" alt=""></p>
<h1 align="center">CacheBroom</h1>
<p align="center">See how much disk space developer caches use, and clear them from your menu bar or tray.<br>
For macOS, Linux and Windows.</p>

![CacheBroom on macOS, with caches grouped by tool and sorted by size](docs/screenshots/hero.png)

npm, pnpm, uv, Go, Gradle, VS Code and the rest each keep their own cache, in their own place, and
few of them ever shrink. CacheBroom finds them, groups them by tool, and clears the ones you pick.

- **Grouped by tool.** Nearly 40 tools, including npm, Yarn, pnpm, Bun, pip, uv, Hugging Face, Claude,
  Go, Rust, Gradle, Maven, Xcode, VS Code, JetBrains and browsers. Electron apps are found
  automatically.
- **Careful by default.** **Select safe** ticks only what tools rebuild on their own. Downloaded
  models, test browsers and folders it does not recognise are left for you, with a note on each.
- **Knows what is not cache.** Your Hugging Face login, Poetry environments, Claude conversations
  and JetBrains Local History sit next to caches. CacheBroom leaves them alone.
- **Private.** It makes no network requests and collects nothing.

| Confirm on macOS | Linux |
|---|---|
| ![Confirmation, listing items that are slow to get back and apps to quit first](docs/screenshots/macos-confirm.png) | ![CacheBroom on Linux](docs/screenshots/linux.png) |

## Install

Download the latest version from [Releases](https://github.com/GermaVinsmoke/cachebroom/releases).

| System | File | First start |
|---|---|---|
| macOS 14 or later | `macos.zip` | Move the app to Applications and open it. macOS blocks it, because the app is not notarized by Apple. Choose **Open Anyway** in System Settings, under Privacy & Security. |
| Windows 10 or 11 | `setup.exe` | Windows may warn about an unknown publisher, because the installer is not signed. Choose **More info**, then **Run anyway**. |
| Linux | `.deb`, `.rpm` or `.AppImage` | Needs WebKitGTK 4.1 (Ubuntu 22.04, Debian 12, Fedora 37 or later). |

If you would rather not run unsigned downloads, [build it yourself](CONTRIBUTING.md#build-and-test).
It takes one command on a Mac: `macos/scripts/build-app.sh --install`.

> The Windows version and the Linux tray icon are new and have had little real-world use. Please
> [report](https://github.com/GermaVinsmoke/cachebroom/issues) anything odd.

## Use

Open it from the menu bar or tray, click a group to see what is in it, tick what you want gone and
choose **Clear**. It asks once more, then deletes permanently. Nothing goes to the Trash or Recycle
Bin.

It scans when it starts, every 6 hours, and when you open it if the last scan is over 10 minutes
old. To start it with your computer, turn on **Open at login** in its settings. Avoid clearing a
tool's cache while that tool is installing or building something.

**No icon on a Mac?** When the menu bar is full, macOS hides items behind the notch. Quit another
menu bar app, or make CacheBroom narrower and restart it:
`defaults write io.github.germavinsmoke.cachebroom showSizeInMenuBar -bool false`

**No icon on Linux?** GNOME needs the
[AppIndicator extension](https://extensions.gnome.org/extension/615/appindicator-support/) to show
tray icons. Without it, start CacheBroom again to bring its window back.

## Limits

- Only default cache locations are scanned. A cache moved with a setting such as
  `npm config set cache`, with `XDG_CACHE_HOME`, or through a link is not found. Neither are Snap
  and Flatpak apps.
- Docker keeps images and build cache in its own storage. Use `docker system prune`.
- pnpm, Bun and uv can share disk space between their cache and your projects, so clearing them may
  free less than shown.

## Contribute

Is a tool missing? Adding one usually means a few lines in [`catalog.json`](catalog.json). See
[CONTRIBUTING.md](CONTRIBUTING.md).

[MIT license](LICENSE)
