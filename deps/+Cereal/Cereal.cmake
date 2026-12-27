set(_cereal_find_root -DCMAKE_FIND_ROOT_PATH=/)
if (DEPS_CORE_ONLY)
    # With the whole disk as its root, a build for iOS finds the Mac's libraries.
    set(_cereal_find_root "")
endif ()

add_cmake_project(Cereal
    URL "https://github.com/USCiLab/cereal/archive/refs/tags/v1.3.2.zip"
    URL_HASH SHA256=e72c3fa8fe3d531247773e346e6824a4744cc6472a25cf9b30599cd52146e2ae
    CMAKE_ARGS
        -DJUST_INSTALL_CEREAL=ON
        -DSKIP_PERFORMANCE_COMPARISON=ON
        -DBUILD_TESTS=OFF
        ${_cereal_find_root}
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5
)
