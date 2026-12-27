#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
#
# Tests check_paths.sh on made-up packages: tools/test_check_paths.sh
set -euo pipefail
tools=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failed=0

# expect <what> <0 or 1> <text in the output> <text in a file of the package>
expect() {
    local what=$1 want=$2 text=$3 got=0 out
    mkdir -p "$work/package/lib"
    printf '\0\1%s\0' "$4" > "$work/package/lib/libanswer.a"
    out=$("$tools/check_paths.sh" "$work/package" "/Volumes/build/core" 2>&1) || got=1
    if [ "$got" = "$want" ] && [[ "$out" == *"$text"* ]]; then
        echo "ok: $what"
    else
        echo "FAILED: $what: exit code $got, expected $want and \"$text\". It said: $out"
        failed=1
    fi
}

expect "accepts a path in the package" 0 "" "lib/cmake/answer.cmake"
expect "accepts a system folder, where CGAL's find modules look" 0 "" "/usr/local/lib"
expect "stops at a home folder" 1 "libanswer.a" "/Users/somebody/answer.c"
expect "stops at a folder of Xcode" 1 "libanswer.a" "/Applications/Xcode.app/Contents/Developer"
expect "stops at Homebrew's folder" 1 "libanswer.a" "/opt/homebrew/lib/libpng.dylib"
expect "stops at a folder that it is given" 1 "libanswer.a" "/Volumes/build/core/answer.c"

exit $failed
