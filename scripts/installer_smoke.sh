#!/usr/bin/env bash
# Installs the Windows installer as a player would, silently, and checks: the installed game passes release_smoke.sh; each
# shortcut is there when ticked and gone when not, also one an earlier install made; an install over it removes a file the
# older version had and keeps a file of the player's own; removal takes the program folder and the shortcuts and leaves the
# saves (user://). Usage: installer_smoke.sh <setup.exe>
# Windows (Git Bash) as it is. On Linux with WINEPREFIX set it runs under Wine, a local trial that says nothing about real
# Windows; keep the prefix out of Godot's sight (a .gdignore above it), since it links to every drive of the machine.
# It removes the game at the end, so it refuses a machine that already has it installed.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT}/scripts/lib_platform.sh"
(( $# == 1 )) && [[ -f "$1" ]] || { echo "usage: installer_smoke.sh <setup.exe>" >&2; exit 2; }
SETUP="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
TITLE="B5 Space Combat Sim"
mkdir -p "${ROOT}/reports/tmp"
work="$(mktemp -d "${ROOT}/reports/tmp/installer_smoke.XXXXXX")"
die() { echo "installer_smoke.sh: $*" >&2; exit 1; }

if is_windows; then
    roaming="$(cygpath -u "${APPDATA}")"
    local_data="$(cygpath -u "${LOCALAPPDATA}")"
    desktop="$(cygpath -u "$(cygpath -D)")"
    win_path() { cygpath -w "$1"; }
    run_exe() { local exe="$1"; shift; MSYS2_ARG_CONV_EXCL='*' timeout 1800 "${exe}" "$@"; }
else
    [[ -n "${WINEPREFIX:-}" ]] || die "not Windows: set WINEPREFIX to try it under Wine"
    profile="${WINEPREFIX}/drive_c/users/${USER}"
    roaming="${profile}/AppData/Roaming"
    local_data="${profile}/AppData/Local"
    desktop="${profile}/Desktop"
    win_path() { local p="Z:$1"; echo "${p//\//\\}"; }
    run_exe() { local exe="$1"; shift; timeout 1800 wine "$(win_path "${exe}")" "$@"; }
fi
app="${local_data}/Programs/${TITLE}"
menu="${roaming}/Microsoft/Windows/Start Menu/Programs/${TITLE}.lnk"
shortcut="${desktop}/${TITLE}.lnk"
saves="${roaming}/Godot/app_userdata/space-combat-sim"
marker="${saves}/installer_smoke_save.txt"
[[ ! -e "${app}" ]] || die "${app} is already there; this run would remove it"

# silent <name> <exe> [switches]: runs an installer or uninstaller with no window; its log is kept when it fails.
silent() {
    local what="$1" exe="$2" log="${work}/$1.log" start="${SECONDS}" code=0
    shift 2
    run_exe "${exe}" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART "/LOG=$(win_path "${log}")" "$@" || code=$?
    (( code == 0 )) || { tail -20 "${log}" >&2 || true; die "${what} failed with exit ${code}"; }
    echo "installer_smoke.sh: ${what}: exit 0 ($((SECONDS - start)) s)"
}

installed_files_are_there() {
    local f
    while IFS= read -r f; do
        [[ -z "${f}" || -s "${app}/${f}" ]] || die "$1: ${app}/${f} is missing"
    done < <(tr -d '\r' < "${ROOT}/packaging/windows/installed-files.txt")
}

# shortcuts_are <what> <Start menu: yes|no> <desktop: yes|no>
shortcuts_are() {
    local got_menu=no got_desktop=no
    [[ ! -e "${menu}" ]] || got_menu=yes
    [[ ! -e "${shortcut}" ]] || got_desktop=yes
    [[ "${got_menu} ${got_desktop}" == "$2 $3" ]] \
        || die "$1: Start menu shortcut ${got_menu}, desktop shortcut ${got_desktop}; expected $2 and $3"
}

mkdir -p "${saves}"
echo "a player's save" > "${marker}"

silent install "${SETUP}"
installed_files_are_there "install"
shortcuts_are "install" yes no

# The console wrapper, since the game exe prints nothing to a pipe; under Wine it is the other way around.
if is_windows; then
    "${ROOT}/scripts/release_smoke.sh" "${app}/B5-Space-Combat-Sim.console.exe"
else
    launcher="${work}/launcher.sh"
    printf '#!/usr/bin/env bash\nexec wine %q "$@"\n' "$(win_path "${app}/B5-Space-Combat-Sim.exe")" > "${launcher}"
    chmod +x "${launcher}"
    "${ROOT}/scripts/release_smoke.sh" "${launcher}"
fi

# Stands for an older version that shipped a file this one does not: the file and its line in the installed list.
echo "old" > "${app}/old_version_only.dll"
echo "old_version_only.dll" >> "${app}/installed-files.txt"
echo "mine" > "${app}/players_own_file.txt"
silent install-over "${SETUP}" /TASKS=desktopicon
installed_files_are_there "install over"
[[ ! -e "${app}/old_version_only.dll" ]] || die "install over: the old version's file is still there"
[[ -f "${app}/players_own_file.txt" ]] || die "install over: the player's own file is gone"
shortcuts_are "install over, desktop only" no yes
rm -f "${app}/players_own_file.txt"
silent install-again "${SETUP}" /TASKS=startmenuicon,desktopicon
shortcuts_are "install again, both" yes yes

silent remove "${app}/unins000.exe"
# The uninstaller runs from a copy of itself, which may still be deleting the last of it.
for _ in $(seq 1 60); do
    [[ -e "${app}" ]] || break
    sleep 1
done
[[ ! -e "${app}" ]] || die "removal: ${app} is still there: $(ls "${app}" | head -5 | tr '\n' ' ')"
shortcuts_are "removal" no no
[[ -f "${marker}" ]] || die "removal: the saves folder lost ${marker}"
rm -f "${marker}"
rm -rf "${work}"
echo "installer_smoke.sh: ok (installed, smoked, installed over, removed; saves kept)"
