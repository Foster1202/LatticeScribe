#!/bin/bash
set -euo pipefail

TARGET="${1:-}"
PROFILE="${MACOS_NOTARY_PROFILE:-${NOTARY_KEYCHAIN_PROFILE:-${NOTARY_PROFILE:-}}}"
fail() { echo "error: $*" >&2; exit 1; }
[[ -e "$TARGET" ]] || fail "usage: $0 /path/to/LatticeScribe.app-or-dmg"
command -v xcrun >/dev/null || fail "xcrun is required"

SUBMISSION="$TARGET"
TEMP_ZIP=""
cleanup() { [[ -z "$TEMP_ZIP" ]] || /bin/rm -f "$TEMP_ZIP"; }
trap cleanup EXIT
if [[ "$TARGET" == *.app ]]; then
    TEMP_ZIP="$(mktemp "${TMPDIR:-/tmp}/LatticeScribe-notary.XXXXXX.zip")"
    /usr/bin/ditto -c -k --keepParent "$TARGET" "$TEMP_ZIP"
    SUBMISSION="$TEMP_ZIP"
fi

AUTH=()
if [[ -n "$PROFILE" ]]; then
    AUTH=(--keychain-profile "$PROFILE")
elif [[ -n "${NOTARY_API_KEY_PATH:-}" && -n "${NOTARY_API_KEY_ID:-}" && -n "${NOTARY_API_ISSUER_ID:-}" ]]; then
    AUTH=(--key "$NOTARY_API_KEY_PATH" --key-id "$NOTARY_API_KEY_ID" --issuer "$NOTARY_API_ISSUER_ID")
elif [[ -n "${NOTARY_APPLE_ID:-}" && -n "${NOTARY_TEAM_ID:-}" && -n "${NOTARY_PASSWORD:-}" ]]; then
    AUTH=(--apple-id "$NOTARY_APPLE_ID" --team-id "$NOTARY_TEAM_ID" --password "$NOTARY_PASSWORD")
else
    fail "configure MACOS_NOTARY_PROFILE/NOTARY_KEYCHAIN_PROFILE/NOTARY_PROFILE, API-key variables, or Apple-ID variables"
fi

/usr/bin/xcrun notarytool submit "$SUBMISSION" "${AUTH[@]}" --wait
/usr/bin/xcrun stapler staple "$TARGET"
/usr/bin/xcrun stapler validate "$TARGET"
echo "Notarization accepted and ticket stapled: $TARGET"
