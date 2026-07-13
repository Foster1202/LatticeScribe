#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPOSITORY_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
VERSION="8.1.2"
ARCHIVE_NAME="ffmpeg-$VERSION.tar.xz"
SOURCE_URL="https://ffmpeg.org/releases/$ARCHIVE_NAME"
EXPECTED_SHA256="464beb5e7bf0c311e68b45ae2f04e9cc2af88851abb4082231742a74d97b524c"
DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-26.0}"
SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
CACHE_DIR="${FFMPEG_DOWNLOAD_DIR:-$REPOSITORY_ROOT/build/macos/downloads}"
ARCHIVE="${FFMPEG_SOURCE_ARCHIVE:-$CACHE_DIR/$ARCHIVE_NAME}"
OUTPUT_DIR="${FFMPEG_OUTPUT_DIR:-$REPOSITORY_ROOT/build/macos/ffmpeg}"
FETCH=0

fail() { echo "error: $*" >&2; exit 1; }
usage() { echo "usage: $0 [--fetch]"; }

while (( $# )); do
    case "$1" in
        --fetch) FETCH=1 ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; fail "unknown argument: $1" ;;
    esac
    shift
done

[[ "$(uname -s)" == "Darwin" ]] || fail "FFmpeg must be built on macOS"
[[ "$(uname -m)" == "arm64" ]] || fail "this FFmpeg profile supports arm64 only"
for tool in clang make shasum tar xcrun; do command -v "$tool" >/dev/null || fail "required tool is missing: $tool"; done

if (( FETCH )); then
    [[ -z "${FFMPEG_SOURCE_ARCHIVE:-}" ]] || fail "--fetch cannot be combined with FFMPEG_SOURCE_ARCHIVE"
    mkdir -p "$CACHE_DIR"
    TEMP_ARCHIVE="$ARCHIVE.download.$$"
    /usr/bin/curl --fail --location --proto '=https' --tlsv1.2 --retry 3 --output "$TEMP_ARCHIVE" "$SOURCE_URL"
    ACTUAL_SHA="$(/usr/bin/shasum -a 256 "$TEMP_ARCHIVE" | awk '{print $1}')"
    [[ "$ACTUAL_SHA" == "$EXPECTED_SHA256" ]] || { /bin/rm -f "$TEMP_ARCHIVE"; fail "download checksum mismatch: $ACTUAL_SHA"; }
    mv "$TEMP_ARCHIVE" "$ARCHIVE"
fi

[[ -f "$ARCHIVE" ]] || fail "official source archive is absent: $ARCHIVE (provide FFMPEG_SOURCE_ARCHIVE or explicitly use --fetch)"
ACTUAL_SHA="$(/usr/bin/shasum -a 256 "$ARCHIVE" | awk '{print $1}')"
[[ "$ACTUAL_SHA" == "$EXPECTED_SHA256" ]] || fail "FFmpeg archive checksum mismatch: expected $EXPECTED_SHA256, found $ACTUAL_SHA"
/usr/bin/tar -tJf "$ARCHIVE" >/dev/null || fail "FFmpeg source archive integrity check failed"

WORK_ROOT="${FFMPEG_BUILD_WORK_ROOT:-$(mktemp -d "${TMPDIR:-/tmp}/latticescribe-ffmpeg-build.XXXXXX")}"
cleanup() { [[ "${KEEP_FFMPEG_BUILD_WORK:-0}" == "1" ]] || /bin/rm -rf "$WORK_ROOT"; }
trap cleanup EXIT
mkdir -p "$WORK_ROOT/source" "$WORK_ROOT/prefix"
/usr/bin/tar -xJf "$ARCHIVE" -C "$WORK_ROOT/source" --strip-components=1

CONFIGURE_FLAGS=(
    --prefix="$WORK_ROOT/prefix"
    --cc="$(xcrun --find clang)"
    --host-cc="$(xcrun --find clang)"
    --host-ld="$(xcrun --find clang)"
    --host-cflags="-O2 -isysroot $SDKROOT -mmacosx-version-min=$DEPLOYMENT_TARGET"
    --host-ldflags="-isysroot $SDKROOT -mmacosx-version-min=$DEPLOYMENT_TARGET"
    --arch=arm64
    --target-os=darwin
    --sysroot="$SDKROOT"
    --disable-shared
    --enable-static
    --disable-autodetect
    --disable-gpl
    --disable-version3
    --disable-nonfree
    --disable-network
    --disable-doc
    --disable-debug
    --disable-ffplay
    --disable-ffprobe
    --disable-avdevice
    --disable-sdl2
    --disable-securetransport
    --extra-cflags="-O2 -mmacosx-version-min=$DEPLOYMENT_TARGET"
    --extra-ldflags="-mmacosx-version-min=$DEPLOYMENT_TARGET"
)
(
    cd "$WORK_ROOT/source"
    ./configure "${CONFIGURE_FLAGS[@]}"
    /usr/bin/make -j"$(/usr/sbin/sysctl -n hw.logicalcpu)" ffmpeg
)

STAGED="$WORK_ROOT/source/ffmpeg"
[[ -x "$STAGED" ]] || fail "FFmpeg build did not produce an executable"
[[ "$(/usr/bin/lipo -archs "$STAGED")" == "arm64" ]] || fail "FFmpeg is not thin arm64"
"$STAGED" -hide_banner -version | grep -F 'ffmpeg version 8.1.2' >/dev/null || fail "unexpected FFmpeg version"
BUILD_CONFIGURATION="$("$STAGED" -hide_banner -buildconf 2>&1)"
[[ "$BUILD_CONFIGURATION" != *--enable-gpl* && "$BUILD_CONFIGURATION" != *--enable-nonfree* && "$BUILD_CONFIGURATION" != *--enable-version3* ]] || fail "FFmpeg configuration is not LGPL-only"
BUILD_INFO="$(/usr/bin/xcrun vtool -show-build "$STAGED")"
printf '%s\n' "$BUILD_INFO" | grep -Eq "minos +$DEPLOYMENT_TARGET([. ]|$)" || fail "FFmpeg minimum OS is not $DEPLOYMENT_TARGET"

mkdir -p "$OUTPUT_DIR/licenses"
/usr/bin/ditto "$STAGED" "$OUTPUT_DIR/ffmpeg"
chmod 755 "$OUTPUT_DIR/ffmpeg"
/usr/bin/ditto "$WORK_ROOT/source/COPYING.LGPLv2.1" "$OUTPUT_DIR/licenses/COPYING.LGPLv2.1"
/usr/bin/ditto "$WORK_ROOT/source/COPYING.LGPLv3" "$OUTPUT_DIR/licenses/COPYING.LGPLv3"
printf '%s\n' \
    "FFmpeg $VERSION" \
    "Source: $SOURCE_URL" \
    "Source SHA-256: $EXPECTED_SHA256" \
    "Architecture: arm64" \
    "Deployment target: macOS $DEPLOYMENT_TARGET" \
    "License profile: LGPL-only (GPL, version3, and nonfree disabled)" \
    "Configure: ${CONFIGURE_FLAGS[*]}" >"$OUTPUT_DIR/BUILD-INFO.txt"

echo "FFmpeg packaging complete."
echo "  output: $OUTPUT_DIR/ffmpeg"
echo "  source SHA-256: $EXPECTED_SHA256"
echo "  binary SHA-256: $(/usr/bin/shasum -a 256 "$OUTPUT_DIR/ffmpeg" | awk '{print $1}')"
echo "  architecture: arm64"
echo "  minimum macOS: $DEPLOYMENT_TARGET"
echo "  license: LGPL-only configuration"
