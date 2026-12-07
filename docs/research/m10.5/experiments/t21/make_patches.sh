#!/usr/bin/env bash
# M10.5-T21: split a worktree holding the whole 4.8 kit (uncommitted, on m10.5's base) into the five ordered patches.
# Usage: make_patches.sh <kit worktree> <out dir>
set -euo pipefail
KIT="$1"; OUT="$2"
cd "${KIT}"
git add -N native/.cargo/config.toml tools/import tests/unit/test_seamless_lods.gd tests/unit/test_seamless_lods.gd.uid  # new files show in the diff
d() { git diff --binary -- "$@"; }
d bin native project.godot src > "${OUT}/t21-1-code.patch"
d tests/fixtures tests/unit/test_core_state.gd > "${OUT}/t21-2-fixtures.patch"
d tools/procgen tools/import tests/unit/test_mesh_assets.gd tests/unit/test_seamless_lods.gd tests/unit/test_seamless_lods.gd.uid \
    tests/integration/test_menu_compact.gd \
    > "${OUT}/t21-3-generators-tests.patch"
d scripts .github > "${OUT}/t21-4-scripts-ci.patch"
d CLAUDE.md docs/architecture.md docs/third-party.md docs/research-notes.md > "${OUT}/t21-5-docs.patch"
# Every changed file must be in exactly one patch.
all=$(git diff --name-only | sort)
got=$(cat "${OUT}"/t21-[1-5]-*.patch | sed -n 's|^diff --git a/\(.*\) b/.*|\1|p' | sort)
[[ "${all}" == "${got}" ]] || { echo "files outside the patches:"; comm -3 <(echo "${all}") <(echo "${got}"); exit 1; }
wc -l "${OUT}"/t21-[1-5]-*.patch
