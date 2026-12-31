#!/bin/zsh
# Builds build/PlugShelf.app (Apple Silicon + Intel) from the Swift package, web/ and ableton/.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="0.19.0"
OUT="build/PlugShelf.app"
# Assemble and sign outside the project folder: when it lives in iCloud Drive, the File Provider
# stamps Finder info onto a fresh bundle, and codesign refuses to sign it ("detritus not allowed").
STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/plugshelf-build.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT
APP="$STAGE_DIR/PlugShelf.app"

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/PlugShelf"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/PlugShelf"
strip -S "$APP/Contents/MacOS/PlugShelf"      # debug info names the folders of the Mac it was built on
cp -R web "$APP/Contents/Resources/web"
cp CHANGELOG.md "$APP/Contents/Resources/CHANGELOG.md"      # shown in the app after an update
mkdir -p "$APP/Contents/Resources/ableton"
cp -R ableton/PlugShelf "$APP/Contents/Resources/ableton/PlugShelf"
find "$APP/Contents/Resources" -name "__pycache__" -prune -exec rm -rf {} +

./scripts/build-level.sh "$APP/Contents/Resources"      # Auto Gain and PlugShelf Track, copied to the plug-in folder when first used

ICONSET="build/PlugShelf.iconset"
rm -rf "$ICONSET"
swift scripts/make_icon.swift "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/PlugShelf.icns"
cp "$ICONSET/icon_128x128@2x.png" "$APP/Contents/Resources/web/remote/icon.png"   # iPad home-screen icon
rm -rf "$ICONSET"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>PlugShelf</string>
  <key>CFBundleDisplayName</key><string>PlugShelf</string>
  <key>CFBundleIdentifier</key><string>local.plugshelf.app</string>
  <key>CFBundleExecutable</key><string>PlugShelf</string>
  <key>CFBundleIconFile</key><string>PlugShelf</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>CFBundleDocumentTypes</key><array><dict>
    <key>CFBundleTypeName</key><string>PlugShelf Chain</string>
    <key>CFBundleTypeRole</key><string>Editor</string>
    <key>LSHandlerRank</key><string>Owner</string>
    <key>LSItemContentTypes</key><array><string>local.plugshelf.chain</string></array>
  </dict></array>
  <key>UTExportedTypeDeclarations</key><array><dict>
    <key>UTTypeIdentifier</key><string>local.plugshelf.chain</string>
    <key>UTTypeDescription</key><string>PlugShelf Chain</string>
    <key>UTTypeConformsTo</key><array><string>public.data</string></array>
    <key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>plugshelf</string></array></dict>
  </dict></array>
  <key>NSMicrophoneUsageDescription</key><string>PlugShelf listens to the input you choose and measures your music. Nothing is recorded to disk.</string>
  <key>NSAudioCaptureUsageDescription</key><string>PlugShelf listens to what Ableton Live plays and measures it. Nothing is recorded to disk.</string>
  <key>NSHumanReadableCopyright</key><string>PlugShelf</string>
</dict>
</plist>
PLIST

xattr -cr "$APP"

# Sign with a stable identity when there is one, so macOS keeps privacy permissions
# (e.g. "access to Documents", which plugins opened by PlugShelf ask for) across rebuilds.
# An ad-hoc signature changes with every build, and macOS then asks again.
# Override with PLUGSHELF_SIGN_ID=<identity or SHA-1>, or PLUGSHELF_SIGN_ID=- for ad hoc.
# The project's own certificate "PlugShelf" comes first: the published app carries it too, so macOS sees one app everywhere.
PROJECT_ID="62377C7AD6B9B076473730C702A294BB614BD46E"
SIGN_ID="${PLUGSHELF_SIGN_ID:-}"
if [[ -z "$SIGN_ID" ]] && security find-identity -p codesigning 2>/dev/null | grep -q "$PROJECT_ID"; then SIGN_ID="$PROJECT_ID"; fi
if [[ -z "$SIGN_ID" ]]; then
  SIGN_ID=$(security find-identity -v -p codesigning 2>/dev/null \
    | awk '/"(Apple Development|Developer ID Application|Mac Developer)/ { print $2; exit }')
fi
if [[ -n "$SIGN_ID" && "$SIGN_ID" != "-" ]]; then
  codesign --force --deep --timestamp=none --sign "$SIGN_ID" "$APP"
  echo "Signed with a stable identity (${SIGN_ID:0:8}…)"
else
  codesign --force --deep --sign - "$APP"
  echo "Signed ad hoc (macOS will ask for permissions again after each build)"
fi
mkdir -p build
rm -rf "$OUT"
ditto --noextattr "$APP" "$OUT"
codesign --verify --deep --strict "$OUT"
echo "Done: $OUT"
