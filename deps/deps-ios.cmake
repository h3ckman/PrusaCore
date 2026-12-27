# SPDX-License-Identifier: AGPL-3.0-only
#
# iOS (device and simulator) settings for the dependency build, from CMake's own iOS support
# (no toolchain file). Included from deps-core.cmake: only the slicing core is built for iOS.
# One slice per build folder:
#   -DCMAKE_SYSTEM_NAME=iOS
#   -DCMAKE_OSX_SYSROOT=iphoneos | iphonesimulator
#   -DCMAKE_OSX_ARCHITECTURES=arm64
#   -DCMAKE_OSX_DEPLOYMENT_TARGET=<minimum iOS version>
#
# From OrcaCore (https://github.com/h3ckman/OrcaCore), which adapted it from
# https://github.com/angelo-hub/orcaslicer.

if (NOT CMAKE_OSX_SYSROOT)
    message(FATAL_ERROR "iOS deps: set CMAKE_OSX_SYSROOT to iphoneos or iphonesimulator")
endif ()

list(LENGTH CMAKE_OSX_ARCHITECTURES _ios_arch_len)
if (NOT _ios_arch_len EQUAL 1)
    message(FATAL_ERROR "iOS deps: CMAKE_OSX_ARCHITECTURES must name exactly one architecture (got '${CMAKE_OSX_ARCHITECTURES}')")
endif ()

# CMake leaves the processor's name empty for iOS, and OpenVDB's recipe compares it.
set(CMAKE_SYSTEM_PROCESSOR "${CMAKE_OSX_ARCHITECTURES}")

# project() resolves a sysroot name such as "iphoneos" to the SDK's path; GMP and MPFR need the
# path itself for -isysroot.
if (IS_DIRECTORY "${CMAKE_OSX_SYSROOT}")
    set(DEPS_IOS_SDK_PATH "${CMAKE_OSX_SYSROOT}")
else ()
    execute_process(
        COMMAND xcrun --sdk ${CMAKE_OSX_SYSROOT} --show-sdk-path
        OUTPUT_VARIABLE DEPS_IOS_SDK_PATH
        OUTPUT_STRIP_TRAILING_WHITESPACE
        RESULT_VARIABLE _xcrun_result
    )
    if (NOT _xcrun_result EQUAL 0 OR NOT IS_DIRECTORY "${DEPS_IOS_SDK_PATH}")
        message(FATAL_ERROR "iOS deps: could not resolve SDK '${CMAKE_OSX_SYSROOT}' with xcrun")
    endif ()
endif ()

if (DEPS_IOS_SDK_PATH MATCHES "iPhoneSimulator")
    set(_ios_min_version_flag "-mios-simulator-version-min=${DEP_OSX_TARGET}")
else ()
    set(_ios_min_version_flag "-miphoneos-version-min=${DEP_OSX_TARGET}")
endif ()

# Flags for the recipes that do not go through CMake (GMP, MPFR).
set(DEPS_IOS_TARGET_FLAGS "-arch ${CMAKE_OSX_ARCHITECTURES} -isysroot ${DEPS_IOS_SDK_PATH} ${_ios_min_version_flag}")

# ExternalProject does not forward CMAKE_SYSTEM_NAME. CMake's iOS support sets the
# CMAKE_FIND_ROOT_PATH_MODE_* variables to ONLY, which would hide the dependency prefix from
# find_package; BOTH keeps it visible, and CMAKE_IGNORE_PREFIX_PATH keeps the Mac's own out.
list(APPEND DEP_CMAKE_OPTS
    "-DCMAKE_SYSTEM_NAME=iOS"
    "-DCMAKE_SYSTEM_PROCESSOR=${CMAKE_SYSTEM_PROCESSOR}"
    "-DCMAKE_FIND_ROOT_PATH=${${PROJECT_NAME}_DEP_INSTALL_PREFIX}"
    "-DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=BOTH"
    "-DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH"
    "-DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH"
    "-DCMAKE_MACOSX_BUNDLE=OFF"
)

message(STATUS "iOS deps: sdk=${DEPS_IOS_SDK_PATH} arch=${CMAKE_OSX_ARCHITECTURES} min=${DEP_OSX_TARGET}")
