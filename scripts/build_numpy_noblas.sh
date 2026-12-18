#!/usr/bin/env bash
# Builds NumPy without BLAS or LAPACK as a wheel, and with --install puts it into the Python the asset tools run on.
#
# Why: a NumPy wheel from PyPI carries OpenBLAS, which picks its kernels by CPU (Haswell, Zen, SkylakeX), so a matrix product
# gives other last bits on another machine, and the generators turn those bits into other meshes. Forcing a kernel set is not
# safe (OPENBLAS_CORETYPE segfaults on AMD Zen 4). Without BLAS, NumPy's matrix products and linalg are its own C loops and
# lapack_lite: the same bits on every x86-64 CPU (docs/architecture/assets.md section 9).
#
# The wheel is built in a pinned manylinux container (docker or podman), so CI and every developer machine compile NumPy with
# the same compiler; it is cached under .tools/wheels/ by NumPy version and Python tag. Linux x86-64 only: the generators never
# run on Windows or macOS (M9 D9.1).
#
# Usage: scripts/build_numpy_noblas.sh [--python <python>] [--install] [--print-wheel]
#   --python       the interpreter to build for (default: the one scripts/lib_platform.sh find_python picks)
#   --install      pip install the wheel into that interpreter (replacing any NumPy there)
#   --print-wheel  print the wheel's path (building it first if needed) and nothing else on stdout
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
source scripts/lib_platform.sh

# The one place the version lives; tools/numpy_check.py reads it from here.
NUMPY_VERSION="2.5.5"
IMAGE="quay.io/pypa/manylinux_2_28_x86_64@sha256:a68affc83eb85ea2d53c3ae9a72166148da53633b0a0e78b09b4ada08d958f5e"

py=""
install=0
print_only=0
while (( $# > 0 )); do
    case "$1" in
        --python) py="$2"; shift ;;
        --install) install=1 ;;
        --print-wheel) print_only=1 ;;
        *) echo "usage: scripts/build_numpy_noblas.sh [--python <python>] [--install] [--print-wheel]" >&2; exit 2 ;;
    esac
    shift
done
[[ -n "${py}" ]] || py="$(find_python)" || { echo "build_numpy_noblas.sh: no working Python found" >&2; exit 1; }

say() { if (( print_only == 0 )); then echo "build_numpy_noblas.sh: $*"; else echo "build_numpy_noblas.sh: $*" >&2; fi; }

if [[ "$(uname -s)" != "Linux" || "$(uname -m)" != "x86_64" ]]; then
    echo "build_numpy_noblas.sh: Linux x86-64 only (the asset tools run there)" >&2
    exit 1
fi

tag="$("${py}" -c 'import sys; print(f"cp{sys.version_info[0]}{sys.version_info[1]}")')"
dir=".tools/wheels/numpy-noblas-${NUMPY_VERSION}-${tag}"
wheel="$(ls "${dir}"/numpy-*.whl 2>/dev/null | head -1 || true)"

if [[ -z "${wheel}" ]]; then
    engine="$(command -v docker || command -v podman || true)"
    [[ -n "${engine}" ]] || { echo "build_numpy_noblas.sh: needs docker or podman to build the wheel" >&2; exit 1; }
    mkdir -p "${dir}"
    say "building NumPy ${NUMPY_VERSION} without BLAS for ${tag} in ${IMAGE%%@*} (a few minutes)..."
    # The container runs as the caller (docker: --user; podman: rootless already maps root to the caller), so the wheel is ours.
    user=()
    [[ "$(basename "${engine}")" == "docker" ]] && user=(--user "$(id -u):$(id -g)" -e HOME=/tmp)
    "${engine}" run --rm "${user[@]}" -v "${PWD}/${dir}:/out:Z" "${IMAGE}" \
        "/opt/python/${tag}-${tag}/bin/python" -m pip wheel --no-deps --no-binary numpy "numpy==${NUMPY_VERSION}" -w /out \
        -Csetup-args=-Dblas=none -Csetup-args=-Dlapack=none -Csetup-args=-Dallow-noblas=true >&2
    wheel="$(ls "${dir}"/numpy-*.whl 2>/dev/null | head -1 || true)"
    [[ -n "${wheel}" ]] || { echo "build_numpy_noblas.sh: the build left no wheel in ${dir}" >&2; exit 1; }
fi

if (( install == 1 )); then
    say "installing ${wheel} into ${py}"
    "${py}" -m pip install --quiet --force-reinstall --no-deps "${wheel}" >&2
    "${py}" -m tools.numpy_check
fi
if (( print_only == 1 )); then
    echo "${wheel}"
else
    say "wheel: ${wheel}"
fi
