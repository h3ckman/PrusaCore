#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
#
# Puts the license of every library in the package into <package>/share/licenses/<library>/.
#
#   tools/collect_licenses.sh list                                  dependency and file, one per line
#   tools/collect_licenses.sh collect <deps build folder> <prefix>  copies the dependencies' licenses
#   tools/collect_licenses.sh check <package>                       fails when a license is missing
#
# The licenses of the core itself and of the code in it come with cmake --install
# (cmake/modules/PrusaCorePackage.cmake), from LICENSE, AUTHORS.md and licenses/.
set -euo pipefail

usage() { sed -n '6,8s/^#   /usage: /p' "$0" >&2; exit 2; }

# The files to pack, by dependency. A new dependency needs a line here, and collect says so.
dependency_licenses() {
    cat <<'LIST'
Blosc LICENSE.txt LICENSES/BITSHUFFLE.txt LICENSES/FASTLZ.txt LICENSES/LZ4.txt LICENSES/SNAPPY.txt LICENSES/STDINT.txt LICENSES/ZLIB-NG.txt LICENSES/ZLIB.txt
Boost LICENSE_1_0.txt
CGAL LICENSE.md Installation/LICENSE Installation/LICENSE.GPL Installation/LICENSE.LGPL Installation/LICENSE.BSL Installation/LICENSE.RFL
Cereal LICENSE include/cereal/external/LICENSE include/cereal/external/rapidjson/LICENSE include/cereal/external/rapidxml/license.txt
Eigen COPYING.README COPYING.MPL2 COPYING.BSD COPYING.LGPL COPYING.GPL COPYING.APACHE COPYING.MINPACK
GMP COPYING COPYING.LESSERv3 COPYINGv2 COPYINGv3 AUTHORS
JPEG LICENSE.md README.ijg
LibAssert LICENSE
LibBGCode LICENSE
MPFR COPYING COPYING.LESSER AUTHORS
NLopt COPYING COPYRIGHT AUTHORS src/algs/ags/COPYRIGHT src/algs/bobyqa/COPYRIGHT src/algs/cobyla/COPYRIGHT src/algs/direct/COPYING src/algs/esch/COPYRIGHT src/algs/luksan/COPYRIGHT src/algs/newuoa/COPYRIGHT src/algs/slsqp/COPYRIGHT src/algs/stogo/COPYRIGHT src/algs/praxis/README src/algs/subplex/README
NanoSVG LICENSE.txt
OpenVDB LICENSE openvdb/openvdb/COPYRIGHT
PNG LICENSE AUTHORS
Qhull COPYING.txt
TBB LICENSE.txt third-party-programs.txt
cpptrace LICENSE
expected COPYING
fmt LICENSE
heatshrink LICENSE
json LICENSE.MIT LICENSES/Apache-2.0.txt LICENSES/BSD-3-Clause.txt
libdeflate COPYING
libdwarf COPYING AUTHORS src/lib/libdwarf/COPYING src/lib/libdwarf/LIBDWARFCOPYRIGHT src/lib/libdwarf/LGPL.txt
magic_enum LICENSE
prusa_fdm_mixer LICENSE
ryml LICENSE.txt ext/c4core/LICENSE.txt ext/c4core/LICENSE-BOOST.txt ext/c4core/src/c4/ext/debugbreak/COPYING ext/c4core/src/c4/ext/fast_float/LICENSE-APACHE ext/c4core/src/c4/ext/fast_float/LICENSE-BOOST ext/c4core/src/c4/ext/fast_float/LICENSE-MIT
spdlog LICENSE
zstd LICENSE COPYING
LIST
}

# What cmake --install adds.
core_licenses="PrusaSlicer/LICENSE PrusaSlicer/AUTHORS.md agg/copying miniz/LICENSE
admesh.txt
ankerl.txt
boost-parts.txt
cgal-polyhedral-envelope.txt
clipper.txt
eigen-parts.txt
fast_float.txt
glu-libtess.txt
int128.txt
json-parts.txt
libbgcode-meatpack.txt
libdwarf-bsd.txt
libigl.txt
libjpeg-turbo-neon.txt
libjpeg-turbo-ppm.txt
nlopt-mersenne-twister.txt
openvdb-half.txt
prusaslicer-arc-welder.txt
prusaslicer-bambu-studio.txt
prusaslicer-boost-licensed.txt
prusaslicer-clonable-ptr.txt
prusaslicer-color-conversion.txt
prusaslicer-cppreference.txt
prusaslicer-curaengine.txt
prusaslicer-grbl.txt
prusaslicer-marlin.txt
prusaslicer-math-planepath.txt
prusaslicer-mathgeolib.txt
prusaslicer-mesh-simplification.txt
prusaslicer-ray-triangle.txt
prusaslicer-smallvcm.txt
prusaslicer-web-pages.txt
qoi.txt
semver.txt
stb_dxt.txt
stb_image.txt
zstd-divsufsort.txt"

bad=0
missing() { echo "error: no license: $1" >&2; bad=1; }

list() {
    dependency_licenses | while read -r name files; do
        for file in $files; do echo "$name $file"; done
    done
}

collect() {
    local deps=$1 licenses=$2/share/licenses name file source
    while read -r name file; do
        source=$deps/dep_$name-prefix/src/dep_$name/$file
        [ -s "$source" ] || { missing "$name/$file, expected at $source"; continue; }
        mkdir -p "$(dirname "$licenses/$name/$file")"
        cp "$source" "$licenses/$name/$file"
    done < <(list)
    for source in "$deps"/dep_*-prefix; do
        name=${source##*/dep_}
        name=${name%-prefix}
        list | grep "^$name " > /dev/null || missing "$name, a dependency that this script doesn't list"
    done
    return $bad
}

check() {
    local licenses=$1/share/licenses name file
    while read -r name file; do
        [ -s "$licenses/$name/$file" ] || missing "$name/$file in $licenses"
    done < <(list)
    for file in $core_licenses; do
        [ -s "$licenses/$file" ] || missing "$file in $licenses"
    done
    [ $bad = 1 ] || echo "all licenses are in $licenses"
    return $bad
}

case "${1:-}:$#" in
    list:1) list ;;
    collect:3) collect "$2" "$3" ;;
    check:2) check "$2" ;;
    *) usage ;;
esac
