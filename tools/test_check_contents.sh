#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
#
# Tests check_contents.sh on made-up packages: tools/test_check_contents.sh
set -euo pipefail
tools=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failed=0

# package <name> <C++ source>: a package with that code in its library.
package() {
    mkdir -p "$work/$1/lib" "$work/$1/include"
    echo "$2" > "$work/$1.cpp"
    xcrun clang++ -c "$work/$1.cpp" -o "$work/$1.object"
    xcrun ar -crs "$work/$1/lib/libanswer.a" "$work/$1.object"
}

# expect <what> <0 or 1> <text in the output> <package>
expect() {
    local what=$1 want=$2 text=$3 got=0 out
    out=$("$tools/check_contents.sh" "$work/$4" 2>&1) || got=1
    if [ "$got" = "$want" ] && [[ "$out" == *"$text"* ]]; then
        echo "ok: $what"
    else
        echo "FAILED: $what: exit code $got, expected $want and \"$text\". It said: $out"
        failed=1
    fi
}

# cpptrace has names with "dwarf" of its own.
package good 'namespace cpptrace { int set_dwarf_resolver() { return 42; } }'
expect "accepts a package without foreign code" 0 "" good
package ply 'namespace igl { namespace ply { int read() { return 1; } } }'
expect "stops at code of igl/ply.h" 1 "igl::ply" ply
package png 'int write_rgb_or_gray_to_file(const char*) { return 1; }'
expect "stops at PrusaSlicer's PNG writer" 1 "PNG writer" png
package dwarf 'extern "C" int dwarf_init_path() { return 1; }'
expect "stops at code of libdwarf" 1 "libdwarf" dwarf
package caller 'extern "C" int dwarf_init_path(); int trace() { return dwarf_init_path(); }'
expect "stops at a library that needs libdwarf" 1 "libdwarf" caller
package header 'int answer() { return 42; }'
echo '#define DW_TAG 1' > "$work/header/include/libdwarf.h"
expect "stops at a file of libdwarf" 1 "libdwarf.h" header
package apple 'int answer() { return 42; }'
printf '/*\n * This file contains Original Code as defined in the Apple Public\n * Source License Version 2.0\n */\n' > "$work/apple/include/loader.h"
expect "stops at a file under Apple's license" 1 "loader.h" apple
package solvers 'int answer() { return 42; }'
mkdir -p "$work/solvers/include/eigen3/unsupported/Eigen/src/IterativeSolvers"
expect "stops at Eigen's iterative solvers" 1 "src/IterativeSolvers" solvers

# It must not pass what it couldn't check.
expect "stops when there is no package" 1 "no-package" no-package
mkdir "$work/empty"
expect "stops at an empty package" 1 "no library" empty
package unreadable 'int answer() { return 42; }'
echo 'int answer();' > "$work/unreadable/include/answer.h"
chmod 000 "$work/unreadable/include/answer.h"
expect "stops at a file that it can't read" 1 "answer.h" unreadable
package closed 'int answer() { return 42; }'
chmod 000 "$work/closed/include"
expect "stops at a folder that it can't read" 1 "closed/include" closed
chmod 700 "$work/closed/include"
package broken 'int answer() { return 42; }'
echo "not a library" > "$work/broken/lib/libbroken.a"
expect "stops at a library that nm can't read" 1 "libbroken.a" broken

exit $failed
