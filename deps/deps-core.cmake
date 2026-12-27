# SPDX-License-Identifier: AGPL-3.0-only
#
# The dependencies of the slicing core alone. Included from CMakeLists.txt when DEPS_CORE_ONLY
# is on, before the packages are looked up. zlib comes from the system.

set(_core_packages
    # Geometry and numbers
    Boost TBB Eigen CGAL GMP MPFR NLopt Qhull Cereal
    # Volumes (organic supports) and compression. No OpenEXR and no Imath: OpenVDB is built
    # without them and has its own half-size number.
    OpenVDB Blosc zstd libdeflate
    # G-code and pictures
    LibBGCode heatshrink PNG JPEG NanoSVG
    # Mixed filament colors
    prusa_fdm_mixer
    # Text, data and logs
    fmt spdlog expected magic_enum json ryml
    # Internal checks. No libdwarf: see +cpptrace/cpptrace.cmake.
    LibAssert cpptrace
)

set(${PROJECT_NAME}_SELECT_ALL OFF CACHE BOOL "Choose all external projects to be built." FORCE)
foreach (_package IN LISTS _core_packages)
    set(${PROJECT_NAME}_SELECT_${_package} ON CACHE BOOL "Select package ${_package} to be built." FORCE)
endforeach ()

# Homebrew, MacPorts and /usr/local hold libraries that the package's users don't have. Hiding
# their folders hides Ninja too when it lives there, so its path goes along.
list(APPEND DEP_CMAKE_OPTS
    "-DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew$<SEMICOLON>/usr/local$<SEMICOLON>/opt/local"
    "-DCMAKE_MAKE_PROGRAM=${CMAKE_MAKE_PROGRAM}"
)

# The libraries keep paths of their source files for error messages: without this Mac's folders.
list(APPEND DEP_CMAKE_OPTS
    "-DCMAKE_PROJECT_TOP_LEVEL_INCLUDES=${CMAKE_CURRENT_LIST_DIR}/../cmake/shorten-paths.cmake"
    "-DPRUSA_CORE_HIDDEN_FOLDERS=${CMAKE_CURRENT_BINARY_DIR}"
)

# For the recipes that call make themselves (GMP, MPFR): as many jobs as the other packages get.
set(DEP_CORE_MAKE_JOBS "${DEP_MAX_THREADS}")
if (NOT DEP_CORE_MAKE_JOBS)
    ProcessorCount(DEP_CORE_MAKE_JOBS)
endif ()

if (CMAKE_SYSTEM_NAME STREQUAL "iOS")
    include(${CMAKE_CURRENT_LIST_DIR}/deps-ios.cmake)
endif ()
