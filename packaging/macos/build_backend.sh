#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPOSITORY_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PYTHON_FRAMEWORK_ROOT="${PYTHON_FRAMEWORK_ROOT:-$REPOSITORY_ROOT/build/macos/python}"
PYTHON_BIN="${PYTHON_BIN:-$PYTHON_FRAMEWORK_ROOT/Python.framework/Versions/3.12/bin/python3.12}"
OUTPUT_DIR="${BACKEND_OUTPUT_DIR:-$REPOSITORY_ROOT/build/macos/backend/latticescribe_backend}"
LICENSE_OUTPUT="${LICENSE_OUTPUT_DIR:-$REPOSITORY_ROOT/build/macos/licenses}"
REPORT_OUTPUT="${PACKAGING_REPORT_DIR:-$REPOSITORY_ROOT/build/macos/reports}"
DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-26.0}"
SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git -C "$REPOSITORY_ROOT" log -1 --format=%ct)}"

fail() {
    echo "error: $*" >&2
    exit 1
}

[[ "$(uname -s)" == "Darwin" ]] || fail "the arm64 sidecar must be built on macOS"
[[ "$(uname -m)" == "arm64" ]] || fail "this lock/spec supports arm64 only"
[[ -x "$PYTHON_BIN" ]] || fail "verified PSF framework Python 3.12.10 is required at $PYTHON_BIN; run prepare_python.sh first"

# The official framework keeps its distribution install name. This override
# makes the verified repository-local extraction win without modifying /Library.
if [[ "$PYTHON_BIN" == "$PYTHON_FRAMEWORK_ROOT"/* ]]; then
    export DYLD_FRAMEWORK_PATH="$PYTHON_FRAMEWORK_ROOT${DYLD_FRAMEWORK_PATH:+:$DYLD_FRAMEWORK_PATH}"
    LOCAL_PYTHON_LIBRARY="$PYTHON_FRAMEWORK_ROOT/Python.framework/Versions/3.12/Python"
    /usr/bin/otool -L "$PYTHON_BIN" | /usr/bin/grep -F "$LOCAL_PYTHON_LIBRARY" >/dev/null \
        || fail "PyInstaller build Python does not resolve the verified repository-local framework"
fi

PYTHON_AUDIT="$($PYTHON_BIN - <<'PY'
import platform, sys, sysconfig
print(platform.python_version())
print(platform.machine())
print(sysconfig.get_config_var("PYTHONFRAMEWORK") or "")
print(sys.executable)
PY
)"
PYTHON_VERSION="$(printf '%s\n' "$PYTHON_AUDIT" | sed -n '1p')"
PYTHON_ARCH="$(printf '%s\n' "$PYTHON_AUDIT" | sed -n '2p')"
PYTHON_FRAMEWORK="$(printf '%s\n' "$PYTHON_AUDIT" | sed -n '3p')"
[[ "$PYTHON_VERSION" == "3.12.10" ]] || fail "expected Python 3.12.10, found $PYTHON_VERSION"
[[ "$PYTHON_ARCH" == "arm64" ]] || fail "expected an arm64 Python process, found $PYTHON_ARCH"
[[ "$PYTHON_FRAMEWORK" == "Python" ]] || fail "expected the python.org PSF framework runtime, found framework '$PYTHON_FRAMEWORK'"

WORK_ROOT="${BACKEND_BUILD_WORK_ROOT:-$(mktemp -d "${TMPDIR:-/tmp}/latticescribe-backend-build.XXXXXX")}" 
VENV="$WORK_ROOT/venv"
DIST_ROOT="$WORK_ROOT/dist"
PYINSTALLER_WORK="$WORK_ROOT/pyinstaller"
STAGED_OUTPUT="$DIST_ROOT/latticescribe_backend"
PIP_CACHE_DIR="$WORK_ROOT/pip-cache"
PYINSTALLER_CONFIG_DIR="$WORK_ROOT/pyinstaller-config"
PYTHONPYCACHEPREFIX="$WORK_ROOT/pycache"

mkdir -p "$PIP_CACHE_DIR" "$PYINSTALLER_CONFIG_DIR" "$PYTHONPYCACHEPREFIX"
export PIP_CACHE_DIR PYINSTALLER_CONFIG_DIR PYTHONPYCACHEPREFIX

# An expanded python.org framework does not run the installer's optional
# Keychain-to-certifi postinstall step. Use the macOS-managed CA bundle for
# authenticated build-time wheel downloads; certifi is bundled for runtime.
BUILD_CA_BUNDLE="${PIP_CERT:-/etc/ssl/cert.pem}"
[[ -f "$BUILD_CA_BUNDLE" ]] || fail "build CA bundle is missing: $BUILD_CA_BUNDLE"
export PIP_CERT="$BUILD_CA_BUNDLE" SSL_CERT_FILE="$BUILD_CA_BUNDLE"

cleanup() {
    if [[ "${KEEP_BUILD_WORK:-0}" != "1" ]]; then
        /bin/rm -rf "$WORK_ROOT"
    else
        echo "Preserved backend build files: $WORK_ROOT"
    fi
}
trap cleanup EXIT

echo "Creating isolated PSF Python build environment in $VENV"
"$PYTHON_BIN" -m venv "$VENV"
"$VENV/bin/python" -m pip install --disable-pip-version-check --no-input \
    --upgrade pip==26.1.2 setuptools==83.0.0 wheel==0.47.0
"$VENV/bin/python" -m pip install --disable-pip-version-check --no-input \
    --only-binary=:all: -r "$SCRIPT_DIR/requirements-backend-arm64.txt"
"$VENV/bin/python" -m pip install --disable-pip-version-check --no-input \
    --only-binary=:all: --no-deps -r "$SCRIPT_DIR/requirements-mlx-whisper-no-deps.txt"
"$VENV/bin/python" -m pip install --disable-pip-version-check --no-input \
    --only-binary=:all: -r "$SCRIPT_DIR/requirements-build.txt"

PIP_CHECK_OUTPUT="$WORK_ROOT/pip-check.txt"
set +e
"$VENV/bin/python" -m pip check >"$PIP_CHECK_OUTPUT" 2>&1
PIP_CHECK_STATUS=$?
set -e
if [[ "$PIP_CHECK_STATUS" -ne 0 ]]; then
    UNEXPECTED_CHECKS="$(grep -Ev '^(mlx-whisper|mlx-whisper) .* (has requirement|requires) torch.*not installed\.?$|^$' "$PIP_CHECK_OUTPUT" || true)"
    [[ -z "$UNEXPECTED_CHECKS" ]] || fail "isolated dependency check failed: $UNEXPECTED_CHECKS"
fi

"$VENV/bin/python" "$SCRIPT_DIR/verify_torch_exclusion.py"
NUMBA_THREADING_LAYER=workqueue "$VENV/bin/python" "$SCRIPT_DIR/verify_runtime_environment.py"

echo "Running backend unit tests inside the isolated packaging environment"
(
    cd "$REPOSITORY_ROOT"
    NUMBA_THREADING_LAYER=workqueue "$VENV/bin/python" -W error -m unittest discover -s tests -v
)

export MACOSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET"
export PYTHONHASHSEED=0
export SOURCE_DATE_EPOCH
"$VENV/bin/python" -m PyInstaller \
    --noconfirm \
    --clean \
    --distpath "$DIST_ROOT" \
    --workpath "$PYINSTALLER_WORK" \
    "$SCRIPT_DIR/latticescribe_backend.spec"

[[ -x "$STAGED_OUTPUT/latticescribe_backend" ]] || fail "PyInstaller did not produce $STAGED_OUTPUT/latticescribe_backend"
"$VENV/bin/python" "$SCRIPT_DIR/verify_backend_bundle.py" \
    --architecture arm64 \
    --deployment-target "$DEPLOYMENT_TARGET" \
    "$STAGED_OUTPUT"
MACHO_COUNT="$(find "$STAGED_OUTPUT" -type f -exec file -b {} \; | grep -c 'Mach-O' || true)"

mkdir -p "$(dirname "$OUTPUT_DIR")" "$REPORT_OUTPUT" "$LICENSE_OUTPUT"
TEMP_OUTPUT="${OUTPUT_DIR}.new.$$"
/bin/rm -rf "$TEMP_OUTPUT"
/usr/bin/ditto "$STAGED_OUTPUT" "$TEMP_OUTPUT"
/bin/rm -rf "$OUTPUT_DIR"
mv "$TEMP_OUTPUT" "$OUTPUT_DIR"

WARNINGS_FILE="$PYINSTALLER_WORK/latticescribe_backend/warn-latticescribe_backend.txt"
if [[ -f "$WARNINGS_FILE" ]]; then
    /usr/bin/ditto "$WARNINGS_FILE" "$REPORT_OUTPUT/backend-pyinstaller-warnings.txt"
fi
"$VENV/bin/python" -m pip freeze >"$REPORT_OUTPUT/backend-requirements-resolved.txt"
"$VENV/bin/python" "$SCRIPT_DIR/collect_python_licenses.py" "$LICENSE_OUTPUT"

echo "Backend packaging complete."
echo "  output: $OUTPUT_DIR"
echo "  executable: $OUTPUT_DIR/latticescribe_backend"
echo "  architecture: arm64"
echo "  deployment target: macOS $DEPLOYMENT_TARGET (limited by MLX 0.31.2 wheels)"
echo "  Mach-O files: $MACHO_COUNT"
echo "  size: $(du -sh "$OUTPUT_DIR" | awk '{print $1}')"
echo "  SHA-256: $(shasum -a 256 "$OUTPUT_DIR/latticescribe_backend" | awk '{print $1}')"
echo "Run $SCRIPT_DIR/smoke_backend.sh after the frontend and FFmpeg outputs exist."
