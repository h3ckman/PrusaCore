# SPDX-License-Identifier: AGPL-3.0-only
#
# core_check: lists printers, prints settings and slices a cube, with nothing but the slicing
# core. On its own, this folder is a project that uses the installed package:
#   cmake -S tests/core -B <build folder> -DCMAKE_PREFIX_PATH=<package folder>
# For iOS, add -DCMAKE_FIND_ROOT_PATH=<package folder> and the usual iOS settings.
cmake_minimum_required(VERSION 3.24)

if (CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
    project(core_check CXX)
    find_package(PrusaCore CONFIG REQUIRED)
    set(_core PrusaCore::libslic3r PrusaCore::prusa_core_profiles)
    set(_exclude "")
else ()
    set(_core libslic3r prusa_core_profiles)
    set(_exclude EXCLUDE_FROM_ALL)
endif ()

add_executable(core_check ${_exclude} core_check.cpp)
target_compile_features(core_check PRIVATE cxx_std_20)
target_link_libraries(core_check PRIVATE ${_core})
# A plain program on iOS too, which the simulator can run without an app around it.
set_target_properties(core_check PROPERTIES MACOSX_BUNDLE OFF)
