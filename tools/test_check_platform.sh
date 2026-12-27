#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
#
# Tests check_platform.sh on small libraries that it compiles: tools/test_check_platform.sh
set -euo pipefail
tools=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failed=0

# library <folder> <clang target>...: one library there, with an object for each target.
library() {
    local folder=$work/$1 target
    shift
    mkdir -p "$folder"
    echo 'int answer(void) { return 42; }' > "$folder/answer.c"
    for target in "$@"; do
        xcrun clang -target "$target" -c "$folder/answer.c" -o "$folder/$target.object"
    done
    if [ $# = 1 ]; then
        xcrun ar -crs "$folder/libanswer.a" "$folder/$1.object"
    else
        xcrun lipo -create "$folder"/*.object -output "$folder/answer.o"
    fi
}

# expect <what> <0 or 1> <text in the output> <arguments of the script>...
expect() {
    local what=$1 want=$2 text=$3 got=0 out
    shift 3
    out=$("$tools/check_platform.sh" "$@" 2>&1) || got=1
    if [ "$got" = "$want" ] && [[ "$out" == *"$text"* ]]; then
        echo "ok: $what"
    else
        echo "FAILED: $what: exit code $got, expected $want and \"$text\". It said: $out"
        failed=1
    fi
}

library mac arm64-apple-macos14.0
library device arm64-apple-ios17.0
library simulator arm64-apple-ios17.0-simulator
library intel x86_64-apple-macos14.0
library both arm64-apple-macos14.0 x86_64-apple-macos14.0
library newer arm64-apple-macos15.0
mkdir "$work/empty"

expect "accepts a library for the Mac" 0 "1 libraries" macos 14.0 "$work/mac"
expect "accepts a library for the iPhone" 0 "1 libraries" iphoneos 17.0 "$work/device"
expect "accepts a library for the simulator" 0 "1 libraries" iphonesimulator 17.0 "$work/simulator"
expect "stops at a library for another platform" 1 "platform 7" iphoneos 17.0 "$work/device" "$work/simulator"
expect "stops at a library that needs a newer system" 1 "minimum version 15.0" macos 14.0 "$work/newer"
expect "stops at a library for Intel" 1 "x86_64" macos 14.0 "$work/mac" "$work/intel"
expect "stops at a library for both processors" 1 "x86_64" macos 14.0 "$work/both"
expect "stops at a folder without libraries" 1 "no libraries" macos 14.0 "$work/empty"

exit $failed
