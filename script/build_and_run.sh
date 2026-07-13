#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="LatticeScribe"
BUNDLE_ID="com.foster1202.LatticeScribe"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="$ROOT_DIR/macos/LatticeScribe.xcodeproj"
BUILD_ROOT="$ROOT_DIR/build/macos"
DERIVED_DATA="$BUILD_ROOT/DerivedDataDev"
PRODUCTS_DIR="$BUILD_ROOT/dev"
APP_BUNDLE="$PRODUCTS_DIR/$APP_NAME.app"
RESOURCES="$APP_BUNDLE/Contents/Resources"
BACKEND_RESOURCE="$RESOURCES/backend/latticescribe_backend/latticescribe_backend"
FFMPEG_RESOURCE="$RESOURCES/ffmpeg/ffmpeg"

if [[ "$(uname -m)" != "arm64" ]]; then
  echo "The current development target requires an Apple Silicon host." >&2
  exit 2
fi
if [[ ! -d "$PROJECT" ]]; then
  echo "Missing Xcode project: $PROJECT" >&2
  exit 2
fi

/usr/bin/pkill -x "$APP_NAME" >/dev/null 2>&1 || true

(
  cd "$ROOT_DIR/frontend"
  npm test
  npm run build:desktop
)

xcodebuild \
  -project "$PROJECT" \
  -scheme "$APP_NAME" \
  -configuration Debug \
  -derivedDataPath "$DERIVED_DATA" \
  -destination "platform=macOS,arch=arm64" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=YES \
  MACOSX_DEPLOYMENT_TARGET=26.0 \
  CONFIGURATION_BUILD_DIR="$PRODUCTS_DIR" \
  CODE_SIGNING_ALLOWED=NO \
  build

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "Xcode did not produce $APP_BUNDLE" >&2
  exit 1
fi

/bin/rm -rf "$RESOURCES/frontend" "$RESOURCES/backend" "$RESOURCES/ffmpeg"
/bin/mkdir -p \
  "$RESOURCES/frontend" \
  "$(dirname "$BACKEND_RESOURCE")" \
  "$(dirname "$FFMPEG_RESOURCE")"
/usr/bin/ditto "$ROOT_DIR/frontend/dist" "$RESOURCES/frontend"

PACKAGED_BACKEND="$BUILD_ROOT/backend/latticescribe_backend"
if [[ -x "$PACKAGED_BACKEND/latticescribe_backend" ]]; then
  /bin/rm -rf "$(dirname "$BACKEND_RESOURCE")"
  /usr/bin/ditto "$PACKAGED_BACKEND" "$(dirname "$BACKEND_RESOURCE")"
else
  /bin/cp "$ROOT_DIR/script/source_backend_launcher.sh" "$BACKEND_RESOURCE"
  /bin/chmod 755 "$BACKEND_RESOURCE"
  /usr/bin/printf '%s\n' "$ROOT_DIR" > "$RESOURCES/dev-source-root.txt"
fi

if [[ -x "$BUILD_ROOT/ffmpeg/ffmpeg" ]]; then
  FFMPEG_SOURCE="$BUILD_ROOT/ffmpeg/ffmpeg"
elif FFMPEG_SOURCE="$(command -v ffmpeg)" && [[ -x "$FFMPEG_SOURCE" ]]; then
  :
else
  echo "FFmpeg is unavailable. Build the pinned release binary or install a development copy." >&2
  exit 1
fi
/bin/cp "$FFMPEG_SOURCE" "$FFMPEG_RESOURCE"
/bin/chmod 755 "$FFMPEG_RESOURCE"

if [[ -x "$ROOT_DIR/packaging/macos/sign_app.sh" ]]; then
  MACOS_SIGNING_IDENTITY="-" "$ROOT_DIR/packaging/macos/sign_app.sh" "$APP_BUNDLE"
else
  /usr/bin/codesign --force --sign - "$FFMPEG_RESOURCE"
  /usr/bin/codesign --force --sign - "$APP_BUNDLE"
fi
/usr/bin/codesign --verify --strict --verbose=2 "$APP_BUNDLE"

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

case "$MODE" in
  run)
    open_app
    ;;
  --debug|debug)
    /usr/bin/lldb -- "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    /bin/sleep 3
    /usr/bin/pgrep -x "$APP_NAME" >/dev/null
    ;;
  *)
    echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2
    exit 2
    ;;
esac
