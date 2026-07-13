#!/bin/bash
set -euo pipefail

APP="${1:-}"
VERSION="${LATTICESCRIBE_VERSION:-${APP_VERSION:-0.1.0}}"
ARCH="${LATTICESCRIBE_ARCH:-arm64}"
REPOSITORY_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUTPUT="${2:-$REPOSITORY_ROOT/dist/macos/LatticeScribe-$VERSION-$ARCH.dmg}"
fail() { echo "error: $*" >&2; exit 1; }
[[ -d "$APP/Contents" ]] || fail "usage: $0 /path/to/LatticeScribe.app [output.dmg]"
[[ "$(uname -m)" == "$ARCH" ]] || fail "host architecture $(uname -m) does not match requested $ARCH"
command -v hdiutil >/dev/null || fail "hdiutil is required"

STAGING="$(mktemp -d "${TMPDIR:-/tmp}/LatticeScribe-dmg.XXXXXX")"
cleanup() { /bin/rm -rf "$STAGING"; }
trap cleanup EXIT
/usr/bin/ditto "$APP" "$STAGING/LatticeScribe.app"
/bin/ln -s /Applications "$STAGING/Applications"
mkdir -p "$(dirname "$OUTPUT")"
/bin/rm -f "$OUTPUT"
/usr/bin/hdiutil create -quiet -fs HFS+ -format UDZO -imagekey zlib-level=9 \
    -volname "LatticeScribe $VERSION" -srcfolder "$STAGING" "$OUTPUT"
/usr/bin/hdiutil verify "$OUTPUT"
[[ "$(/usr/bin/hdiutil imageinfo -plist "$OUTPUT" | /usr/bin/plutil -extract Properties.'Software License Agreement' raw -o - - 2>/dev/null || true)" != "true" ]] || fail "unexpected license-dialog DMG"
/usr/bin/shasum -a 256 "$OUTPUT" >"$OUTPUT.sha256"
echo "DMG created: $OUTPUT"
echo "SHA-256: $(awk '{print $1}' "$OUTPUT.sha256")"
