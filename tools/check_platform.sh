#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
#
# Checks that every library below the given folders was built for one Apple platform and for
# arm64 alone. A dependency that misses its iOS settings builds for the Mac without an error.
#
#   tools/check_platform.sh macos|iphoneos|iphonesimulator <minimum version> <folder>...
#
# Reads LC_BUILD_VERSION of every object in every .a, .o and .dylib. The platform numbers are
# those of Apple's mach-o/loader.h. lipo names the processors.
set -euo pipefail

usage() { echo "usage: $0 macos|iphoneos|iphonesimulator <minimum version> <folder>..." >&2; exit 2; }
[ $# -ge 3 ] || usage
case "$1" in
    macos) want=1 ;;
    iphoneos) want=2 ;;
    iphonesimulator) want=7 ;;
    *) usage ;;
esac
name=$1 min=$2
shift 2

list=$(mktemp)
trap 'rm -f "$list"' EXIT
find "$@" \( -name '*.a' -o -name '*.o' -o -name '*.dylib' \) -type f | sort > "$list"
total=$(wc -l < "$list" | tr -d ' ')
[ "$total" -gt 0 ] || { echo "error: no libraries under: $*" >&2; exit 1; }

bad=0
while IFS= read -r file; do
    # One line per finding; silence means the library is fine.
    found=$(otool -l "$file" | awk -v want="$want" -v min="$min" '
        function newer(a, b,  x, y, i) {
            split(a, x, "."); split(b, y, ".")
            for (i = 1; i <= 3; i++) if (x[i] + 0 != y[i] + 0) return x[i] + 0 > y[i] + 0
            return 0
        }
        function done() { if (object != "" && !seen) none++ }
        /^[^ \t].*:$/ && !/^Archive/ { done(); object = $0; objects++; seen = 0 }
        /^Load command/ { build = 0 }
        /cmd LC_VERSION_MIN_/ { seen = 1; wrong["an old-style platform mark"]++ }
        /cmd LC_BUILD_VERSION/ { build = 1; seen = 1 }
        build && $1 == "platform" && $2 != want { wrong["platform " $2]++ }
        build && $1 == "minos" && newer($2, min) { wrong["minimum version " $2]++ }
        END {
            done()
            if (!objects) print "no objects"
            if (none) print none " objects name no platform"
            for (w in wrong) print wrong[w] " objects have " w
        }')
    processors=$(lipo -archs "$file" | xargs)
    [ "$processors" = arm64 ] || found+="${found:+$'\n'}it is for $processors"
    if [ -n "$found" ]; then
        bad=$((bad + 1))
        printf '%s: %s\n' "$file" "$(printf '%s' "$found" | tr '\n' ',')" >&2
    fi
done < "$list"

if [ "$bad" -gt 0 ]; then
    echo "error: $bad of $total libraries are not built for $name (platform $want, minimum $min, arm64)" >&2
    exit 1
fi
echo "$total libraries, all built for $name (platform $want, minimum $min, arm64)"
