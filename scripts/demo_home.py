#!/usr/bin/env python3
"""Makes a pretend home folder for screenshots, so they show nobody's real files.

    python3 scripts/demo_home.py <new folder> <macos|linux|windows>

It creates empty cache folders and a sizes.json with made-up sizes. Debug builds use them when the
home folder is pointed there and CACHEBROOM_DEMO_SIZES is the path of sizes.json. See
CONTRIBUTING.md for the commands.
"""

import json
import sys
from pathlib import Path

GB, MB = 10**9, 10**6
SIZES = {
    "npm/Package downloads": 8.42 * GB,
    "npm/npx packages": 412 * MB,
    "npm/Logs": 2 * MB,
    "pnpm/Package store": 4.87 * GB,
    "pnpm/Package metadata": 236 * MB,
    "Yarn/Package downloads": 2.31 * GB,
    "Python/uv packages": 6.15 * GB,
    "Python/pip downloads": 1.08 * GB,
    "Python/pre-commit hooks": 344 * MB,
    "Hugging Face/Hugging Face models": 5.6 * GB,
    "Go/Build cache": 3.04 * GB,
    "Go/Modules": 1.92 * GB,
    "VS Code/Extension installers": 1.36 * GB,
    "VS Code/App cache": 418 * MB,
    "Claude/Desktop app cache": 286 * MB,
    "Claude/Claude Code cache": 94 * MB,
    "Claude/Claude Code logs": 61 * MB,
    "Rust/Crate registry": 1.21 * GB,
    "Gradle/Dependencies and build cache": 1.47 * GB,
    "Browser testing/Playwright browsers": 1.12 * GB,
    "Google Chrome/Web cache": 874 * MB,
}


def main(home: Path, platform: str) -> None:
    home.mkdir(parents=True)  # Fails if it exists, so a real home folder is never touched.
    catalog = json.loads((Path(__file__).parent.parent / "catalog.json").read_text("utf-8"))
    sizes = {}
    for group in catalog["groups"]:
        for item in group["items"]:
            name = f"{group['name']}/{item['name']}"
            patterns = item.get("paths", {}).get(platform, [])
            root = catalog["chromium"]["roots"][platform]
            patterns += [f"{root}/{app}/Cache" for app in item.get("chromium", {}).get(platform, [])]
            if name in SIZES and patterns:
                (home / patterns[0].replace("*", "Default")).mkdir(parents=True, exist_ok=True)
                sizes[name] = int(SIZES[name])
    (home / "sizes.json").write_text(json.dumps(sizes, indent=2))


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[2] not in ("macos", "linux", "windows"):
        sys.exit(__doc__)
    main(Path(sys.argv[1]), sys.argv[2])
