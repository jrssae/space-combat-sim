#!/usr/bin/env bash
# Adds the signed macOS DMG to a tag's draft GitHub release (M9-T29, AC22). CI holds no signing credentials, so release.yml leaves
# macOS out and the maintainer's Mac adds it: this checks that the tag's application/config/version is the tag's number and that
# the checkout's code is the tag's (docs and Markdown may differ, as CI's path filter allows), builds the DMG with
# build_release.sh (signed, notarized, stapled, smoked) unless --reuse, checks it the way Gatekeeper will, uploads it and adds
# its line to the release's SHA256SUMS. Run it after release.yml has made the draft: a re-run of release.yml writes SHA256SUMS
# again without the DMG's line.
# Usage: release_macos.sh <tag> [--reuse]   (--reuse uploads build/macos/'s DMG as it is: the maintainer vouches it was built from
# the tag's code, which the checkout then need not match; the version, signature and Gatekeeper checks still run)
# Exit codes: 0 uploaded and verified; 1 failure; 2 usage; build_release.sh's 3 and 4 pass through.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_platform.sh"
source "${ROOT}/scripts/lib_release.sh"
cd "${ROOT}"

usage() { echo "usage: release_macos.sh <tag> [--reuse]" >&2; exit 2; }
fail() { echo "release_macos.sh: $*" >&2; exit 1; }
TAG=""
REUSE=0
for arg in "$@"; do
    case "${arg}" in
        --reuse) REUSE=1 ;;
        -*) usage ;;
        *) [[ -z "${TAG}" ]] || usage; TAG="${arg}" ;;
    esac
done
[[ -n "${TAG}" ]] || usage
is_macos || fail "macOS only"
command -v gh > /dev/null || fail "needs the GitHub CLI (brew install gh)"

# The tag as GitHub has it, so a stale or moved local tag cannot pass.
remote="$(git ls-remote origin "refs/tags/${TAG}^{}" "refs/tags/${TAG}" | awk 'END { print $1 }')"
[[ -n "${remote}" ]] || fail "origin has no tag ${TAG}"
git fetch -q --force origin "refs/tags/${TAG}:refs/tags/${TAG}"
[[ "$(git rev-parse "${TAG}^{commit}")" == "${remote}" ]] || fail "the local tag ${TAG} does not match origin's"

version_file="$(mktemp "${TMPDIR:-/tmp}/scs_version.XXXXXX")"
work="$(mktemp -d "${TMPDIR:-/tmp}/scs_release.XXXXXX")"
trap 'rm -rf "${version_file}" "${work}"' EXIT
git show "${TAG}:project.godot" > "${version_file}"
VERSION="$(project_version "${version_file}")"
[[ "${TAG}" == "v${VERSION}" ]] || fail "tag ${TAG} but its project.godot says version ${VERSION}"

# The build packs the working tree, so it must be the tag's code.
if (( ! REUSE )); then
    code=(-- . ':(exclude)docs/**' ':(exclude)*.md')
    git diff --quiet "${TAG}" "${code[@]}" || fail "the checkout's code differs from ${TAG}: git diff ${TAG} -- . ':!docs' ':!*.md'"
    [[ -z "$(git status --porcelain --untracked-files=normal "${code[@]}")" ]] || fail "untracked or changed files in the checkout"
fi

[[ "$(gh release view "${TAG}" --json isDraft -q .isDraft)" == true ]] || fail "${TAG} has no draft release (release.yml makes it)"

DMG="${ROOT}/build/macos/B5-Space-Combat-Sim-${VERSION}-macos-arm64.dmg"
NAME="$(basename "${DMG}")"
if (( ! REUSE )); then
    "${ROOT}/scripts/build_release.sh"
fi
[[ -s "${DMG}" ]] || fail "no ${DMG#"${ROOT}"/}"

# The checks a player's Mac makes, and the version inside, before anything leaves this machine.
codesign --verify --strict "${DMG}"
xcrun stapler validate -q "${DMG}"
spctl --assess --type open --context context:primary-signature "${DMG}"
mnt="${work}/mnt"
mkdir -p "${mnt}"
hdiutil attach -readonly -nobrowse -quiet -mountpoint "${mnt}" "${DMG}"
app="${mnt}/B5 Space Combat Sim.app"
app_version="$(plutil -extract CFBundleShortVersionString raw "${app}/Contents/Info.plist" 2> /dev/null || true)"
spctl_code=0
spctl --assess "${app}" || spctl_code=$?
unmount_dmg "${mnt}"
[[ "${app_version}" == "${VERSION}" ]] || fail "the app in the DMG says version ${app_version:-none}, not ${VERSION}"
(( spctl_code == 0 )) || fail "Gatekeeper refuses the app in the DMG"
echo "release_macos.sh: ${NAME} ok: signed, stapled, accepted by Gatekeeper, version ${VERSION}"

# The DMG first, then the checksum that names it, so SHA256SUMS never lists a file the release lacks.
sum="$(sha256sum "${DMG}" | cut -d' ' -f1)"
gh release download "${TAG}" -p SHA256SUMS -D "${work}"
{ grep -v "  ${NAME}\$" "${work}/SHA256SUMS" || true; echo "${sum}  ${NAME}"; } > "${work}/SHA256SUMS.new"
mv "${work}/SHA256SUMS.new" "${work}/SHA256SUMS"
gh release upload "${TAG}" "${DMG}" --clobber
gh release upload "${TAG}" "${work}/SHA256SUMS" --clobber

# What GitHub now serves.
served="$(gh release view "${TAG}" --json assets -q ".assets[] | select(.name == \"${NAME}\") | .digest")"
[[ "${served}" == "sha256:${sum}" ]] || fail "the uploaded DMG's digest is ${served:-missing}, not sha256:${sum}"
rm -f "${work}/SHA256SUMS"
gh release download "${TAG}" -p SHA256SUMS -D "${work}"
grep -qx "${sum}  ${NAME}" "${work}/SHA256SUMS" || fail "the release's SHA256SUMS lacks the DMG's line"
echo "release_macos.sh: ${NAME} and its SHA256SUMS line are on the ${TAG} draft release"
cat "${work}/SHA256SUMS"
