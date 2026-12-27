#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
#
# Checks that a release tag is right, since a pushed one can't be moved:
#
#   GITHUB_REPOSITORY=<our repository> tools/check_release_tag.sh <tag> <commit>
#
# - The tag is core-v<PrusaSlicer version>-r<n>, with the version in version.inc.
# - The commit builds on PrusaSlicer's own tag for that version.
# - The commit is on our branch core/<PrusaSlicer tag>.
# Asks GitHub with gh, which reads GH_TOKEN.
set -euo pipefail
[ $# = 2 ] || { echo "usage: $0 <tag> <commit>" >&2; exit 2; }
tag=$1 commit=$2
fail() { echo "error: $*" >&2; exit 1; }

version=$(sed -n 's/^set(SLIC3R_VERSION "\(.*\)")/\1/p' "$(dirname "$0")/../version.inc")
[ -n "$version" ] || fail "no SLIC3R_VERSION in version.inc"
upstream=version_$version
number=${tag#"core-v$version-r"}
[[ "$tag" == "core-v$version-r$number" && "$number" =~ ^[1-9][0-9]*$ ]] ||
    fail "the tag $tag isn't core-v$version-r<n>, for PrusaSlicer $version"

# How the commit relates to a tag or branch: ahead, behind, identical or diverged.
relation() { gh api "repos/$1/compare/$2...$commit" --jq .status; }

status=$(relation prusa3d/PrusaSlicer "$upstream") || fail "GitHub can't compare $commit with PrusaSlicer's $upstream"
[ "$status" = ahead ] || fail "$commit doesn't build on PrusaSlicer's $upstream (GitHub says: $status)"

status=$(relation "$GITHUB_REPOSITORY" "core%2F$upstream") || fail "GitHub can't compare $commit with our branch core/$upstream"
[[ "$status" == identical || "$status" == behind ]] ||
    fail "$commit isn't on our branch core/$upstream (GitHub says: $status)"
echo "$tag is right: $commit is on core/$upstream"
