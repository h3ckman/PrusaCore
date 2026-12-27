# SPDX-License-Identifier: AGPL-3.0-only
#
# MPFR for the core-only build: PrusaSlicer's version, with OrcaCore's configure and build
# lines. The compiler flags and the target come from GMP-core.cmake.

ExternalProject_Add(dep_MPFR
    EXCLUDE_FROM_ALL ON
    URL https://www.mpfr.org/mpfr-4.2.1/mpfr-4.2.1.tar.bz2
    URL_HASH SHA256=b9df93635b20e4089c29623b19420c4ac848a1b29df1cfd59f26cab0d2666aa0
    DOWNLOAD_DIR ${${PROJECT_NAME}_DEP_DOWNLOAD_DIR}/MPFR
    BUILD_IN_SOURCE ON
    CONFIGURE_COMMAND autoreconf -f -i &&
        env "CC=${CMAKE_C_COMPILER}" "CXX=${CMAKE_CXX_COMPILER}" "CFLAGS=${_gmp_ccflags}" "CXXFLAGS=${_gmp_ccflags}"
        ./configure ${_gmp_triples} --enable-shared=no --enable-static=yes
                    "--prefix=${${PROJECT_NAME}_DEP_INSTALL_PREFIX}"
                    "--with-gmp=${${PROJECT_NAME}_DEP_INSTALL_PREFIX}"
    # Only src/, the library and its headers: the manual would need makeinfo.
    BUILD_COMMAND make -j${DEP_CORE_MAKE_JOBS} -C src
    INSTALL_COMMAND make -C src install
)

set(DEP_MPFR_DEPENDS GMP)
