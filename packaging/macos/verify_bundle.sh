#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="${1:-}"
ARCH="${LATTICESCRIBE_ARCH:-arm64}"
TARGET="${MACOSX_DEPLOYMENT_TARGET:-26.0}"
fail() { echo "error: $*" >&2; exit 1; }
[[ -d "$APP/Contents" ]] || fail "usage: $0 /path/to/LatticeScribe.app"

RESOURCES="$APP/Contents/Resources"
BACKEND="$RESOURCES/backend/latticescribe_backend"
FFMPEG="$RESOURCES/ffmpeg/ffmpeg"
for required in "$APP/Contents/MacOS/LatticeScribe" "$BACKEND/latticescribe_backend" "$FFMPEG" \
    "$RESOURCES/frontend/index.html" "$RESOURCES/THIRD_PARTY_NOTICES.md" \
    "$RESOURCES/ffmpeg/BUILD-INFO.txt" "$RESOURCES/Licenses/FFmpeg/COPYING.LGPLv2.1" \
    "$RESOURCES/Licenses/FFmpeg/COPYING.LGPLv3" \
    "$RESOURCES/Licenses/Frontend/FRONTEND_LICENSE_MANIFEST.tsv"; do
    [[ -f "$required" ]] || fail "required bundle file is missing: $required"
done
[[ "$(wc -l < "$RESOURCES/Licenses/Frontend/FRONTEND_LICENSE_MANIFEST.tsv")" -gt 1 ]] || fail "frontend license manifest is empty"
[[ -x "$BACKEND/latticescribe_backend" && -x "$FFMPEG" ]] || fail "backend/FFmpeg execute permission is missing"
[[ ! -d "$RESOURCES/frontend/node_modules" ]] || fail "node_modules must not be bundled"
if find "$APP" -type f \( -name '*.safetensors' -o -name 'pytorch_model*.bin' -o -name 'ggml*.bin' -o -name '*.ckpt' \) -print -quit | grep -q .; then fail "model weights must not be bundled"; fi
if find "$APP" -type d \( -iname torch -o -iname torchaudio -o -iname torchvision -o -name node_modules \) -print -quit | grep -q .; then fail "forbidden runtime directory was bundled"; fi

"$SCRIPT_DIR/verify_backend_bundle.py" --architecture "$ARCH" --deployment-target "$TARGET" "$BACKEND"
MACHO_COUNT=0
while IFS= read -r candidate; do
    /usr/bin/file -b "$candidate" | grep -q 'Mach-O' || continue
    MACHO_COUNT=$((MACHO_COUNT + 1))
    [[ "$(/usr/bin/lipo -archs "$candidate")" == "$ARCH" ]] || fail "unexpected architecture: $candidate"
    # The first otool line is the inspected file's own (possibly /Users/...)
    # path, not a dependency. Audit only the indented dependency rows.
    DEPS="$(/usr/bin/otool -L "$candidate" | /usr/bin/tail -n +2)"
    [[ "$DEPS" != *'/opt/homebrew/'* && "$DEPS" != *'/usr/local/'* && "$DEPS" != *'/Users/'* ]] || fail "non-relocatable dependency: $candidate"
    /usr/bin/codesign --verify --strict --verbose=2 "$candidate"
done < <(find "$APP/Contents" -type f -print)
(( MACHO_COUNT > 1 )) || fail "bundle contains too few Mach-O files"

ENTITLEMENTS_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/LatticeScribe-entitlements.XXXXXX")"
trap '/bin/rm -rf "$ENTITLEMENTS_ROOT"' EXIT
OUTER_ENTITLEMENTS="$ENTITLEMENTS_ROOT/outer.plist"
SIDECAR_ENTITLEMENTS="$ENTITLEMENTS_ROOT/sidecar.plist"
/usr/bin/codesign -d --entitlements :- "$APP" >"$OUTER_ENTITLEMENTS" 2>/dev/null
/usr/bin/codesign -d --entitlements :- "$BACKEND/latticescribe_backend" >"$SIDECAR_ENTITLEMENTS" 2>/dev/null
/usr/bin/plutil -lint "$OUTER_ENTITLEMENTS" >/dev/null
/usr/bin/plutil -lint "$SIDECAR_ENTITLEMENTS" >/dev/null
for forbidden in com.apple.security.get-task-allow com.apple.security.cs.disable-library-validation; do
    ! /usr/libexec/PlistBuddy -c "Print :$forbidden" "$OUTER_ENTITLEMENTS" >/dev/null 2>&1 || fail "outer app has forbidden entitlement: $forbidden"
    ! /usr/libexec/PlistBuddy -c "Print :$forbidden" "$SIDECAR_ENTITLEMENTS" >/dev/null 2>&1 || fail "sidecar has forbidden entitlement: $forbidden"
done
[[ "$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.cs.allow-jit' "$SIDECAR_ENTITLEMENTS")" == "true" ]] || fail "sidecar allow-jit entitlement is missing"
[[ "$(grep -c '<key>' "$SIDECAR_ENTITLEMENTS")" -eq 1 ]] || fail "sidecar must have allow-jit and no other entitlements"

FFMPEG_VERSION="$(env -i PATH=/usr/bin:/bin "$FFMPEG" -hide_banner -version | head -1)"
[[ "$FFMPEG_VERSION" == *'ffmpeg version 8.1.2'* ]] || fail "unexpected bundled FFmpeg: $FFMPEG_VERSION"
FFMPEG_CONFIG="$(env -i PATH=/usr/bin:/bin "$FFMPEG" -hide_banner -buildconf 2>&1)"
[[ "$FFMPEG_CONFIG" != *--enable-gpl* && "$FFMPEG_CONFIG" != *--enable-nonfree* && "$FFMPEG_CONFIG" != *--enable-version3* ]] || fail "bundled FFmpeg is not LGPL-only"
grep -F '464beb5e7bf0c311e68b45ae2f04e9cc2af88851abb4082231742a74d97b524c' "$RESOURCES/ffmpeg/BUILD-INFO.txt" >/dev/null || fail "FFmpeg build info lacks the pinned source checksum"

/usr/bin/codesign --verify --strict --verbose=2 "$APP"
echo "Bundle verified: $APP"
echo "  Mach-O files: $MACHO_COUNT (all $ARCH)"
echo "  deployment target: $TARGET"
echo "  FFmpeg: $FFMPEG_VERSION; LGPL-only configuration"
echo "  exclusions: models, Torch, node_modules, Homebrew/developer dependencies"
echo "  signatures: every nested Mach-O and outer app strict-verified"
echo "  entitlements: outer distribution-safe; sidecar allow-jit only"
