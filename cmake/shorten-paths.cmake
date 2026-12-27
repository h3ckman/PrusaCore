# SPDX-License-Identifier: AGPL-3.0-only
#
# Makes the compiler write paths of source files, as __FILE__ gives them, without the folders in
# PRUSA_CORE_HIDDEN_FOLDERS: "src/libslic3r/src/libslic3r/Print.cpp" instead of a path that names
# the user who built it. For Clang and GCC.
#
# The core's CMakeLists.txt includes it. deps/deps-core.cmake hands it to every dependency as
# CMAKE_PROJECT_TOP_LEVEL_INCLUDES, because several recipes replace the compiler flags.

if (NOT PRUSA_CORE_HIDDEN_FOLDERS)
    message(FATAL_ERROR "PRUSA_CORE_HIDDEN_FOLDERS is empty: name the folders to leave out of paths")
endif ()
foreach (_folder IN LISTS PRUSA_CORE_HIDDEN_FOLDERS)
    add_compile_options("$<$<COMPILE_LANGUAGE:C,CXX,OBJC,OBJCXX>:-ffile-prefix-map=${_folder}/=>")
endforeach ()
