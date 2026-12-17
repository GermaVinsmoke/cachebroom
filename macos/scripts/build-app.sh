#!/bin/zsh
# Builds dist/CacheBroom.app. With --install, also copies it to /Applications and starts it.
# UNIVERSAL=1 builds for both Apple silicon and Intel.
# VERSION sets the version number.
set -euo pipefail
cd "${0:A:h}/.."

# One build per processor, joined below. Swift's own multi-processor build cannot embed catalog.json.
[[ "${UNIVERSAL:-}" == 1 ]] && processors=(arm64 x86_64) || processors=("$(uname -m)")
programs=()
for processor in $processors; do
  flags=(-c release --product CacheBroom --arch "$processor")
  swift build "${flags[@]}"
  programs+=("$(swift build "${flags[@]}" --show-bin-path)/CacheBroom")
done
app="dist/CacheBroom.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp ../desktop/app/icons/icon.icns "$app/Contents/Resources/AppIcon.icns"
lipo -create $programs -output "$app/Contents/MacOS/CacheBroom"

# LSUIElement keeps the app in the menu bar only: no Dock icon, no app switcher entry.
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>io.github.germavinsmoke.cachebroom</string>
  <key>CFBundleName</key><string>CacheBroom</string>
  <key>CFBundleExecutable</key><string>CacheBroom</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION:-1.0.0}</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$app"
echo "Built $app"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x CacheBroom || true
  rm -rf /Applications/CacheBroom.app
  ditto "$app" /Applications/CacheBroom.app
  open /Applications/CacheBroom.app
  echo "Installed and started /Applications/CacheBroom.app"
fi
