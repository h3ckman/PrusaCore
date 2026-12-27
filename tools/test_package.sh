#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
#
# Uses a macOS package the way another project does: tools/test_package.sh <unpacked package>
#
# - The package holds no hidden files, such as Finder's .DS_Store.
# - Builds tests/core against it, and slices a cube for each vendor.
# - find_package(PrusaCore) has to stop when one of these libraries comes from outside the
#   package, because the project found it first or because the package lost its own.
set -euo pipefail
[ $# = 1 ] || { echo "usage: $0 <unpacked package>" >&2; exit 2; }
project=$(cd "$(dirname "$0")/.." && pwd)/tests/core
package=$(cd "$1" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failed=0

# Boost has an empty .gitkeep of its own.
hidden=$(cd "$package" && find . -name '.?*' ! -path ./include/boost/headers/.gitkeep)
if [ -z "$hidden" ]; then
    echo "ok: holds no hidden files"
else
    printf 'FAILED: the package holds hidden files:\n%s\n' "$hidden"
    failed=1
fi

configure() { cmake -S "$project" -B "$1" -G Ninja -DCMAKE_BUILD_TYPE=Release "${@:2}" 2>&1; }

configure "$work/build" -DCMAKE_PREFIX_PATH="$package" > "$work/log" || { cat "$work/log"; exit 1; }
cmake --build "$work/build"
presets=$package/share/PrusaSlicer/presets
slice() {
    "$work/build/core_check" slice "$presets" "$@" "$work/cube.gcode"
    [ "$(grep -c '^G1 ' "$work/cube.gcode")" -gt 1000 ] || { echo "FAILED: hardly any moves for $1"; exit 1; }
    echo "ok: slices a cube for $1"
}
slice "Prusa CORE One & One+ 0.4" "0.20mm SPEED" "Prusament PLA"
slice "Creality Ender-3 Pro 0.4" "0.20 mm NORMAL (0.4 mm nozzle)" "Creality PLA"

# A second copy stands in for Homebrew. On APFS these copies take no space.
outside=$work/outside
cp -cR "$package" "$outside"
boost=$(cd "$outside/lib/cmake" && echo Boost-*)

# Prints one line. $1: library, $2: "first" or "lost", then CMake arguments or files to remove.
refuses() {
    local name=$1 how=$2 folder=$work/$1-$2 out what got=0
    shift 2
    if [ "$how" = first ]; then
        what="stops when the project found another $name first"
        out=$(configure "$folder" -DCMAKE_PREFIX_PATH="$package" "$@") || got=1
    else
        what="stops when the package lost its $name"
        cp -cR "$package" "$folder.package"
        (cd "$folder.package" && rm -r -- "$@")
        out=$(configure "$folder" -DCMAKE_PREFIX_PATH="$folder.package;$outside") || got=1
    fi
    if [ $got = 1 ] && [[ "$out" == *"PrusaCore needs its own $name"* ]] && [[ "$out" == *"$outside"* ]]; then
        echo "ok: $what"
    else
        echo "FAILED: $what: exit code $got. It said: $(tail -1 <<< "$out")"
    fi
}

{
    refuses Boost first -DBoost_DIR="$outside/lib/cmake/$boost" &
    refuses PNG first -DPNG_PNG_INCLUDE_DIR="$outside/include" -DPNG_LIBRARY_RELEASE="$outside/lib/libpng.a" &
    refuses JPEG first -DJPEG_INCLUDE_DIR="$outside/include" -DJPEG_LIBRARY_RELEASE="$outside/lib/libjpeg.a" &
    wait
    refuses GMP first -DGMP_INCLUDE_DIR="$outside/include" -DGMP_LIBRARIES="$outside/lib/libgmp.a" &
    refuses MPFR first -DMPFR_INCLUDE_DIR="$outside/include" -DMPFR_LIBRARIES="$outside/lib/libmpfr.a" &
    refuses zstd first -Dzstd_DIR="$outside/lib/cmake/zstd" &
    wait
    refuses Boost lost "lib/cmake/$boost" &
    refuses PNG lost lib/libpng.a lib/libpng16.a include/png.h &
    refuses JPEG lost lib/libjpeg.a include/jpeglib.h &
    wait
    refuses GMP lost lib/libgmp.a include/gmp.h &
    refuses MPFR lost lib/libmpfr.a include/mpfr.h &
    refuses zstd lost lib/cmake/zstd &
    wait
} | tee "$work/results"
if [ "$(grep -c '^ok: ' "$work/results")" != 12 ]; then failed=1; fi
exit $failed
