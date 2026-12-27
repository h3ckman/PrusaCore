# SPDX-License-Identifier: AGPL-3.0-only
#
# The program behind convert.py. Not part of "all": only a new conversion needs it.
add_executable(convert_legacy_settings EXCLUDE_FROM_ALL
    convert_legacy_settings.cpp
    # The writer, which the core has no use for.
    ${CMAKE_SOURCE_DIR}/src/slic3r-shared/src/Slic3r/Biz/Preset/IO/PresetSaver.cpp
)
target_link_libraries(convert_legacy_settings PRIVATE prusa_core_profiles)
