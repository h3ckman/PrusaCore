# PrusaCore

PrusaSlicer's slicing engine without the desktop app, built for the iPhone, the iOS Simulator and the Mac.

> [!IMPORTANT]
> **This is a fork of [PrusaSlicer](https://github.com/prusa3d/PrusaSlicer), not PrusaSlicer itself. It isn't affiliated with or endorsed by Prusa Research.** For the app, go to [PrusaSlicer's releases](https://github.com/prusa3d/PrusaSlicer/releases).

It lets an app slice with PrusaSlicer's engine on platforms that the desktop app doesn't cover. It was made for [SlicerKit](https://github.com/h3ckman/SlicerKit), an open-source slicing library for Swift, and anyone can use it.

- **Added:** a build of the slicing core alone, for iOS and macOS; a package that other projects find with CMake; a small library that reads PrusaSlicer's profiles without the app; and [profiles for the Creality Ender-3 Pro](tools/creality/presets/prusacore), converted from [Prusa's own for PrusaSlicer 2](https://github.com/prusa3d/PrusaSlicer-settings).
- **Not built or released here:** the desktop app. Its source is left as it is. Our changes to PrusaSlicer's build and code take effect only with our own options (`DEPS_CORE_ONLY` and `PRUSA_CORE_ONLY`, always on for iOS).
- **Unchanged:** slicing. It's PrusaSlicer's code, with PrusaSlicer's versions of the libraries. The one exception is GMP: 6.3.0 instead of 6.2.1, which uses a processor register that Apple reserves.

## Versions

PrusaCore follows PrusaSlicer's `master` branch at the versions that Prusa tags, betas included. The first is [3.0.0-beta1](https://github.com/prusa3d/PrusaSlicer/releases/tag/version_3.0.0-beta1).

A release `core-v<version>-r<n>` is PrusaSlicer's tag `version_<version>` plus our commits, which its notes list. `r<n>` counts our builds of the same PrusaSlicer version. A release is marked as a pre-release for as long as PrusaSlicer's is one.

## Use a release

[Each release](https://github.com/h3ckman/PrusaCore/releases) has one archive per platform, with its SHA-256 beside it: `PrusaCore-<version>-ios-device.tar.xz`, `…-ios-simulator.tar.xz` and `…-macos-arm64.tar.xz`. All are for arm64, from iOS 17 and macOS 14, and every library in them is static.

Unpack one anywhere. It has every library it needs, and stops with an error if your project takes one of them from somewhere else, such as Homebrew. Only zlib, bzip2 and iconv come from the system. Then, in CMake:

```cmake
find_package(PrusaCore CONFIG REQUIRED)
target_link_libraries(my_app PRIVATE PrusaCore::libslic3r PrusaCore::prusa_core_profiles)
# PrusaCore_DATA_DIR holds the profiles, in presets/.
```

Configure with the unpacked folder:

```bash
cmake -S . -B build -DCMAKE_PREFIX_PATH=<folder>
```

For iOS, CMake looks for packages only below its root path, so the folder goes there too:

```bash
cmake -S . -B build -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 -DCMAKE_PREFIX_PATH=<folder> -DCMAKE_FIND_ROOT_PATH=<folder>
```

[`tests/core`](tests/core) is a complete example. It lists printers, prints settings and slices a cube. The core's C++ interface changes between PrusaSlicer versions, so put one of your own around it.

## Build it

You need a Mac with Xcode, and CMake, Ninja, autoconf, automake and libtool:

```bash
brew install cmake ninja autoconf automake libtool
```

Then, in a clone of this repo:

```bash
./build_core.sh -P macos -a -o ../prusa-core-build
./build_core.sh -P ios -a -o ../prusa-core-build
```

The first command builds one slice, `arm64`. The second builds two, `device` and `simulator`; `-p simulator` picks one. Each ends in `../prusa-core-build/<slice>/package`, and `-a` also packs it as an archive. The script downloads the source of 27 libraries the first time, about 340 MB. `./build_core.sh -h` lists the options.

The package is checked at the end. The build stops if a library is for the wrong platform or processor, if a license is missing, if a file names a folder of your Mac, or if code is in it that PrusaCore may not pass on. `tools/test_package.sh <unpacked archive>` then uses a macOS archive the way your project would: it builds `tests/core`, also as an Xcode project, and slices a cube. For an iOS archive, add `device` or `simulator`: it only builds the Xcode project then.

To build the PrusaSlicer app instead, see [PrusaSlicer's own guide](doc/Build.md).

## Problems

If the core doesn't build, install, link or slice as it should, [open an issue here](https://github.com/h3ckman/PrusaCore/issues/new/choose). If the PrusaSlicer app does the same thing, it belongs in [PrusaSlicer's issues](https://github.com/prusa3d/PrusaSlicer/issues).

## License

PrusaSlicer is licensed under the [GNU Affero General Public License, version 3](LICENSE), and so are our changes. An app that links this core has to meet its terms too.

PrusaSlicer is by [Prusa Research and its contributors](AUTHORS.md), and is based on [Slic3r](https://github.com/Slic3r/Slic3r) by Alessandro Ranellucci and the RepRap community. Each package carries the license of every library in it, in `share/licenses/`. [`licenses/`](licenses/README.md) explains where they come from.
