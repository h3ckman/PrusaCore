#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
#
# Checks that no file of a package names a folder of the Mac that built it:
#
#   tools/check_paths.sh <package> [<folder of the build>...]
#
# A path in an error message inside a library names the user. A Homebrew path means that a
# library or header came from there. /usr/local and /opt/local aren't looked for: CGAL's find
# modules search them on every Mac.
set -euo pipefail
[ $# -ge 1 ] || { echo "usage: $0 <package> [<folder of the build>...]" >&2; exit 2; }
package=$1
shift

patterns=(-e /Applications/ -e /Users/ -e /opt/homebrew)
for folder in "$@"; do patterns+=(-e "$folder/"); done
status=0
# grep exits with 1 when it finds nothing, and with 2 when it can't read a file.
found=$(LC_ALL=C grep -rlaF "${patterns[@]}" "$package") || status=$?
[ $status -le 1 ] || exit $status
if [ -n "$found" ]; then
    printf 'error: these files name folders of this Mac:\n%s\n' "$found" >&2
    exit 1
fi
