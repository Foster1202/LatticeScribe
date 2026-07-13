#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPOSITORY_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
APP="${1:-}"
IDENTITY="${MACOS_SIGNING_IDENTITY:--}"
SIDECAR_ENTITLEMENTS="$SCRIPT_DIR/sidecar-entitlements.plist"
APP_ENTITLEMENTS="${MACOS_APP_ENTITLEMENTS:-$REPOSITORY_ROOT/macos/LatticeScribe/LatticeScribe.entitlements}"

fail() { echo "error: $*" >&2; exit 1; }
[[ -n "$APP" && -d "$APP/Contents" ]] || fail "usage: $0 /path/to/LatticeScribe.app"
[[ -f "$SIDECAR_ENTITLEMENTS" ]] || fail "sidecar entitlements are missing"
[[ -f "$APP_ENTITLEMENTS" ]] || fail "app entitlements are missing: $APP_ENTITLEMENTS"
if [[ "$IDENTITY" != "-" ]]; then
    /usr/bin/security find-identity -v -p codesigning | grep -F "$IDENTITY" >/dev/null || fail "signing identity is unavailable: $IDENTITY"
fi

COMMON=(--force --sign "$IDENTITY")
if [[ "$IDENTITY" != "-" ]]; then COMMON+=(--options runtime --timestamp); else COMMON+=(--timestamp=none); fi

# Sign every nested Mach-O leaf explicitly, deepest paths first. Never use --deep.
while IFS= read -r path; do
    [[ "$path" == "$APP/Contents/MacOS/LatticeScribe" ]] && continue
    if [[ "$path" == */backend/latticescribe_backend/latticescribe_backend ]]; then
        /usr/bin/codesign "${COMMON[@]}" --entitlements "$SIDECAR_ENTITLEMENTS" "$path"
    else
        /usr/bin/codesign "${COMMON[@]}" "$path"
    fi
done < <(find "$APP/Contents" -type f -print | awk '{ print length, $0 }' | sort -rn | cut -d' ' -f2- | while IFS= read -r candidate; do /usr/bin/file -b "$candidate" | grep -q 'Mach-O' && printf '%s\n' "$candidate"; done)

/usr/bin/codesign "${COMMON[@]}" --entitlements "$APP_ENTITLEMENTS" "$APP"
/usr/bin/codesign --verify --strict --verbose=2 "$APP"
echo "Signed $APP with identity: $IDENTITY"
