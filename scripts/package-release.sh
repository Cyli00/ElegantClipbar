#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
"$ROOT/scripts/package-app.sh" --universal
APP_PATH="$ROOT/build/universal/ElegantClipbar.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PATH/Contents/Info.plist")"
NAME="ElegantClipbar-${VERSION}-macOS-universal"
STAGING_DIRECTORY="$(mktemp -d "$ROOT/build/.release-stage.XXXXXX")"
trap 'rm -rf "$STAGING_DIRECTORY"' EXIT

mkdir -p "$STAGING_DIRECTORY/disk" "$STAGING_DIRECTORY/artifacts"
ditto "$APP_PATH" "$STAGING_DIRECTORY/disk/ElegantClipbar.app"
ln -s /Applications "$STAGING_DIRECTORY/disk/Applications"
hdiutil create -volname "ElegantClipbar $VERSION" \
  -srcfolder "$STAGING_DIRECTORY/disk" -fs HFS+ -format UDZO \
  "$STAGING_DIRECTORY/artifacts/$NAME.dmg"
hdiutil verify "$STAGING_DIRECTORY/artifacts/$NAME.dmg"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" \
  "$STAGING_DIRECTORY/artifacts/$NAME-portable.zip"
unzip -tq "$STAGING_DIRECTORY/artifacts/$NAME-portable.zip"

(
  cd "$STAGING_DIRECTORY/artifacts"
  LC_ALL=C shasum -a 256 "$NAME.dmg" > "$NAME.dmg.sha256"
  LC_ALL=C shasum -a 256 "$NAME-portable.zip" > "$NAME-portable.zip.sha256"
)

# Preserve the previous release as one recoverable directory before replacing it.
OUTPUT_DIRECTORY="$ROOT/build/release"
if [[ -e "$OUTPUT_DIRECTORY" ]]; then
  PREVIOUS_DIRECTORY="$(mktemp -d "${TMPDIR:-/tmp}/ElegantClipbar-release-previous.XXXXXX")"
  mv "$OUTPUT_DIRECTORY" "$PREVIOUS_DIRECTORY/release"
  printf 'Previous release preserved at: %s/release\n' "$PREVIOUS_DIRECTORY"
fi
mv "$STAGING_DIRECTORY/artifacts" "$OUTPUT_DIRECTORY"
printf 'Release artifacts: %s\n' "$OUTPUT_DIRECTORY"
