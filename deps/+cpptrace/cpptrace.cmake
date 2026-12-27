set(_cpptrace_symbols -DCPPTRACE_USE_EXTERNAL_ZSTD=ON -DCPPTRACE_USE_EXTERNAL_LIBDWARF=ON)
if (DEPS_CORE_ONLY)
    # libdwarf holds a file under Apple's license, which doesn't go with the GPL. The system
    # finds the functions of a trace too, but no source files and lines.
    set(_cpptrace_symbols -DCPPTRACE_GET_SYMBOLS_WITH_LIBDL=ON)
endif ()

add_cmake_project(cpptrace
    URL "https://github.com/jeremy-rifkin/cpptrace/archive/refs/tags/v1.0.4.zip"
    URL_HASH SHA256=3fca735735cd74d646833f86112223f8aceb965055c8f96686a41d85948b50ba
    PATCH_COMMAND ${PATCH_CMD} ${CMAKE_CURRENT_LIST_DIR}/cpptrace.patch
    CMAKE_ARGS
        ${_cpptrace_symbols}
)

set(DEP_cpptrace_DEPENDS zstd libdwarf)
if (DEPS_CORE_ONLY)
    set(DEP_cpptrace_DEPENDS "")
endif ()
