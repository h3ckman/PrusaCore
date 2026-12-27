# SPDX-License-Identifier: AGPL-3.0-only
#
# Takes the paths of the machine that built them out of installed libraries, so that their
# folder can move:
#   cmake -DPREFIX=<folder> -P cmake/relocate-prefix.cmake
# - A CMake file that names a library of Apple's SDK by its full path gets its plain name.
# - One that names the folder it was installed into finds it from its own place instead.
# - gmp.h loses the SDK from its note of the flags it was built with.
if (NOT IS_DIRECTORY "${PREFIX}")
    message(FATAL_ERROR "No such folder: PREFIX=${PREFIX}")
endif ()

file(GLOB_RECURSE _files "${PREFIX}/lib/*.cmake" "${PREFIX}/share/*.cmake")
set(_fixed_prefix "set\\(_IMPORT_PREFIX \"(/[^\"]+)\"\\)")

# The files beside such a line use its folder too, so all of those come first.
set(_installed_into "")
foreach (_file IN LISTS _files)
    file(READ "${_file}" _text)
    if (_text MATCHES "${_fixed_prefix}")
        list(APPEND _installed_into "${CMAKE_MATCH_1}")
    endif ()
endforeach ()
list(REMOVE_DUPLICATES _installed_into)

foreach (_file IN LISTS _files)
    file(READ "${_file}" _text)
    set(_before "${_text}")
    get_filename_component(_folder "${_file}" DIRECTORY)
    file(RELATIVE_PATH _up "${_folder}" "${PREFIX}")
    string(REGEX REPLACE "/$" "" _up "${_up}")
    string(REGEX REPLACE "${_fixed_prefix}"
        "get_filename_component(_IMPORT_PREFIX \"\${CMAKE_CURRENT_LIST_DIR}/${_up}\" ABSOLUTE)" _text "${_text}")
    foreach (_old IN LISTS _installed_into)
        string(REPLACE "${_old}/" "\${_IMPORT_PREFIX}/" _text "${_text}")
    endforeach ()
    string(REGEX REPLACE "[^;\" $<>:]*\\.sdk/usr/lib/lib([A-Za-z0-9_+.-]+)\\.tbd" "\\1" _text "${_text}")
    if (NOT _text STREQUAL _before)
        file(WRITE "${_file}" "${_text}")
    endif ()
endforeach ()

file(READ "${PREFIX}/include/gmp.h" _before)
string(REGEX REPLACE " -isysroot [^ \"]+" "" _text "${_before}")
if (NOT _text STREQUAL _before)
    file(WRITE "${PREFIX}/include/gmp.h" "${_text}")
endif ()
