#!/usr/bin/env bash
# Per-OS helpers shared by the scripts (sourced, never run; M9-T06): is this macOS or Git Bash on Windows, and which Python to use.
# The one `uname -s` test lives here, so a script never repeats it. This file must stay bash 3.2 syntax: on macOS it is the first
# thing a script runs, before it has moved to Homebrew's bash (scs_macos_env, last in this file).

# is_macos: true on macOS (Darwin).
is_macos() {
    [[ "$(uname -s)" == Darwin ]]
}

# is_windows: true under Git Bash / MSYS2 / Cygwin.
is_windows() {
    case "$(uname -s)" in
        MINGW* | MSYS* | CYGWIN*) return 0 ;;
        *) return 1 ;;
    esac
}

# find_python: prints the first Python that actually runs: the project's .venv (Windows layout, then Linux layout), then
# python3, then python. A candidate must execute, because Windows has a Microsoft Store stub named python3 that is on PATH
# but only opens the Store. Prints `python3` and returns 1 when none works, so the caller's own error still names it.
find_python() {
    local root candidate
    root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    for candidate in "${root}/.venv/Scripts/python.exe" "${root}/.venv/bin/python" python3 python; do
        if [[ "${candidate}" == */* ]]; then
            [[ -x "${candidate}" ]] || continue
        else
            command -v "${candidate}" > /dev/null 2>&1 || continue
        fi
        if "${candidate}" -c 'import sys' > /dev/null 2>&1; then
            echo "${candidate}"
            return 0
        fi
    done
    echo python3
    return 1
}

# unzip_member <zip> <dest dir> <member>: extracts one member flat into dest. Uses unzip where there is one (Linux; some Git
# Bash installs lack it), else Windows' own bsdtar (System32\tar.exe, which reads zips; the GNU tar first on PATH does not).
unzip_member() {
    local zip="$1" dest="$2" member="$3" bsdtar
    if command -v unzip > /dev/null 2>&1; then
        unzip -q -o -j "${zip}" "${member}" -d "${dest}"
        return
    fi
    bsdtar="$(cygpath -u "${SYSTEMROOT:-C:\Windows}")/System32/tar.exe"
    "${bsdtar}" -xf "$(cygpath -m "${zip}")" -C "$(cygpath -m "${dest}")" --strip-components="$(awk -F/ '{print NF-1}' <<< "${member}")" "${member}"
}

# zip_files <zip> <dir> <file>...: writes a zip of the named files (paths relative to dir, stored flat at the top). Uses zip where
# there is one, else Windows' bsdtar, which writes zips from the .zip suffix (-a); Git Bash on a stock install has no zip.
zip_files() {
    local zip="$1" dir="$2" bsdtar
    shift 2
    rm -f "${zip}"
    if command -v zip > /dev/null 2>&1; then
        (cd "${dir}" && zip -q -X "${zip}" "$@")
        return
    fi
    bsdtar="$(cygpath -u "${SYSTEMROOT:-C:\Windows}")/System32/tar.exe"
    "${bsdtar}" -a -cf "$(cygpath -m "${zip}")" -C "$(cygpath -m "${dir}")" "$@"
}

# godot_default_bin: the project-local editor that setup_godot.sh installs (godot.exe on Windows, the godot symlink elsewhere).
godot_default_bin() {
    local root
    root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    if is_windows; then echo "${root}/.tools/godot/godot.exe"; else echo "${root}/.tools/godot/godot"; fi
}

# export_godot4_bin: gdext's api-custom makes the Godot bindings from the engine binary, so every cargo build and test needs
# GODOT4_BIN. native/.cargo/config.toml names .tools/godot/godot, which is right on Linux and macOS but not on Windows
# (godot.exe), so the scripts that run cargo set it here: an existing GODOT4_BIN wins, then GODOT_BIN, then the editor
# setup_godot.sh installs. The path is resolved to the real binary (links and linked folders followed): gdext reruns its build
# script only when this string changes or the file it names is newer, so the stable .tools/godot/godot link would hide an
# engine bump, and two spellings of one path (/home and /var/home, a scratch copy's linked .tools) would rebuild for nothing.
# Windows gets a C:/ path, which cargo and the bindings' build script read. `readlink -f` is GNU's on Linux and Git Bash, and on
# macOS too: scs_macos_env, run when this file is sourced, has put GNU coreutils first, so call this only after sourcing it.
export_godot4_bin() {
    local bin="${GODOT4_BIN:-${GODOT_BIN:-$(godot_default_bin)}}"
    if [[ -e "${bin}" ]]; then bin="$(readlink -f "${bin}")"; fi
    if is_windows; then bin="$(cygpath -m "${bin}")"; fi
    export GODOT4_BIN="${bin}"
}

# brew_prefix <formula>: where Homebrew keeps the formula's files, or nothing when it is not installed. Looks in the two usual
# prefixes before asking `brew`, which takes a tenth of a second per call.
brew_prefix() {
    local dir
    for dir in "/opt/homebrew/opt/$1" "/usr/local/opt/$1"; do
        if [[ -d "${dir}" ]]; then echo "${dir}"; return 0; fi
    done
    if command -v brew > /dev/null 2>&1; then brew --prefix "$1" 2> /dev/null && return 0; fi
    return 1
}

# scs_macos_env <script> <its arguments>...: stock macOS has bash 3.2 and BSD tools, but the scripts use bash 4+ and GNU options
# (M9-T25, Q12). Moves a script to Homebrew's bash (re-executing it once), and puts Homebrew's GNU coreutils (cp, date, timeout,
# stat, sha256sum, nproc, ...) first on PATH, so every script line reads the same as on Linux. Asks for `brew install bash
# coreutils` when either is missing. No-op off macOS. Runs when this file is sourced, with the script's own $0 and arguments.
scs_macos_env() {
    is_macos || return 0
    local script="$1" prefix coreutils bash_dir
    shift
    [[ -f "${script}" ]] || return 0  # sourced from `bash -c` or a terminal: there is no script to move or to refuse
    prefix="$(brew_prefix bash || true)"
    bash_dir="${prefix}/bin"
    coreutils="$(brew_prefix coreutils || true)/libexec/gnubin"
    if [[ -z "${prefix}" || ! -d "${coreutils}" || ! -x "${bash_dir}/bash" ]]; then
        echo "${script}: on macOS the scripts need Homebrew's bash and GNU coreutils (macOS ships bash 3.2 and BSD tools). Run: brew install bash coreutils" >&2
        exit 1
    fi
    if [[ -z "${SCS_MACOS_ENV:-}" ]]; then
        export SCS_MACOS_ENV=1
        # Homebrew's own bin goes last: it only has to supply what macOS lacks (the `flock` formula), never override a tool.
        export PATH="${coreutils}:${bash_dir}:${PATH}:${prefix%/opt/bash}/bin"
    fi
    if [[ "${BASH_VERSINFO[0]}" -lt 4 ]]; then
        exec "${bash_dir}/bash" "${script}" "$@"
    fi
}
scs_macos_env "$0" "$@"

# scs_clone_tree <src> <dst>: copies a directory tree keeping links and times. Linux: GNU cp with a reflink where the filesystem
# has one; macOS: BSD cp -c, a clonefile copy on APFS that costs no space or time (the GNU cp here cannot clone).
scs_clone_tree() {
    if is_macos; then /bin/cp -cRp "$1" "$2"; else cp -a --reflink=auto "$1" "$2"; fi
}

# scs_load_average: the three load averages as "a b c" (Linux /proc/loadavg, else sysctl).
scs_load_average() {
    if [[ -r /proc/loadavg ]]; then
        cut -d' ' -f1-3 /proc/loadavg
    else
        sysctl -n vm.loadavg 2> /dev/null | tr -d '{}' | awk '{print $1, $2, $3}'
    fi
}

# scs_process_command <pid>: the command line of a process, empty when it does not exist (Linux /proc, else ps).
scs_process_command() {
    if [[ -r "/proc/$1/cmdline" ]]; then
        tr '\0' ' ' < "/proc/$1/cmdline" 2> /dev/null
    else
        ps -p "$1" -o command= 2> /dev/null
    fi
}
