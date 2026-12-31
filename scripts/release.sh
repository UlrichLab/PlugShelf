#!/bin/zsh
# Publishes the version in build.sh as a GitHub release. The notes come from CHANGELOG.md: no section, no release.
#   ./scripts/release.sh --dry-run   shows the notes, builds and verifies, publishes nothing
set -euo pipefail
cd "$(dirname "$0")/.."

REPO="UlrichLab/PlugShelf"
DRY=""; [[ "${1:-}" == "--dry-run" ]] && DRY=1
VERSION="$(sed -n 's/^VERSION="\(.*\)"$/\1/p' scripts/build.sh)"
fail() { print -u2 "$1"; exit 1; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/plugshelf-release.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
NOTES="$WORK/notes.md"

CHANGES="$(awk -v v="$VERSION" '/^## /{on=($2==v); next} on' CHANGELOG.md)"
[[ "$CHANGES" == *"- "* ]] || fail "CHANGELOG.md does not say what is new in $VERSION. Add a section '## $VERSION – <date>'."
# versions that were never published on their own are news for users too
PUBLISHED="$(gh release list -R "$REPO" -L 1 --json tagName -q '.[0].tagName' 2>/dev/null | sed 's/^v//' || true)"
SKIPPED=""
if [[ -n "$PUBLISHED" && "$PUBLISHED" != "$VERSION" ]] && grep -q "^## $PUBLISHED " CHANGELOG.md; then
  SKIPPED="$(awk -v v="$VERSION" -v p="$PUBLISHED" '/^## /{ if ($2==p) exit; on=seen; if ($2==v) seen=1; if (on) { print "\n## Also new, from " $2; next } } on' CHANGELOG.md)"
fi
cat > "$NOTES" <<TEXT
Ready-to-run app for macOS 13+ (Apple Silicon and Intel). No Swift or Xcode needed.

## What is new
$CHANGES
$SKIPPED

## Install
PlugShelf 0.3.0 or newer offers this update itself (**Install & restart**). Otherwise download **PlugShelf-$VERSION-mac.zip**, unzip and drag PlugShelf.app into Applications. The app is not notarized: on first start allow it once under System Settings → Privacy & Security → Open Anyway (macOS 15+), or right-click → Open (macOS 13–14).

[What was new in earlier versions](https://github.com/$REPO/blob/main/CHANGELOG.md)
TEXT
print "PlugShelf $VERSION\n"; cat "$NOTES"; print

if [[ -z "$DRY" ]]; then
  [[ -z "$(git status --porcelain)" ]] || fail "There are uncommitted changes."
  git fetch -q origin main
  [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || fail "Push main first."
  gh release view "v$VERSION" -R "$REPO" >/dev/null 2>&1 && fail "v$VERSION is already published. Raise VERSION in scripts/build.sh."
fi

# Signed with the project's own certificate: it names nobody, and macOS keeps the permissions of the app across updates.
SIGN_ID="$(sed -n 's/^PROJECT_ID="\(.*\)"$/\1/p' scripts/build.sh)"
security find-identity -p codesigning | grep -q "$SIGN_ID" || fail "The certificate “PlugShelf” is not in the keychain. Without it every user has to allow PlugShelf again."
PLUGSHELF_SIGN_ID="$SIGN_ID" ./scripts/build.sh
ZIP="$WORK/PlugShelf-$VERSION-mac.zip"
ditto -c -k --norsrc --keepParent build/PlugShelf.app "$ZIP"
./scripts/verify-release.sh "$ZIP"

if [[ -n "$DRY" ]]; then print "Dry run: nothing was published."; exit 0; fi
gh release create "v$VERSION" "$ZIP" -R "$REPO" --target "$(git rev-parse HEAD)" --title "PlugShelf $VERSION" --notes-file "$NOTES" --latest
