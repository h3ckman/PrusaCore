# SPDX-License-Identifier: AGPL-3.0-only
#
# Installs a PRUSA_CORE_ONLY build as a CMake package that works from any folder: the slicing
# core, the bundled libraries it links, their headers, the profiles and the find modules.
# build_core.sh installs it over a copy of the dependencies. A program then needs only that:
#   find_package(PrusaCore CONFIG REQUIRED)      # with CMAKE_PREFIX_PATH=<package folder>
#   target_link_libraries(app PRIVATE PrusaCore::libslic3r PrusaCore::prusa_core_profiles)
# For iOS it also needs CMAKE_FIND_ROOT_PATH=<package folder>: CMake looks nowhere else then.
include(GNUInstallDirs)
include(CMakePackageConfigHelpers)

set(_core_targets
    libslic3r prusa_core_profiles
    slic3r-base slic3r-domain slic3r-domain-types slic3r-biz-algorithms slic3r-biz-cgal-algorithms
    slic3r-biz-parser slic3r-gcode-reader libpgcode slic3r-jthread
    admesh agg ankerl clipper clipper_z fastfloat glu-libtess int128 libigl localesutils miniz
    miniz_static qoi semver stb_dxt stb_image
    boost_headeronly boost_libs libcereal qhull)
set(_core_include "${CMAKE_INSTALL_INCLUDEDIR}/PrusaCore")
set(_core_cmake "${CMAKE_INSTALL_LIBDIR}/cmake/PrusaCore")
set(_core_data "${CMAKE_INSTALL_DATADIR}/PrusaSlicer")

# Programs get the defines that the core was compiled with, which CMakeLists.txt sets for whole
# folders, and its C++ version. char is signed on every platform there.
get_directory_property(_defines DIRECTORY "${PROJECT_SOURCE_DIR}/src/libslic3r" COMPILE_DEFINITIONS)
target_compile_definitions(libslic3r INTERFACE ${_defines})
target_compile_options(libslic3r INTERFACE -fsigned-char)
target_compile_features(libslic3r INTERFACE cxx_std_20)

# The include folders of the targets name the source and the build. Installed, they are below
# include/PrusaCore, by the same path.
set(_core_headers "")
foreach (_target IN LISTS _core_targets)
    foreach (_property IN ITEMS INTERFACE_INCLUDE_DIRECTORIES INTERFACE_SYSTEM_INCLUDE_DIRECTORIES)
        get_target_property(_folders ${_target} ${_property})
        if (NOT _folders)
            continue()
        endif ()
        set(_both "")
        foreach (_folder IN LISTS _folders)
            string(REGEX REPLACE "^\\$<BUILD_INTERFACE:(.*)>$" "\\1" _folder "${_folder}")
            cmake_path(NORMAL_PATH _folder)
            cmake_path(IS_PREFIX PROJECT_BINARY_DIR "${_folder}" _built)
            cmake_path(IS_PREFIX PROJECT_SOURCE_DIR "${_folder}" _source)
            if (_built)
                cmake_path(RELATIVE_PATH _folder BASE_DIRECTORY "${PROJECT_BINARY_DIR}" OUTPUT_VARIABLE _path)
                set(_path "build/${_path}")
            elseif (_source)
                cmake_path(RELATIVE_PATH _folder BASE_DIRECTORY "${PROJECT_SOURCE_DIR}" OUTPUT_VARIABLE _path)
            else ()
                message(FATAL_ERROR "${_target} uses headers outside the source and the build: ${_folder}")
            endif ()
            string(REGEX REPLACE "/$" "" _path "${_path}")
            list(APPEND _both "$<BUILD_INTERFACE:${_folder}>" "$<INSTALL_INTERFACE:${_core_include}/${_path}>")
            list(APPEND _core_headers "${_folder}|${_path}")
        endforeach ()
        set_target_properties(${_target} PROPERTIES ${_property} "${_both}")
    endforeach ()
endforeach ()

install(TARGETS ${_core_targets} EXPORT PrusaCoreTargets
    ARCHIVE DESTINATION ${CMAKE_INSTALL_LIBDIR}/PrusaCore)
install(EXPORT PrusaCoreTargets NAMESPACE PrusaCore:: DESTINATION ${_core_cmake})

list(REMOVE_DUPLICATES _core_headers)
foreach (_pair IN LISTS _core_headers)
    string(REGEX MATCH "^(.*)\\|(.*)$" _ "${_pair}")
    set(_folder "${CMAKE_MATCH_1}")
    set(_path "${CMAKE_MATCH_2}")
    set(_only "")
    if (_path STREQUAL "bundled_deps/libigl")
        # The one file of libigl that the core's headers use. Others have terms of their own,
        # igl/ply.h among them.
        install(FILES "${_folder}/igl/Hit.h" DESTINATION "${_core_include}/${_path}/igl")
        continue()
    elseif (_path MATCHES "^src/slic3r-shared/")
        # Only what prusa_core_profiles compiles is here.
        set(_only REGEX "/Slic3r/App/[^/]+/" EXCLUDE)
    elseif (_path STREQUAL "src/slic3r-platform/include")
        install(FILES "${_folder}/Slic3r/App/Platform/KeyCode.hpp" DESTINATION "${_core_include}/${_path}/Slic3r/App/Platform")
        continue()
    endif ()
    install(DIRECTORY "${_folder}/" DESTINATION "${_core_include}/${_path}"
        FILES_MATCHING PATTERN "*.h" PATTERN "*.hpp" PATTERN "*.inl" PATTERN "*.ipp" PATTERN ".*" EXCLUDE ${_only})
endforeach ()

# The modules that find the dependencies the way this build did.
install(FILES
    cmake/modules/FindBlosc.cmake
    cmake/modules/FindNLopt.cmake
    cmake/modules/FindOpenVDB.cmake
    cmake/modules/OpenVDBUtils.cmake
    DESTINATION ${_core_cmake}/modules)
configure_package_config_file(cmake/modules/PrusaCoreConfig.cmake.in
    "${PROJECT_BINARY_DIR}/PrusaCoreConfig.cmake" INSTALL_DESTINATION ${_core_cmake})
string(REGEX MATCH "^[0-9.]+" _version "${SLIC3R_VERSION}")
write_basic_package_version_file("${PROJECT_BINARY_DIR}/PrusaCoreConfigVersion.cmake"
    VERSION "${_version}" COMPATIBILITY ExactVersion)
install(FILES "${PROJECT_BINARY_DIR}/PrusaCoreConfig.cmake" "${PROJECT_BINARY_DIR}/PrusaCoreConfigVersion.cmake"
    DESTINATION ${_core_cmake})

# Prusa's profiles, without the pictures and bed models of the app, and ours. Ours aren't in
# resources/, because the app installs and loads everything there. Hidden files, such as Finder's
# .DS_Store, stay out here and above.
install(DIRECTORY resources/presets/prusa-research-fff tools/creality/presets/prusacore
    DESTINATION ${_core_data}/presets PATTERN "assets" EXCLUDE PATTERN ".*" EXCLUDE)

install(FILES LICENSE AUTHORS.md DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/PrusaSlicer)
# For bundled_deps/ without a license file, and for other people's code in PrusaSlicer's files.
install(DIRECTORY licenses/ DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses FILES_MATCHING PATTERN "*.txt")
install(FILES bundled_deps/miniz/LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/miniz)
install(FILES bundled_deps/agg/agg/copying DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/agg)
