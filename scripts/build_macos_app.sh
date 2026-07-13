#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="LatticeScribe"
VERSION="${LATTICESCRIBE_VERSION:-${APP_VERSION:-0.1.0}}"
ARCH="${MACOS_ARCH:-$(uname -m)}"
DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-26.0}"
BUILD_ROOT="$ROOT_DIR/build/macos"
XCODE_PRODUCTS="$BUILD_ROOT/xcode/Release"
DERIVED_DATA="$BUILD_ROOT/DerivedDataRelease"
BACKEND_DIR="$BUILD_ROOT/backend/latticescribe_backend"
FFMPEG_PATH="$BUILD_ROOT/ffmpeg/ffmpeg"
LICENSES_DIR="$BUILD_ROOT/licenses"
DIST_DIR="$ROOT_DIR/dist/macos"
APP_PATH="$DIST_DIR/$APP_NAME.app"
DMG_PATH="$DIST_DIR/$APP_NAME-$VERSION-$ARCH.dmg"
CHECKSUM_PATH="$DMG_PATH.sha256"
PROJECT="$ROOT_DIR/macos/LatticeScribe.xcodeproj"
REUSE_COMPONENTS="${LATTICESCRIBE_REUSE_COMPONENTS:-0}"

fail() {
  echo "error: $*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "required tool is unavailable: $1"
}

[[ "$(uname -s)" == "Darwin" ]] || fail "the macOS release must be built on macOS"
[[ "$ARCH" == "arm64" ]] || fail "the current MLX release profile supports arm64 only"
[[ "$DEPLOYMENT_TARGET" == "26.0" ]] || fail "MLX 0.31.2 requires MACOSX_DEPLOYMENT_TARGET=26.0"
[[ -d "$PROJECT" ]] || fail "missing Xcode project: $PROJECT"

for tool in xcodebuild xcrun node npm curl shasum codesign hdiutil file lipo otool rg; do
  require_command "$tool"
done

echo "Building $APP_NAME $VERSION ($ARCH, macOS $DEPLOYMENT_TARGET)"
echo "Xcode: $(xcodebuild -version | tr '\n' ' ')"
echo "Node: $(node --version); npm: $(npm --version)"

PYTHON_TEST_BIN="${PYTHON_TEST_BIN:-$ROOT_DIR/.venv/bin/python}"
[[ -x "$PYTHON_TEST_BIN" ]] || fail "source test Python is unavailable: $PYTHON_TEST_BIN"
(
  cd "$ROOT_DIR"
  PYTHONWARNINGS=error PYTHONPYCACHEPREFIX="${TMPDIR:-/tmp}/latticescribe-test-pycache" \
    "$PYTHON_TEST_BIN" -m unittest discover -s tests -v
)

(
  cd "$ROOT_DIR/frontend"
  if [[ ! -x node_modules/.bin/vite ]]; then
    npm ci
  fi
  npm test
  npm run build:desktop
)
if rg -q 'http://localhost:8000' "$ROOT_DIR"/frontend/dist/assets/*.js; then
  fail "desktop frontend unexpectedly embeds the browser development API URL"
fi
"$PYTHON_TEST_BIN" "$ROOT_DIR/packaging/macos/collect_frontend_licenses.py" \
  "$ROOT_DIR/frontend" "$LICENSES_DIR/Frontend"

if [[ "$REUSE_COMPONENTS" != "1" || ! -x "$FFMPEG_PATH" ]]; then
  "$ROOT_DIR/packaging/macos/build_ffmpeg.sh"
fi
[[ -x "$FFMPEG_PATH" ]] || fail "FFmpeg build output is missing: $FFMPEG_PATH"

if [[ "$REUSE_COMPONENTS" != "1" || ! -x "$BACKEND_DIR/latticescribe_backend" ]]; then
  "$ROOT_DIR/packaging/macos/prepare_python.sh"
  "$ROOT_DIR/packaging/macos/build_backend.sh"
fi
[[ -x "$BACKEND_DIR/latticescribe_backend" ]] || fail "backend output is missing"

LATTICESCRIBE_FRONTEND_DIR="$ROOT_DIR/frontend/dist" \
LATTICESCRIBE_FFMPEG_PATH="$FFMPEG_PATH" \
  "$ROOT_DIR/packaging/macos/smoke_backend.sh" "$BACKEND_DIR"

/bin/rm -rf "$BUILD_ROOT/DerivedDataTests"
xcodebuild \
  -project "$PROJECT" \
  -scheme "$APP_NAME" \
  -configuration Debug \
  -derivedDataPath "$BUILD_ROOT/DerivedDataTests" \
  -destination "platform=macOS,arch=arm64" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=YES \
  MACOSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION=1 \
  test

/bin/rm -rf "$XCODE_PRODUCTS" "$DERIVED_DATA"
/bin/mkdir -p "$XCODE_PRODUCTS" "$DIST_DIR"
xcodebuild \
  -project "$PROJECT" \
  -scheme "$APP_NAME" \
  -configuration Release \
  -derivedDataPath "$DERIVED_DATA" \
  -destination "platform=macOS,arch=arm64" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=YES \
  MACOSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION=1 \
  CONFIGURATION_BUILD_DIR="$XCODE_PRODUCTS" \
  CODE_SIGNING_ALLOWED=NO \
  build

BUILT_APP="$XCODE_PRODUCTS/$APP_NAME.app"
[[ -d "$BUILT_APP" ]] || fail "Xcode did not produce $BUILT_APP"

/bin/rm -rf "$APP_PATH"
/usr/bin/ditto "$BUILT_APP" "$APP_PATH"
RESOURCES="$APP_PATH/Contents/Resources"
/bin/mkdir -p "$RESOURCES/backend" "$RESOURCES/ffmpeg" "$RESOURCES/frontend" "$RESOURCES/Licenses"
/usr/bin/ditto "$BACKEND_DIR" "$RESOURCES/backend/latticescribe_backend"
/bin/cp "$FFMPEG_PATH" "$RESOURCES/ffmpeg/ffmpeg"
/bin/cp "$BUILD_ROOT/ffmpeg/BUILD-INFO.txt" "$RESOURCES/ffmpeg/BUILD-INFO.txt"
/bin/chmod 755 "$RESOURCES/ffmpeg/ffmpeg" "$RESOURCES/backend/latticescribe_backend/latticescribe_backend"
/usr/bin/ditto "$ROOT_DIR/frontend/dist" "$RESOURCES/frontend"
/bin/cp "$ROOT_DIR/THIRD_PARTY_NOTICES.md" "$RESOURCES/THIRD_PARTY_NOTICES.md"
/bin/cp "$ROOT_DIR/LICENSE" "$RESOURCES/LATTICESCRIBE_LICENSE.txt"
if [[ -d "$LICENSES_DIR" ]]; then
  /usr/bin/ditto "$LICENSES_DIR" "$RESOURCES/Licenses"
fi
if [[ -d "$BUILD_ROOT/ffmpeg/licenses" ]]; then
  /usr/bin/ditto "$BUILD_ROOT/ffmpeg/licenses" "$RESOURCES/Licenses/FFmpeg"
fi

if find "$APP_PATH" -type f \( -name '*.safetensors' -o -name 'pytorch_model*.bin' -o -name 'ggml*.bin' -o -name 'weights.npz' \) -print -quit | grep -q .; then
  fail "model weights were unexpectedly embedded"
fi
[[ ! -d "$APP_PATH/Contents/Resources/frontend/node_modules" ]] || fail "node_modules was embedded"

MACOS_SIGNING_IDENTITY="${MACOS_SIGNING_IDENTITY:--}" \
  "$ROOT_DIR/packaging/macos/sign_app.sh" "$APP_PATH"
"$ROOT_DIR/packaging/macos/verify_bundle.sh" "$APP_PATH"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  MACOS_NOTARY_PROFILE="$NOTARY_PROFILE" \
    "$ROOT_DIR/packaging/macos/notarize_app.sh" "$APP_PATH"
fi

/bin/rm -f "$DMG_PATH" "$CHECKSUM_PATH"
"$ROOT_DIR/packaging/macos/create_dmg.sh" "$APP_PATH" "$DMG_PATH"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  MACOS_NOTARY_PROFILE="$NOTARY_PROFILE" \
    "$ROOT_DIR/packaging/macos/notarize_app.sh" "$DMG_PATH"
fi

(
  cd "$DIST_DIR"
  shasum -a 256 "$(basename "$DMG_PATH")" > "$(basename "$CHECKSUM_PATH")"
)

echo
echo "Release artifacts"
echo "  app: $APP_PATH ($(du -sh "$APP_PATH" | awk '{print $1}'))"
echo "  dmg: $DMG_PATH ($(du -sh "$DMG_PATH" | awk '{print $1}'))"
echo "  sha256: $(awk '{print $1}' "$CHECKSUM_PATH")"
echo "  signing identity: ${MACOS_SIGNING_IDENTITY:--}"
if [[ -z "${NOTARY_PROFILE:-}" ]]; then
  echo "  notarization: skipped (NOTARY_PROFILE is unset)"
fi
