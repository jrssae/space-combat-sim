#!/usr/bin/env bash
# Stops a release whose tag and game disagree (M9-T17, AC14): the tag must be "v" plus application/config/version.
# Prints the version. Usage: check_release_tag.sh <tag> [project.godot]
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib_release.sh"
(( $# == 1 || $# == 2 )) || { echo "usage: check_release_tag.sh <tag> [project.godot]" >&2; exit 2; }
version="$(project_version "${@:2}")"
if [[ "$1" != "v${version}" ]]; then
    echo "check_release_tag.sh: tag $1 does not match application/config/version; expected v${version}" >&2
    exit 1
fi
echo "${version}"
