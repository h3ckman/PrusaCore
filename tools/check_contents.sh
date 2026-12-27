#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
#
# Checks that a package holds nothing that the slicing core may not pass on:
#
#   tools/check_contents.sh <package>
#
# - igl/ply.h of libigl. Its terms say "do not sell the software". PrusaSlicer's headers include
#   it, so only its code is looked for.
# - PrusaSlicer's PNG writer. Its source, https://www.lemoda.net/c/write-png/, says "All rights
#   reserved".
# - libdwarf. Its dwarf_macho_loader.h is under the Apple Public Source License 2.0, which the GPL
#   doesn't go with: https://www.gnu.org/licenses/license-list.html#apsl2
# - Any other file under that license.
# - Eigen's unsupported/Eigen/IterativeSolvers. Its IterationController.h says that the LICENSE file
#   of the Iterative Template Library has to come with the code, and Eigen doesn't have that file.
#
# What it can't read stops it too.
set -euo pipefail
[ $# = 1 ] || { echo "usage: $0 <package>" >&2; exit 2; }
package=$1
failed=0
# Plain bytes: many times as fast on the libraries' symbols.
export LC_ALL=C

files=$(find "$package" -type f)
libraries=$(grep '\.a$' <<< "$files") || { echo "error: no library in $package" >&2; exit 1; }
# Lines of "<library>: <address and symbol>".
symbols=$(while IFS= read -r library; do
    # Some objects have no symbols, and nm says so.
    xcrun nm "$library" 2>/dev/null | sed "s|^|$library: |" ||
        { echo "error: nm can't read $library" >&2; exit 1; }
done <<< "$libraries")

# stop <what> <files>
stop() {
    if [ -n "$2" ]; then
        printf 'error: these files hold %s:\n%s\n' "$1" "$2" >&2
        failed=1
    fi
}

# with_code <part of a symbol>: the libraries that define it or call it.
with_code() { sed -n "s|^\(.*\.a\): .*$1.*|\1|p" <<< "$symbols" | sort -u; }

stop "code of igl::ply" "$(with_code 3igl3ply)"
stop "PrusaSlicer's PNG writer" "$(with_code write_rgb_or_gray_to_file)"
# C symbols start with "_". cpptrace has C++ ones with "dwarf" in them.
stop "code of libdwarf" "$(with_code ' _dwarf_')"
stop "a part of libdwarf" "$(grep -i 'libdwarf[^/]*$' <<< "$files" || true)"
stop "Eigen's iterative solvers" "$(find "$package" -path '*/unsupported/Eigen/*' -name IterativeSolvers)"

# The words may run over the end of a line in a comment.
apple=$(find "$package" -type f ! -name '*.a' -exec perl -0777 -e 'for (@ARGV) {
    open(my $file, "<", $_) or die "error: can\x27t read $_: $!\n";
    print "$_\n" if <$file> =~ /Apple[\s*\/#]+Public[\s*\/#]+Source[\s*\/#]+Licen[sc]e|\bAPSL\b/;
}' {} +)
stop "terms of the Apple Public Source License" "$apple"
exit $failed
