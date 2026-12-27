#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
#
# Tests check_release_tag.sh with a stand-in for gh: tools/test_check_release_tag.sh
set -euo pipefail
tools=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failed=0
version=$(sed -n 's/^set(SLIC3R_VERSION "\(.*\)")/\1/p' "$tools/../version.inc")

# Answers how the commit relates to PrusaSlicer's tag and to our branch; nothing fails, as for
# a branch that isn't there.
cat > "$work/gh" <<'GH'
#!/bin/bash
case "$2" in
    "repos/prusa3d/PrusaSlicer/compare/version_$VERSION...abc123") answer=$ON_TAG ;;
    "repos/somebody/PrusaCore/compare/core%2Fversion_$VERSION...abc123") answer=$ON_BRANCH ;;
    *) echo "unexpected: $*" >&2; exit 2 ;;
esac
[ -n "$answer" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
echo "$answer"
GH
chmod +x "$work/gh"
export PATH="$work:$PATH" VERSION="$version" GITHUB_REPOSITORY=somebody/PrusaCore

# expect <what> <0 or 1> <text in the output> <tag> <on PrusaSlicer's tag> <on our branch>
expect() {
    local what=$1 want=$2 text=$3 got=0 out
    out=$(ON_TAG=$5 ON_BRANCH=$6 "$tools/check_release_tag.sh" "$4" abc123 2>&1) || got=1
    if [ "$got" = "$want" ] && [[ "$out" == *"$text"* ]]; then
        echo "ok: $what"
    else
        echo "FAILED: $what: exit code $got, expected $want and \"$text\". It said: $out"
        failed=1
    fi
}

expect "accepts the newest commit of the branch" 0 "" "core-v$version-r1" ahead identical
expect "accepts an earlier commit of the branch" 0 "" "core-v$version-r12" ahead behind
for tag in "core-v$version-r1-junk" "core-v$version-r" "core-v$version-r0" "core-v$version-r1.2" "core-v$version" "core-v9.9.9-r1" "xcore-v$version-r1"; do
    expect "stops at the tag $tag" 1 "core-v$version-r<n>" "$tag" ahead identical
done
expect "stops at a commit without PrusaSlicer's" 1 "version_$version" "core-v$version-r1" diverged identical
expect "stops at a commit that isn't on the branch" 1 "core/version_$version" "core-v$version-r1" ahead ahead
expect "stops when there is no such branch" 1 "core/version_$version" "core-v$version-r1" ahead ""

exit $failed
