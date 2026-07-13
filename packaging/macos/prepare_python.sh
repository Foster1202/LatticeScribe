#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPOSITORY_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
VERSION="3.12.10"
PACKAGE_NAME="python-$VERSION-macos11.pkg"
SOURCE_URL="https://www.python.org/ftp/python/$VERSION/$PACKAGE_NAME"
SIGSTORE_URL="$SOURCE_URL.sigstore"
EXPECTED_SHA256="8373e58da4ea146b3eb1c1f9834f19a319440b6b679b06050b1f9ee3237aa8e4"
CACHE_DIR="${PYTHON_DOWNLOAD_DIR:-$REPOSITORY_ROOT/build/macos/downloads}"
PACKAGE="${PYTHON_INSTALLER_PACKAGE:-$CACHE_DIR/$PACKAGE_NAME}"
SIGSTORE="$PACKAGE.sigstore"
OUTPUT_ROOT="${PYTHON_FRAMEWORK_ROOT:-$REPOSITORY_ROOT/build/macos/python}"
PYTHON_BIN="$OUTPUT_ROOT/Python.framework/Versions/3.12/bin/python3.12"

fail() { echo "error: $*" >&2; exit 1; }
for tool in curl shasum pkgutil ditto; do command -v "$tool" >/dev/null || fail "required tool is missing: $tool"; done
[[ "$(uname -s)" == "Darwin" && "$(uname -m)" == "arm64" ]] || fail "the release Python framework must be prepared on arm64 macOS"

mkdir -p "$CACHE_DIR" "$(dirname "$OUTPUT_ROOT")"
if [[ ! -f "$PACKAGE" ]]; then
    [[ -z "${PYTHON_INSTALLER_PACKAGE:-}" ]] || fail "configured Python installer is missing: $PACKAGE"
    TEMP_PACKAGE="$PACKAGE.download.$$"
    /usr/bin/curl --fail --location --proto '=https' --tlsv1.2 --retry 3 --output "$TEMP_PACKAGE" "$SOURCE_URL"
    mv "$TEMP_PACKAGE" "$PACKAGE"
fi
if [[ ! -f "$SIGSTORE" && -z "${PYTHON_INSTALLER_PACKAGE:-}" ]]; then
    /usr/bin/curl --fail --location --proto '=https' --tlsv1.2 --retry 3 --output "$SIGSTORE" "$SIGSTORE_URL"
fi

ACTUAL_SHA256="$(/usr/bin/shasum -a 256 "$PACKAGE" | awk '{print $1}')"
[[ "$ACTUAL_SHA256" == "$EXPECTED_SHA256" ]] || fail "Python installer checksum mismatch: $ACTUAL_SHA256"
if [[ -f "$SIGSTORE" ]]; then
    BUNDLE_SHA="$(/usr/bin/python3 - "$SIGSTORE" <<'PY'
import base64, json, pathlib, sys
bundle = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
print(base64.b64decode(bundle["messageSignature"]["messageDigest"]["digest"]).hex())
PY
)"
    [[ "$BUNDLE_SHA" == "$EXPECTED_SHA256" ]] || fail "Python Sigstore bundle records a different digest: $BUNDLE_SHA"
fi
SIGNATURE="$(/usr/sbin/pkgutil --check-signature "$PACKAGE")"
[[ "$SIGNATURE" == *'Developer ID Installer: Python Software Foundation (BMM5U3QVKW)'* ]] || fail "Python installer is not signed by the expected PSF identity"
[[ "$SIGNATURE" == *'Notarization: trusted by the Apple notary service'* ]] || fail "Python installer notarization is not trusted"

WORK_ROOT="$(mktemp -d "$REPOSITORY_ROOT/build/macos/python-prepare.XXXXXX")"
cleanup() { /bin/rm -rf "$WORK_ROOT"; }
trap cleanup EXIT
/usr/sbin/pkgutil --expand-full "$PACKAGE" "$WORK_ROOT/expanded"
PAYLOAD="$WORK_ROOT/expanded/Python_Framework.pkg/Payload"
[[ -x "$PAYLOAD/Versions/3.12/bin/python3.12" ]] || fail "verified installer lacks the Python framework payload"
mkdir -p "$WORK_ROOT/staged/Python.framework"
/usr/bin/ditto "$PAYLOAD" "$WORK_ROOT/staged/Python.framework"
/usr/bin/codesign --verify --strict --verbose=2 "$WORK_ROOT/staged/Python.framework/Versions/3.12/Python"

AUDIT="$(DYLD_FRAMEWORK_PATH="$WORK_ROOT/staged" PYTHONDONTWRITEBYTECODE=1 \
    "$WORK_ROOT/staged/Python.framework/Versions/3.12/bin/python3.12" - <<'PY'
import platform, ssl, sys, sysconfig
print(platform.python_version())
print(platform.machine())
print(sysconfig.get_config_var("PYTHONFRAMEWORK") or "")
print(ssl.OPENSSL_VERSION)
PY
)"
[[ "$(printf '%s\n' "$AUDIT" | sed -n '1p')" == "$VERSION" ]] || fail "unexpected expanded Python version"
[[ "$(printf '%s\n' "$AUDIT" | sed -n '2p')" == "arm64" ]] || fail "expanded Python did not run as arm64"
[[ "$(printf '%s\n' "$AUDIT" | sed -n '3p')" == "Python" ]] || fail "expanded runtime is not a framework build"

TEMP_OUTPUT="$OUTPUT_ROOT.new.$$"
/bin/rm -rf "$TEMP_OUTPUT"
/usr/bin/ditto "$WORK_ROOT/staged" "$TEMP_OUTPUT"
/bin/rm -rf "$OUTPUT_ROOT"
mv "$TEMP_OUTPUT" "$OUTPUT_ROOT"

# The official package is installed at /Library in normal use. Rewrite only
# the repository-local build launchers so PyInstaller resolves this verified
# extracted shared library rather than an older system framework.
ORIGINAL_LIBRARY="/Library/Frameworks/Python.framework/Versions/3.12/Python"
LOCAL_LIBRARY="$OUTPUT_ROOT/Python.framework/Versions/3.12/Python"
for launcher in \
    "$OUTPUT_ROOT/Python.framework/Versions/3.12/bin/python3.12" \
    "$OUTPUT_ROOT/Python.framework/Versions/3.12/Resources/Python.app/Contents/MacOS/Python"; do
    /usr/bin/install_name_tool -change "$ORIGINAL_LIBRARY" "$LOCAL_LIBRARY" "$launcher"
    /usr/bin/codesign --force --sign - --timestamp=none "$launcher"
done
/usr/bin/otool -L "$PYTHON_BIN" | /usr/bin/grep -F "$LOCAL_LIBRARY" >/dev/null || fail "repository-local Python launcher still resolves /Library"
PYTHONDONTWRITEBYTECODE=1 "$PYTHON_BIN" -c 'import platform, ssl; assert platform.python_version() == "3.12.10"; print(ssl.OPENSSL_VERSION)' >/dev/null

echo "Python packaging runtime prepared."
echo "  version: $VERSION"
echo "  output: $PYTHON_BIN"
echo "  installer SHA-256: $EXPECTED_SHA256"
echo "  signature: Python Software Foundation Developer ID Installer; notarization trusted"
echo "  architecture used: arm64 (official framework also contains x86_64)"
echo "  OpenSSL: $(printf '%s\n' "$AUDIT" | sed -n '4p')"
