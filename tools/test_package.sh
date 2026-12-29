#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
#
# Uses a package the way another project does:
#
#   tools/test_package.sh <unpacked package> [device|simulator]
#
# - The package holds no hidden files, such as Finder's .DS_Store.
# - An Xcode project finds it, and links for Debug and for Release. A package for iOS, which the
#   second argument names, can't run here, so these two are all for it.
# - Builds tests/core against it, and slices a cube for each vendor.
# - A program gets the preview before the G-code, or only the G-code if it switches that off.
# - A failed check inside the core reaches the program's handler, with its message.
# - A call of PrusaSlicer's PNG writer, which the core is built without, doesn't compile.
# - find_package(PrusaCore) has to stop when a library of the package comes from outside it,
#   because the project found another one first or because the package lost its own. In an Xcode
#   project too, for each configuration.
set -euo pipefail
case "$#:${2:-}" in
    1:) system=() ;;
    2:device) system=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos) ;;
    2:simulator) system=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphonesimulator) ;;
    *) echo "usage: $0 <unpacked package> [device|simulator]" >&2; exit 2 ;;
esac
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
configure_xcode() { cmake -S "$project" -B "$1" -G Xcode "${@:2}" 2>&1; }

# Prints one line.
links_in_xcode() {
    local build=$work/xcode log=$work/xcode.log config
    if [ ${#system[@]} != 0 ]; then
        set -- "${system[@]}" -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 \
            -DCMAKE_FIND_ROOT_PATH="$package" -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO
    fi
    if ! configure_xcode "$build" -DCMAKE_PREFIX_PATH="$package" "$@" > "$log"; then
        echo "FAILED: an Xcode project doesn't find the package: $(grep -A4 'CMake Error' "$log" | tr -s ' \n' ' ')"
        return
    fi
    for config in Debug Release; do
        if ! cmake --build "$build" --config $config > "$log" 2>&1; then
            echo "FAILED: an Xcode project doesn't link for $config: $(grep -m 5 error: "$log" || tail -20 "$log")"
            return
        fi
    done
    echo "ok: an Xcode project links for Debug and Release"
}
links_in_xcode > "$work/xcode.result" &
xcode=$!
xcode_result() {
    wait $xcode
    cat "$work/xcode.result"
    if ! grep -q '^ok: ' "$work/xcode.result"; then failed=1; fi
}
if [ ${#system[@]} != 0 ]; then
    xcode_result
    exit $failed
fi

# A second copy stands in for Homebrew. On APFS these copies take no space.
outside=$work/outside
# And this one loses its libraries, one after the other.
second=$work/second
boost=$(cd "$package/lib/cmake" && echo Boost-*)

# Prints one line. $1: library, as the error names it, $2: "first", "xcode" or "lost", then
# CMake arguments or files to remove.
refuses() {
    local name=$1 how=$2 out what got=0 folder file
    folder=$(mktemp -d "$work/$1-$2.XXXX")
    shift 2
    if [ "$how" = first ]; then
        what="stops when the project found another $name first"
        out=$(configure "$folder" -DCMAKE_PREFIX_PATH="$package" "$@") || got=1
    elif [ "$how" = xcode ]; then
        what="stops when an Xcode project found another $name first (${1%%=*})"
        out=$(configure_xcode "$folder" -DCMAKE_PREFIX_PATH="$package" "$@") || got=1
    else
        what="stops when the package lost its $name"
        mkdir "$folder.lost"
        for file in "$@"; do mv "$second/$file" "$folder.lost/"; done
        out=$(configure "$folder" -DCMAKE_PREFIX_PATH="$second;$outside") || got=1
        for file in "$@"; do mv "$folder.lost/${file##*/}" "$second/$file"; done
    fi
    # CMake breaks the lines of an error.
    out=$(tr -s ' \n' ' ' <<< "$out")
    if [ $got = 1 ] && [[ "$out" == *"PrusaCore needs its own $name"* ]] && [[ "$out" == *"$outside"* ]]; then
        echo "ok: $what"
    else
        echo "FAILED: $what: exit code $got. It said: ${out: -200}"
    fi
}

# library|first, xcode or lost|CMake arguments or files to remove. "@" is the second copy.
cases() {
    cat <<LIST
Boost|first|-DBoost_DIR=@/lib/cmake/$boost
PNG|first|-DPNG_PNG_INCLUDE_DIR=@/include -DPNG_LIBRARY_RELEASE=@/lib/libpng.a
JPEG|first|-DJPEG_INCLUDE_DIR=@/include -DJPEG_LIBRARY_RELEASE=@/lib/libjpeg.a
GMP|first|-DGMP_INCLUDE_DIR=@/include -DGMP_LIBRARIES=@/lib/libgmp.a
MPFR|first|-DMPFR_INCLUDE_DIR=@/include -DMPFR_LIBRARIES=@/lib/libmpfr.a
zstd|first|-Dzstd_DIR=@/lib/cmake/zstd
Boost|lost|lib/cmake/$boost
PNG|lost|lib/libpng.a lib/libpng16.a include/png.h
JPEG|lost|lib/libjpeg.a include/jpeglib.h
GMP|lost|lib/libgmp.a include/gmp.h
MPFR|lost|lib/libmpfr.a include/mpfr.h
zstd|lost|lib/cmake/zstd
libnlopt|lost|lib/libnlopt.a
Blosc|first|-DBlosc_INCLUDE_DIR=@/include -DBlosc_LIBRARY_RELEASE=@/lib/libblosc.a
OpenVDB|first|-DOpenVDB_INCLUDE_DIR=@/include -DOpenVDB_openvdb_INCLUDE_DIR=@/include -DOpenVDB_openvdb_LIBRARY=@/lib/libopenvdb.a
CGAL|first|-DCGAL_DIR=@/lib/cmake/CGAL
Eigen3|first|-DEigen3_DIR=@/share/eigen3/cmake
LibBGCode|first|-DLibBGCode_DIR=@/lib/cmake/LibBGCode
NanoSVG|first|-DNanoSVG_DIR=@/lib/cmake/NanoSVG
Qhull|first|-DQhull_DIR=@/lib/cmake/Qhull
TBB|first|-DTBB_DIR=@/lib/cmake/TBB
cereal|first|-Dcereal_DIR=@/lib/cmake/cereal
cpptrace|first|-Dcpptrace_DIR=@/lib/cmake/cpptrace
fmt|first|-Dfmt_DIR=@/lib/cmake/fmt
heatshrink|first|-Dheatshrink_DIR=@/lib/cmake/heatshrink
libassert|first|-Dlibassert_DIR=@/lib/cmake/libassert
libdeflate|first|-Dlibdeflate_DIR=@/lib/cmake/libdeflate
magic_enum|first|-Dmagic_enum_DIR=@/share/cmake/magic_enum
nlohmann_json|first|-Dnlohmann_json_DIR=@/share/cmake/nlohmann_json
prusa_fdm_mixer|first|-Dprusa_fdm_mixer_DIR=@/lib/cmake/prusa_fdm_mixer
ryml|first|-Dryml_DIR=@/lib/cmake/ryml
spdlog|first|-Dspdlog_DIR=@/lib/cmake/spdlog
tl::expected|first|-Dtl-expected_DIR=@/share/cmake/tl-expected
GMP|xcode|-DGMP_LIBRARY_DEBUG=@/lib/libgmp.a
GMP|xcode|-DGMP_LIBRARY_RELEASE=@/lib/libgmp.a
MPFR|xcode|-DMPFR_LIBRARIES=@/lib/libmpfr.a
PNG|xcode|-DPNG_LIBRARY_DEBUG=@/lib/libpng.a
PNG|xcode|-DPNG_LIBRARY_RELEASE=@/lib/libpng.a
Blosc|xcode|-DBlosc_LIBRARY_DEBUG=@/lib/libblosc.a
Blosc|xcode|-DBlosc_LIBRARY_RELEASE=@/lib/libblosc.a
OpenVDB|xcode|-DOpenVDB_openvdb_LIBRARY_DEBUG=@/lib/libopenvdb.a
OpenVDB|xcode|-DOpenVDB_openvdb_LIBRARY=@/lib/libopenvdb.a
LIST
}
# lane <which cases> [<lanes> <this lane>]: every <lanes>th of the cases, one after the other.
lane() {
    local at=0 name how what args
    while IFS='|' read -r name how what; do
        at=$((at + 1))
        if [ $((at % ${2:-1})) != "${3:-0}" ]; then continue; fi
        read -ra args <<< "$what"
        refuses "$name" "$how" "${args[@]//@/$outside}"
    done < <(cases | grep -E "$1")
}
all_cases() {
    cp -cR "$package" "$outside" &
    cp -cR "$package" "$second" &
    wait
    lane '\|lost\|' &
    for each in 0 1 2 3 4 5 6; do lane '\|(first|xcode)\|' 7 $each & done
    wait
}
# At the same time as the rest, which takes two processors.
all_cases > "$work/results" 2>&1 &
others=$!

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
"$work/build/core_check" preview "$presets" "Prusa CORE One & One+ 0.4" "0.20mm SPEED" "Prusament PLA"

if "$work/build/core_check" fail > "$work/log" 2>&1; then
    echo "ok: a failed check inside the core reaches the handler with its message"
else
    echo "FAILED: a failed check inside the core doesn't reach the handler with its message: $(cat "$work/log")"
    failed=1
fi

# compiles <call>: whether a program with that call of the PNG functions compiles.
mkdir "$work/png"
cat > "$work/png/CMakeLists.txt" <<'CMAKE'
cmake_minimum_required(VERSION 3.24)
project(png CXX)
find_package(PrusaCore CONFIG REQUIRED)
add_library(png OBJECT png.cpp)
target_link_libraries(png PRIVATE PrusaCore::slic3r-biz-algorithms)
CMAKE
compiles() {
    printf '#include "Slic3r/Biz/Algorithms/PNGReadWrite.hpp"\nbool call() { return Slic3r::png::%s; }\n' "$1" > "$work/png/png.cpp"
    cmake -S "$work/png" -B "$work/png/build" -G Ninja -DCMAKE_PREFIX_PATH="$package" > "$work/log" 2>&1
    cmake --build "$work/png/build" > "$work/log" 2>&1
}
if ! compiles 'is_png({})'; then
    echo "FAILED: a call of the PNG reader doesn't compile: $(cat "$work/log")"
    failed=1
elif ! compiles 'write_rgb_to_file("a.png", 1, 1, nullptr)' && grep -q "no member named 'write_rgb_to_file'" "$work/log"; then
    echo "ok: a call of the PNG writer doesn't compile"
else
    echo "FAILED: a call of the PNG writer compiles, or fails for another reason: $(cat "$work/log")"
    failed=1
fi

xcode_result
wait $others
cat "$work/results"
if [ "$(grep -c '^ok: ' "$work/results")" != "$(cases | wc -l | xargs)" ]; then failed=1; fi
exit $failed
