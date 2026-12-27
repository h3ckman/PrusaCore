# SPDX-License-Identifier: AGPL-3.0-only
#
# GMP for the core-only build. The configure and build lines, the patch and the version are
# OrcaCore's. GMP 6.2.1, which GMP.cmake builds, uses a register on arm64 that Apple reserves:
# https://github.com/OrcaSlicer/OrcaSlicer/pull/16686

set(_gmp_ccflags "-O2 -DNDEBUG -fPIC -DPIC -Wall -Wmissing-prototypes -Wpointer-arith -pedantic -fomit-frame-pointer -fno-common")
set(_gmp_triples "")
set(_gmp_assembly "")

string(REPLACE "arm64" "aarch64" _gmp_host_cpu "${CMAKE_HOST_SYSTEM_PROCESSOR}")
if (CMAKE_SYSTEM_NAME STREQUAL "iOS")
    # The build triple carries the host's Darwin version, so that it differs from the target's
    # and configure cross-compiles: a program built for iOS cannot run on the Mac. GMP's
    # assembly is written for macOS, so it is left out.
    string(REGEX MATCH "^[0-9]+" _gmp_darwin "${CMAKE_HOST_SYSTEM_VERSION}")
    set(_gmp_ccflags "${_gmp_ccflags} ${DEPS_IOS_TARGET_FLAGS}")
    set(_gmp_triples "--build=${_gmp_host_cpu}-apple-darwin${_gmp_darwin}" "--host=aarch64-apple-darwin")
    set(_gmp_assembly --disable-assembly)
elseif (APPLE)
    if (CMAKE_OSX_ARCHITECTURES AND NOT CMAKE_OSX_ARCHITECTURES STREQUAL CMAKE_HOST_SYSTEM_PROCESSOR)
        message(FATAL_ERROR "GMP: build the core for ${CMAKE_OSX_ARCHITECTURES} on a Mac with that processor (this one is ${CMAKE_HOST_SYSTEM_PROCESSOR})")
    endif ()
    set(_gmp_ccflags "${_gmp_ccflags} -mmacosx-version-min=${DEP_OSX_TARGET}")
    set(_gmp_triples "--build=${_gmp_host_cpu}-apple-darwin")
endif ()

ExternalProject_Add(dep_GMP
    EXCLUDE_FROM_ALL ON
    URL https://ftp.gnu.org/gnu/gmp/gmp-6.3.0.tar.xz
        https://gmplib.org/download/gmp/gmp-6.3.0.tar.xz
    URL_HASH SHA256=a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898
    DOWNLOAD_DIR ${${PROJECT_NAME}_DEP_DOWNLOAD_DIR}/GMP
    PATCH_COMMAND git apply --verbose ${CMAKE_CURRENT_LIST_DIR}/0001-GMP_GCC15.patch
    BUILD_IN_SOURCE ON
    CONFIGURE_COMMAND env "CC=${CMAKE_C_COMPILER}" "CXX=${CMAKE_CXX_COMPILER}" "CFLAGS=${_gmp_ccflags}" "CXXFLAGS=${_gmp_ccflags}"
        ./configure ${_gmp_triples} ${_gmp_assembly} --enable-shared=no --enable-cxx=yes --enable-static=yes
                    "--prefix=${${PROJECT_NAME}_DEP_INSTALL_PREFIX}"
    # Without makeinfo, which not every Mac has: the core needs no manual.
    BUILD_COMMAND make -j${DEP_CORE_MAKE_JOBS} MAKEINFO=true
    INSTALL_COMMAND make install MAKEINFO=true
)
