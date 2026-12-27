#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-only
#
# Builds PrusaSlicer's slicing core and the libraries it needs for one platform, without the
# desktop app, into a folder that another project can use from anywhere: it sets
# CMAKE_PREFIX_PATH to the folder and calls find_package(PrusaCore).
#
#   ./build_core.sh -P macos          # ./build_core.sh -h lists the options
#
# A platform builds one or more slices (an OS and CPU; iOS has device and simulator), each in
# its own folder:
#   <build root>/<slice>/deps      the dependencies (DEPS_CORE_ONLY), installed into
#                                  destdir/usr/local with their licenses
#   <build root>/<slice>/core      the build of the core (PRUSA_CORE_ONLY)
#   <build root>/<slice>/package   the result: the dependencies and the core, checked for
#                                  their platform, their licenses and paths of this Mac
# -a also packs it as <build root>/PrusaCore-<version>-<platform>-<slice>.tar.xz.
#
# Adding a platform is a case in platform_slices and slice_args below and, when its
# dependencies need settings of their own, deps/deps-<platform>.cmake (see deps-ios.cmake).
#
# Needs Xcode, and CMake, Ninja, and autoconf, automake and libtool for GMP and MPFR:
#   brew install cmake ninja autoconf automake libtool
#
# From OrcaCore's build_core.sh (https://github.com/h3ckman/OrcaCore).

set -eo pipefail
SECONDS=0

PLATFORM=""
SLICES=""
BUILD_TARGET="all"
MIN_OS=""
BUILD_CONFIG="Release"
BUILD_ROOT=""
ARCHIVE=0
JOBS="$(sysctl -n hw.ncpu)"

fail() { echo "error: $*" >&2; exit 1; }

# The slices a platform builds by default, and its minimum OS version.
platform_slices() {
    case "$PLATFORM" in
        ios ) ALL_SLICES="device simulator"; MIN_OS="${MIN_OS:-17.0}" ;;
        macos ) ALL_SLICES="arm64"; MIN_OS="${MIN_OS:-14.0}" ;;
        * ) fail "unknown platform '$PLATFORM' (ios, macos)" ;;
    esac
}

# The SDK of a slice and the CMake arguments that select its OS and CPU.
slice_args() {
    case "$PLATFORM/$1" in
        # iOS forces the core-only builds on; on macOS they are options, off for the app.
        ios/device )    SDK=iphoneos;        SLICE_ARGS=(-DCMAKE_SYSTEM_NAME=iOS) ;;
        ios/simulator ) SDK=iphonesimulator; SLICE_ARGS=(-DCMAKE_SYSTEM_NAME=iOS) ;;
        macos/arm64 )   SDK=macosx;          SLICE_ARGS=() ;;
        * ) fail "unknown slice '$1' for $PLATFORM ($ALL_SLICES)" ;;
    esac
    SLICE_ARGS+=(
        -DCMAKE_OSX_SYSROOT="$SDK"
        -DCMAKE_OSX_ARCHITECTURES=arm64
        -DCMAKE_OSX_DEPLOYMENT_TARGET="$MIN_OS"
    )
}

usage() {
    echo "Usage: ./build_core.sh -P <platform> [-d|-s] [-a] [-p <slice>|all] [-- CMAKE_ARGS...]"
    echo "   -P: Platform: ios or macos"
    echo "   -d: Build the dependencies only"
    echo "   -s: Build the slicing core and the package only (the dependencies must be built)"
    echo "   -a: Also pack each slice as <build root>/PrusaCore-<version>-<platform>-<slice>.tar.xz"
    echo "   -p: Slice: for ios, device or simulator; for macos, arm64; default all"
    echo "   -t: Minimum OS version; default 17.0 for ios, 14.0 for macos"
    echo "   -o: Build root, default ./cmake-build-core-<platform>. Each slice builds in <root>/<slice>"
    echo "   -c: CMake build configuration, default Release"
    echo "   -j: Number of parallel build jobs, default one per CPU core"
    echo "   -- CMAKE_ARGS...: passed last to both cmake configure steps"
}

while getopts ":P:dsap:t:o:c:j:h" opt; do
    case "$opt" in
        P ) PLATFORM="$OPTARG" ;;
        d ) BUILD_TARGET="deps" ;;
        s ) BUILD_TARGET="slicer" ;;
        a ) ARCHIVE=1 ;;
        p ) SLICES="$OPTARG" ;;
        t ) MIN_OS="$OPTARG" ;;
        o ) BUILD_ROOT="$OPTARG" ;;
        c ) BUILD_CONFIG="$OPTARG" ;;
        j ) JOBS="$OPTARG" ;;
        h ) usage; exit 0 ;;
        : ) fail "option -$OPTARG requires an argument" ;;
        * ) fail "unknown option -$OPTARG. CMake arguments must follow '--'." ;;
    esac
done
shift $((OPTIND - 1))
[[ "$1" == "--" ]] && shift
EXTRA_CMAKE_ARGS=("$@")

[[ -n "$PLATFORM" ]] || fail "name a platform with -P (ios or macos)"
[[ "$ARCHIVE" == 0 || "$BUILD_TARGET" != deps ]] || fail "-a packs the package, which -d doesn't build"
platform_slices
[[ -z "$SLICES" || "$SLICES" == "all" ]] && SLICES="$ALL_SLICES"

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_ROOT="${BUILD_ROOT:-$PROJECT_DIR/cmake-build-core-$PLATFORM}"
mkdir -p "$BUILD_ROOT"
BUILD_ROOT="$(cd "$BUILD_ROOT" && pwd)"
VERSION="$(sed -n 's/^set(SLIC3R_VERSION "\(.*\)")/\1/p' "$PROJECT_DIR/version.inc")"
[[ -n "$VERSION" ]] || fail "no SLIC3R_VERSION in version.inc"

# Flags in the environment are for the build machine (Homebrew often sets LDFLAGS and
# CPPFLAGS); CMake and the autotools recipes would apply them to the target.
unset CFLAGS CXXFLAGS CPPFLAGS LDFLAGS
# Boost's archive has names that CMake can't unpack without a UTF-8 locale.
export LC_ALL=en_US.UTF-8

for tool in cmake ninja autoreconf; do
    command -v "$tool" >/dev/null 2>&1 || fail "$tool not found (see the top of this script)"
done

# fail_if_code <folder> <part of a symbol> <what it is>: no library may hold that code.
fail_if_code() {
    local found
    found="$(find "$1" -name '*.a' -exec sh -c 'nm "$1" 2>/dev/null | grep "$2" >/dev/null' sh {} "$2" \; -print)"
    [[ -z "$found" ]] || fail "these libraries hold code of $3:"$'\n'"$found"
}

# Joins the dependencies and the core into one folder, and checks it.
make_package() {
    local prefix="$1" core="$2" package="$3" found
    mkdir "$package"
    # heatshrink's CMake files name its program. The other programs, and the files for other
    # build tools, only name folders of this Mac.
    rsync -a --include=/bin/heatshrink --exclude='/bin/*' --exclude='*.la' \
        --exclude=/lib/pkgconfig --exclude=/share/pkgconfig --exclude=/share/man --exclude=/share/info \
        "$prefix/" "$package/"
    cmake -DPREFIX="$package" -P "$PROJECT_DIR/cmake/relocate-prefix.cmake"
    cmake --install "$core" --prefix "$package" >/dev/null

    "$PROJECT_DIR/tools/collect_licenses.sh" check "$package"
    # It has Apple's names, but for the Mac's.
    "$PROJECT_DIR/tools/check_platform.sh" "${SDK/macosx/macos}" "$MIN_OS" "$package"
    # In the libraries too: a path in an error message names the user who built them.
    found="$(LC_ALL=C grep -rlaF -e /Applications/ -e /Users/ -e "$PROJECT_DIR/" -e "$BUILD_ROOT/" "$package" || true)"
    [[ -z "$found" ]] || fail "these files name folders of this Mac:"$'\n'"$found"
    # igl/ply.h has terms of its own: "do not sell the software".
    fail_if_code "$package" 3igl3ply "igl::ply"
    # Its source, https://www.lemoda.net/c/write-png/, says "All rights reserved".
    fail_if_code "$package" write_rgb_or_gray_to_file "PrusaSlicer's PNG writer"
}

for slice in $SLICES; do
    slice_args "$slice"
    SLICE_DIR="$BUILD_ROOT/$slice"
    PREFIX="$SLICE_DIR/deps/destdir/usr/local"
    PACKAGE="$SLICE_DIR/package"
    CMAKE_ARGS=(-G Ninja "${SLICE_ARGS[@]}" -DCMAKE_BUILD_TYPE="$BUILD_CONFIG")
    [[ "$BUILD_TARGET" == deps || ! -e "$PACKAGE" ]] || fail "$PACKAGE is there from an earlier build; remove it first"

    if [[ "$BUILD_TARGET" != "slicer" ]]; then
        echo "** Building the dependencies for $PLATFORM $slice in $SLICE_DIR/deps"
        cmake -S "$PROJECT_DIR/deps" -B "$SLICE_DIR/deps" "${CMAKE_ARGS[@]}" -DDEPS_CORE_ONLY=ON \
            -DPrusaSlicer_deps_DEP_DOWNLOAD_DIR="$BUILD_ROOT/DL_CACHE" -DDEP_MAX_THREADS="$JOBS" \
            "${EXTRA_CMAKE_ARGS[@]}"
        # One at a time: each builds with all the jobs.
        cmake --build "$SLICE_DIR/deps" --target deps -j 1
        # Now, while their sources are here: a prefix restored from a cache has no sources.
        "$PROJECT_DIR/tools/collect_licenses.sh" collect "$SLICE_DIR/deps" "$PREFIX"
    fi

    if [[ "$BUILD_TARGET" != "deps" ]]; then
        echo "** Building the slicing core for $PLATFORM $slice in $SLICE_DIR/core"
        [[ -d "$PREFIX" ]] || fail "no dependencies in $PREFIX; build them first (-d)"
        cmake -S "$PROJECT_DIR" -B "$SLICE_DIR/core" "${CMAKE_ARGS[@]}" -DPRUSA_CORE_ONLY=ON \
            -DCMAKE_PREFIX_PATH="$PREFIX" \
            -DCMAKE_FIND_ROOT_PATH="$PREFIX" \
            -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=BOTH \
            -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH \
            -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH \
            -DCMAKE_IGNORE_PREFIX_PATH="/opt/homebrew;/usr/local;/opt/local" \
            "${EXTRA_CMAKE_ARGS[@]}"
        cmake --build "$SLICE_DIR/core" -j "$JOBS"
        echo "** Making the package in $PACKAGE"
        make_package "$PREFIX" "$SLICE_DIR/core" "$PACKAGE"
    fi

    if [[ "$ARCHIVE" == "1" ]]; then
        archive="$BUILD_ROOT/PrusaCore-$VERSION-$PLATFORM-$slice.tar.xz"
        echo "** Packing $archive"
        # Without the name of this Mac's user, and without the "._" files for macOS's own marks.
        tar -C "$PACKAGE" --uid 0 --gid 0 --uname "" --gname "" --no-xattrs --no-mac-metadata \
            -cJf "$archive" .
        shasum -a 256 "$archive" | cut -d' ' -f1 > "$archive.sha256"
    fi
done

echo "Done in $((SECONDS / 60)) min $((SECONDS % 60)) s."
