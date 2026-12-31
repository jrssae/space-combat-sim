#!/usr/bin/env bash
# Turns the exported macOS app into the download a Mac accepts without a warning (M9-T28, Q13): signs the native library and the
# app with the maintainer's Developer ID under the hardened runtime, packs them in a DMG with an Applications link, signs the
# DMG, notarizes it with Apple, staples the ticket and checks the result the way Gatekeeper will. Runs on the maintainer's Mac only.
# Usage: sign_macos.sh <app bundle> <output .dmg>
# Environment:
#   SCS_SIGN_IDENTITY   the SHA-1 hash of the signing identity (default: the newest valid "Developer ID Application" one;
#                       several share one name, so the hash is the only unambiguous choice)
#   SCS_NOTARY_PROFILE  the notarytool keychain profile holding the App Store Connect API key (default: scs-notary)
# Exit codes: 0 signed, notarized, stapled and verified; 1 failure; 2 usage; 3 the signed DMG is written but not notarized,
# because the keychain profile does not exist yet (the command that creates it is printed); 4 nothing signed, because the
# keychain has not let codesign use the signing key (macOS asks once, in a dialog only the maintainer can answer).
# Credentials stay in the keychain: no key, password or token is read, printed or written here.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_platform.sh"
source "${ROOT}/scripts/lib_release.sh"
EXIT_NOT_NOTARIZED=3
EXIT_KEY_LOCKED=4
PROFILE="${SCS_NOTARY_PROFILE:-scs-notary}"

is_macos || { echo "sign_macos.sh: macOS only" >&2; exit 1; }
(( $# == 2 )) || { echo "usage: sign_macos.sh <app> <output .dmg>" >&2; exit 2; }
APP="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
DMG="$2"
[[ -d "${APP}/Contents/MacOS" ]] || { echo "sign_macos.sh: ${APP} is not an app bundle" >&2; exit 1; }
mkdir -p "$(dirname "${DMG}")"
DMG="$(cd "$(dirname "${DMG}")" && pwd)/$(basename "${DMG}")"

# The newest valid Developer ID Application identity, by its certificate's start date, so a renewed certificate is picked up
# without editing this script.
newest_developer_id() {
    local hash start best="" best_start=0
    while read -r hash; do
        start="$(security find-certificate -a -Z -p -c "Developer ID Application" \
            | awk -v h="${hash}" '/^SHA-1 hash:/ { take = ($3 == h) } take' \
            | openssl x509 -noout -startdate 2> /dev/null | cut -d= -f2 || true)"
        [[ -n "${start}" ]] || continue
        start="$(date -d "${start}" +%s)"
        if (( start > best_start )); then best="${hash}"; best_start="${start}"; fi
    done < <(security find-identity -v -p codesigning | awk '/"Developer ID Application: / { print $2 }')
    [[ -n "${best}" ]] || return 1
    echo "${best}"
}

IDENTITY="${SCS_SIGN_IDENTITY:-}"
if [[ -z "${IDENTITY}" ]]; then
    IDENTITY="$(newest_developer_id)" || { echo "sign_macos.sh: no valid Developer ID Application identity in the keychain" >&2; exit 1; }
fi
echo "sign_macos.sh: signing with $(security find-identity -v -p codesigning | awk -v h="${IDENTITY}" '$2 == h { $1 = ""; $2 = ""; sub(/^ +/, ""); print }') (${IDENTITY})"

sign() { codesign --force --options runtime --timestamp --sign "${IDENTITY}" "$@"; }

stage="$(mktemp -d "${TMPDIR:-/tmp}/scs_dmg.XXXXXX")"
trap 'rm -rf "${stage}"' EXIT

# Until the maintainer allows it, codesign waits on a keychain dialog with no timeout; a throwaway signature finds that out
# in a minute and a half instead of hanging the build.
cp /usr/bin/true "${stage}/probe"
if ! timeout 90 codesign --force --timestamp --sign "${IDENTITY}" "${stage}/probe" > /dev/null 2>&1; then
    echo "sign_macos.sh: codesign could not use the signing key within 90 s. macOS is most likely showing the dialog" >&2
    echo "  \"codesign wants to access key ... in your keychain\": enter the login password, choose Always Allow, and run this again." >&2
    exit "${EXIT_KEY_LOCKED}"
fi

start="${SECONDS}"
# Inside out: every nested library first, then the bundle, whose seal covers them.
while IFS= read -r -d '' lib; do
    sign "${lib}"
done < <(find "${APP}/Contents/Frameworks" -name "*.dylib" -print0 2> /dev/null)
sign "${APP}"
codesign --verify --strict --deep --verbose=2 "${APP}"
echo "sign_macos.sh: app signed in $((SECONDS - start)) s"

# The DMG: the app beside a link to /Applications, so a player drags one onto the other.
version="$(project_version "${ROOT}/project.godot")"
mkdir -p "${stage}/dmg"
scs_clone_tree "${APP}" "${stage}/dmg/$(basename "${APP}")"
ln -s /Applications "${stage}/dmg/Applications"
# The mounted volume shows the app's icon: the file, and the folder's "has a custom icon" flag. A DMG without it is still good.
if ! { cp "${APP}/Contents/Resources/icon.icns" "${stage}/dmg/.VolumeIcon.icns" && xcrun SetFile -a C "${stage}/dmg"; }; then
    echo "sign_macos.sh: no volume icon on the DMG (it needs the app's icon.icns and Xcode's SetFile)" >&2
fi
rm -f "${DMG}"
start="${SECONDS}"
hdiutil create -quiet -volname "B5 Space Combat Sim" -srcfolder "${stage}/dmg" -fs HFS+ -format ULFO "${DMG}"
sign "${DMG}"
codesign --verify --strict --verbose=2 "${DMG}"
echo "sign_macos.sh: ${DMG#"${ROOT}"/}: $(du -h "${DMG}" | cut -f1) in $((SECONDS - start)) s"

if ! xcrun notarytool history --keychain-profile "${PROFILE}" > /dev/null 2>&1; then
    cat >&2 << EOF
sign_macos.sh: the DMG is signed but NOT notarized: there is no notarytool keychain profile "${PROFILE}".
Create it once (the key file stays where it is; notarytool keeps the credentials in the login keychain):
  xcrun notarytool store-credentials ${PROFILE} --key KEY_FILE --key-id KEY_ID --issuer ISSUER_ID
(one line in any shell, fish too: KEY_FILE is the path to AuthKey_KEY_ID.p8, ISSUER_ID the UUID above the key list in
App Store Connect > Users and Access > Integrations)
then run this script again.
EOF
    exit "${EXIT_NOT_NOTARIZED}"
fi

start="${SECONDS}"
result="$(xcrun notarytool submit "${DMG}" --keychain-profile "${PROFILE}" --wait --output-format json)" || true
status="$(sed -n 's/.*"status" *: *"\([^"]*\)".*/\1/p' <<< "${result}")"
id="$(sed -n 's/.*"id" *: *"\([^"]*\)".*/\1/p' <<< "${result}")"
echo "sign_macos.sh: notarization ${status:-failed} (submission ${id:-none}) in $((SECONDS - start)) s"
if [[ "${status}" != Accepted ]]; then
    [[ -n "${id}" ]] && xcrun notarytool log "${id}" --keychain-profile "${PROFILE}" >&2
    exit 1
fi
xcrun stapler staple "${DMG}"
xcrun stapler validate "${DMG}"
spctl --assess --type open --context context:primary-signature -v "${DMG}"
# The app as a player gets it: mounted from the stapled DMG.
mnt="${stage}/mnt"
mkdir -p "${mnt}"
hdiutil attach -readonly -nobrowse -quiet -mountpoint "${mnt}" "${DMG}"
spctl_code=0
spctl -a -vv "${mnt}/$(basename "${APP}")" || spctl_code=$?
unmount_dmg "${mnt}"
(( spctl_code == 0 )) || exit 1
echo "sign_macos.sh: ok: signed, notarized, stapled and accepted by Gatekeeper"
