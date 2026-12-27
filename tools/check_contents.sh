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
set -euo pipefail
[ $# = 1 ] || { echo "usage: $0 <package>" >&2; exit 2; }
package=$1
failed=0

# stop <what> <files>
stop() {
    if [ -n "$2" ]; then
        printf 'error: these files hold %s:\n%s\n' "$1" "$2" >&2
        failed=1
    fi
}

# with_code <part of a symbol>: the libraries that define it or call it.
with_code() {
    local library symbols
    while IFS= read -r library; do
        # Some objects have no symbols, and nm says so.
        symbols=$(xcrun nm "$library" 2>/dev/null)
        if grep -q -e "$1" <<< "$symbols"; then echo "$library"; fi
    done < <(find "$package" -name '*.a')
}

stop "code of igl::ply" "$(with_code 3igl3ply)"
stop "PrusaSlicer's PNG writer" "$(with_code write_rgb_or_gray_to_file)"
# C symbols start with "_". cpptrace has C++ ones with "dwarf" in them.
stop "code of libdwarf" "$(with_code ' _dwarf_')"
stop "a part of libdwarf" "$(find "$package" -iname '*libdwarf*')"

# The words may run over the end of a line in a comment.
stop "terms of the Apple Public Source License" "$(find "$package" -type f ! -name '*.a' -exec perl -0777 -ne \
    'print "$ARGV\n" if /Apple[\s*\/#]+Public[\s*\/#]+Source[\s*\/#]+Licen[sc]e|\bAPSL\b/' {} +)"
exit $failed
