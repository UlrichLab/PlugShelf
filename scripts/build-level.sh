#!/bin/zsh
# Builds PlugShelf's own two plugins (Apple Silicon + Intel) into the folder given: “PlugShelf Level.vst3”, the two small effects
# behind Auto Gain, and “PlugShelf Track.vst3”, which hands the sound of a track to the analyzer. Both come from Sources/Level.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:?where to}"

plugin() {                                                     # name, identifier, version, flags for the compiler
  local B="$OUT/$1.vst3"
  rm -rf "$B"; mkdir -p "$B/Contents/MacOS"
  clang -O2 -std=c11 -Wall -Wextra -Werror ${@:4} -fvisibility=hidden -arch arm64 -arch x86_64 -mmacosx-version-min=11.0 \
    -bundle -o "$B/Contents/MacOS/$1" Sources/Level/level.c
  strip -x "$B/Contents/MacOS/$1"
  print -n 'BNDL????' > "$B/Contents/PkgInfo"
  cat > "$B/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>$1</string>
  <key>CFBundleIdentifier</key><string>$2</string>
  <key>CFBundleExecutable</key><string>$1</string>
  <key>CFBundlePackageType</key><string>BNDL</string>
  <key>CFBundleShortVersionString</key><string>$3</string>
  <key>CFBundleVersion</key><string>$3</string>
  <key>NSHumanReadableCopyright</key><string>PlugShelf</string>
</dict></plist>
PLIST
  xattr -cr "$B"
  codesign --force --sign - "$B" 2>/dev/null
}
plugin "PlugShelf Level" local.plugshelf.level 1.1.0
plugin "PlugShelf Track" local.plugshelf.track 1.0.0 -DTRACK -Wno-unused-function -Wno-unused-const-variable
