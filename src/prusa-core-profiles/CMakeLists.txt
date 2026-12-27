# SPDX-License-Identifier: AGPL-3.0-only
#
# Profiles, settings and STL files for programs that use the slicing core without the app.
# Compiles the few files of slic3r-shared that read them, where they are; nothing is copied.
# Can go once slic3r-shared is split, which src/CMakeLists.txt says is planned.

find_package(nlohmann_json 3.11 REQUIRED)
find_package(ryml CONFIG REQUIRED)
find_package(magic_enum REQUIRED)
find_package(LibBGCode REQUIRED COMPONENTS Core Binarize Convert)

set(_shared ${CMAKE_CURRENT_SOURCE_DIR}/../slic3r-shared)

set(_biz_files
    Config/ConfigJson
    Config/ConfigLegacy
    Config/ConfigLoad
    Config/ConfigSerialize
    Config/FeatureStructurizer
    Config/GCodeMetadataJson
    Config/HwConfigJson
    Config/SelectedPresetJson
    Config/Legacy/Config
    Config/Legacy/Point
    Config/Legacy/PrintConfig
    Config/Legacy/Thumbnails
    Preset/HwBundleEvaluator
    Preset/HwConfigEvaluator
    Preset/JsonUtils
    Preset/PresetCollectionEvaluator
    Preset/PresetEvaluator
    Preset/PresetMatchRuleFactor
    Preset/ValueMapBuilder
    Preset/IO/BundleLoader
    Preset/IO/BundlePaths
    Preset/IO/HwConfigLoader
    Preset/IO/PresetLoader
    Preset/IO/PresetMetadataLegacyLoader
    Yaml/Yaml
    Yaml/YamlAdapterRyml
    Yaml/YamlSlic3rTypes
    JsonValueJson
    ProjectMetadataJson
    Format/STL
)
list(TRANSFORM _biz_files PREPEND ${_shared}/src/Slic3r/Biz/)
list(TRANSFORM _biz_files APPEND .cpp)

add_library(prusa_core_profiles STATIC
    ${_biz_files}
    # 3.0's codes for errors, warnings and progress, as sentences.
    ${_shared}/src/Slic3r/App/DisplayStrings.cpp
    src/EnglishStrings.cpp
)

target_include_directories(prusa_core_profiles
    PUBLIC
        $<BUILD_INTERFACE:${_shared}/include>
        # Some of the headers that callers need are in slic3r-shared's private folder.
        $<BUILD_INTERFACE:${_shared}/src>
        # KeyCode.hpp alone, which Yaml's types name.
        $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/../slic3r-platform/include>
        # I18N.hpp alone. The library that translates isn't built: see src/EnglishStrings.cpp.
        $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/../slic3r-biz-i18n/include>
    PRIVATE
        # An empty yaml-cpp/exceptions.h: SelectedPresetJson.cpp includes it and uses nothing.
        shim
)
target_compile_definitions(prusa_core_profiles PUBLIC SLIC3R_YAML_RYML)

target_link_libraries(prusa_core_profiles PUBLIC
    libslic3r
    slic3r-base
    slic3r-domain
    slic3r-biz-algorithms
    slic3r-biz-parser
    localesutils
    ankerl
    boost_libs
    LibBGCode::bgcode_core
    LibBGCode::bgcode_binarize
    TBB::tbb
    cereal::cereal
    fmt::fmt
    magic_enum::magic_enum
    nlohmann_json::nlohmann_json
    ryml::ryml
)
