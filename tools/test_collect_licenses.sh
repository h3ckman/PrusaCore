#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
#
# Tests collect_licenses.sh on made-up dependency sources: tools/test_collect_licenses.sh
set -euo pipefail
tools=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failed=0

# A dependency build with every file that the script asks for, and a package as
# cmake --install leaves it.
fresh() {
    rm -rf "$work/deps" "$work/package"
    mkdir -p "$work/deps" "$work"/package/share/licenses/{PrusaSlicer,agg,miniz}
    cp "$tools"/../licenses/*.txt "$work/package/share/licenses/"
    cp "$tools/../LICENSE" "$tools/../AUTHORS.md" "$work/package/share/licenses/PrusaSlicer/"
    cp "$tools/../bundled_deps/agg/agg/copying" "$work/package/share/licenses/agg/"
    cp "$tools/../bundled_deps/miniz/LICENSE" "$work/package/share/licenses/miniz/"
    "$tools/collect_licenses.sh" list | while read -r name file; do
        mkdir -p "$(dirname "$work/deps/dep_$name-prefix/src/dep_$name/$file")"
        echo "license of $name" > "$work/deps/dep_$name-prefix/src/dep_$name/$file"
    done
}

# expect <what> <0 or 1> <text in the output> <arguments of the script>...
expect() {
    local what=$1 want=$2 text=$3 got=0 out
    shift 3
    out=$("$tools/collect_licenses.sh" "$@" 2>&1) || got=1
    if [ "$got" = "$want" ] && [[ "$out" == *"$text"* ]]; then
        echo "ok: $what"
    else
        echo "FAILED: $what: exit code $got, expected $want and \"$text\". It said: $out"
        failed=1
    fi
}

fresh
expect "collects every license" 0 "" collect "$work/deps" "$work/package"
expect "accepts a package that has them all" 0 "" check "$work/package"

fresh
rm "$work/deps/dep_CGAL-prefix/src/dep_CGAL/Installation/LICENSE.LGPL"
expect "stops when a dependency's license is missing" 1 "CGAL/Installation/LICENSE.LGPL" collect "$work/deps" "$work/package"

fresh
mkdir -p "$work/deps/dep_Surprise-prefix/src/dep_Surprise"
expect "stops at a dependency it has no license for" 1 "Surprise" collect "$work/deps" "$work/package"

external=Cereal/include/cereal/external
for gone in OpenVDB/LICENSE openvdb-half.txt qoi.txt prusaslicer-marlin.txt prusaslicer-web-pages.txt PrusaSlicer/AUTHORS.md \
    $external/LICENSE $external/rapidjson/LICENSE $external/rapidxml/license.txt \
    boost-parts.txt cgal-polyhedral-envelope.txt eigen-parts.txt json-parts.txt libbgcode-meatpack.txt \
    $external/rapidjson/msinttypes/LICENSE cereal-parts.txt fmt-parts.txt libjpeg-turbo-parts.txt miniz-parts.txt \
    nanosvg-parts.txt nlopt-parts.txt ryml-parts.txt zstd-parts.txt; do
    fresh
    "$tools/collect_licenses.sh" collect "$work/deps" "$work/package" > /dev/null 2>&1 || true
    rm -f "$work/package/share/licenses/$gone"
    expect "stops when a package lost $gone" 1 "$gone" check "$work/package"
done

fresh
"$tools/collect_licenses.sh" collect "$work/deps" "$work/package" > /dev/null 2>&1 || true
: > "$work/package/share/licenses/zstd/LICENSE" 2>/dev/null || true
expect "stops at an empty license" 1 "zstd/LICENSE" check "$work/package"

# same <what> <expected> <found>
same() {
    if [ "$2" = "$3" ]; then
        echo "ok: $1"
    else
        echo "FAILED: $1: expected \"$2\", found \"$3\""
        failed=1
    fi
}

listed=$("$tools/collect_licenses.sh" list | cut -d' ' -f1 | sort -u)
built=$(sed -n '/^set(_core_packages/,/^)/p' "$tools/../deps/deps-core.cmake" | sed '1d;$d;s/#.*//' | tr -s ' ' '\n' | sed '/^$/d' | sort -u)
same "lists the libraries that deps-core.cmake builds" "$built" "$listed"
same "has no OpenEXR and no Imath, which nothing in the core uses" "" "$(echo "$built" | grep -E '^(OpenEXR|Imath)$' | tr '\n' ' ')"
same "has no libdwarf, which holds a file under Apple's license" "" "$(echo "$built" | grep -x libdwarf || true)"

exit $failed
