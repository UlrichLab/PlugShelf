#!/bin/zsh
# Builds “PlugShelf Level.vst3” (Apple Silicon + Intel) into the folder given: the two small effects behind Auto Gain.
set -euo pipefail
cd "$(dirname "$0")/.."
B="${1:?where to}/PlugShelf Level.vst3"
rm -rf "$B"; mkdir -p "$B/Contents/MacOS"
clang -O2 -std=c11 -Wall -Wextra -Werror -fvisibility=hidden -arch arm64 -arch x86_64 -mmacosx-version-min=11.0 \
  -bundle -o "$B/Contents/MacOS/PlugShelf Level" Sources/Level/level.c
strip -x "$B/Contents/MacOS/PlugShelf Level"
print -n 'BNDL????' > "$B/Contents/PkgInfo"
cat > "$B/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>PlugShelf Level</string>
  <key>CFBundleIdentifier</key><string>local.plugshelf.level</string>
  <key>CFBundleExecutable</key><string>PlugShelf Level</string>
  <key>CFBundlePackageType</key><string>BNDL</string>
  <key>CFBundleShortVersionString</key><string>1.1.0</string>
  <key>CFBundleVersion</key><string>1.1.0</string>
  <key>NSHumanReadableCopyright</key><string>PlugShelf</string>
</dict></plist>
PLIST
xattr -cr "$B"
codesign --force --sign - "$B" 2>/dev/null
