## What is Oolite?

Oolite is an open source Elite clone on steroids. While it can run just like the original but on modern computers it can also be vastly modified through Oolite Expansion Packs.

- Homepage: https://oolite.space/
- Wiki: https://wiki.alioth.net/index.php/Oolite_Main_Page
- Forum: https://bb.oolite.space/
- Documentation: https://ooliteproject.github.io/oolite/

## What does it look like?

[![build-all](https://github.com/OoliteProject/oolite/actions/workflows/build-all.yaml/badge.svg)](https://github.com/OoliteProject/oolite/actions/workflows/build-all.yaml)
[![clang-format](https://img.shields.io/github/actions/workflow/status/OoliteProject/oolite/build-all.yaml?job=clang-format-check&label=clang-format)](https://github.com/OoliteProject/oolite/actions/workflows/build-all.yaml)

[![GitHub release](https://img.shields.io/github/release/OoliteProject/Oolite.svg)](https://github.com/OoliteProject/Oolite/releases/latest)

| Windows                                                                                                                                                                   | Linux                                                                                                                                                                                   | OSX                                                                                                                                                                                   |
|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| [![Github release](https://img.shields.io/github/downloads/OoliteProject/Oolite/latest/OoliteInstall-1.92.1-win.exe.svg)](https://github.com/OoliteProject/oolite/releases/latest) | [![Github release](https://img.shields.io/github/downloads/OoliteProject/Oolite/latest/oolite-1.92.1-x86_64.AppImage.svg)](https://github.com/OoliteProject/oolite/releases/latest)      |                 |
 [![Github release](https://img.shields.io/github/downloads/OoliteProject/Oolite/latest/OoliteInstall-1.92.1-win-test.exe.svg)](https://github.com/OoliteProject/oolite/releases/latest) | [![Github release](https://img.shields.io/github/downloads/OoliteProject/Oolite/latest/oolite_test-1.92.1-x86_64.AppImage.svg)](https://github.com/OoliteProject/oolite/releases/latest)         | OSX is not supported for v1.92 |
|[![Github release](https://img.shields.io/github/downloads/OoliteProject/Oolite/latest/Oolite-1.92.1-Deployment-to-Test-Release.exe.svg)](https://github.com/OoliteProject/oolite/releases/latest)                                                                                                                                                                           | [![Github release](https://img.shields.io/github/downloads/OoliteProject/Oolite/latest/space.oolite.Oolite-1.92.1-x86_64.flatpak.svg)](https://github.com/OoliteProject/oolite/releases/latest) |                                                                                                                                                                                       |
|                                                                                                                                                                           |    |                                                                                                                                                                                       |

![Oolite Screenshot](https://addons.oolite.space/i/gallery/oxp/large/another_commander-210210_LeavingCoriolisAgain.png)

Oolite can be heavily customized via expansions. These modify the gameplay, add ships, improve graphics - the
possibilities are almost endless:

![Oolite Customized](https://addons.oolite.space/i/gallery/oxp/large/another_commander_ViperNew02.png)

Please join the [Oolite Bulletin Board](https://bb.oolite.space/), a friendly community of Oolite fans
and developers!

## Installing Oolite

You can download the latest version from [here](https://github.com/OoliteProject/oolite/releases).

### Windows

The Windows NSIS installer is named `OoliteInstall-XXX-win.exe` where XXX is a version number.
Double click the downloaded file to run the installer.

### Linux

Linux has Flatpak and AppImage versions. The Flatpak is named `space.oolite.Oolite_XXX.flatpak`
where XXX is a version number. Many Linux package managers support Flatpak so you should be able to
double click the downloaded file to install it.

The AppImage is named `Oolite_XXX-x86_64.AppImage` where XXX is a version number. Download this
file to where you would like it stored, ./mk.sh it executable and run, for example by typing

```bash
chmod +x Oolite_XXX-x86_64.AppImage
./Oolite_XXX-x86_64.AppImage
```

## Playing Oolite

Information about playing Oolite can be found [here](https://ooliteproject.github.io/oolite/).

For more information, see also [oolite.space](http://www.oolite.space/) and
[Elite Wiki](http://wiki.alioth.net/index.php/Oolite_Main_Page).

## Building from Source

We welcome developers to work on Oolite! If you wish to build the project from source, please follow
the instructions below. Note that the scripts require sudo for activities like installing dependent
libraries built from source and for installing packages on some Linux distros. If you run into
difficulties, you can seek help on the [Oolite Bulletin Board](https://bb.oolite.space/).

API documentation is available [here](https://ooliteproject.github.io/oolite/api/html/index.html).

### Git

The Oolite source is available from GitHub. The first step is to install git if you don't already
have it installed as it is required to obtain and build Oolite. With Git installed, check out the
Oolite repository:

```bash
git clone --filter=blob:none https://github.com/OoliteProject/oolite.git
cd oolite
```

### Windows

After installing git and checking out the Oolite repository, double click `Run Me`
in ShellScripts/Windows or run in a command prompt:

```cmd
ShellScripts\Windows\setup.cmd
```

This will install MSYS2 which provides various MinGW environments. You will need to enter the
install location for MSYS2 and whether you want the Clang build (recommended) or GCC build.

The Clang build uses the UCRT64 environment, while the GCC build uses the MINGW64 environment.

### Linux

After installing git and checking out the Oolite repository, run the following 
to install required packages (you can replace sudo with other methods that escalate privileges if 
you prefer):

```bash
sudo ShellScripts/Linux/install_packages_root.sh
```

Next run the following to build the GNUstep libraries needed by Oolite:

```bash
ShellScripts/Linux/build_gnustep.sh
```

By default, the above command will install to $HOME/.local, but you can supply an argument system or build
to specify /usr/local or the project build folder respectively. When installing to /usr/local, sudo is used by 
default, but you can supply a further argument to specify an alternative like doas.

### Building Oolite

The underlying build system is Meson, but it is recommended to build via the mk.sh script which also allow you to pass
meson setup, compile, configure and install flags. Type the following for help:

```bash
./mk.sh help
```

Oolite's JavaScript engine, [QuickJS-ng](https://github.com/quickjs-ng/quickjs), is downloaded, patched and built as a
Meson subproject (`subprojects/quickjs-ng.wrap`) the first time the build is set up, so that needs network access.

Oolite has various build types:

- **"dev"**: Keeps debug symbols in the binary.
- **"deployment"**: Intended for production builds. Removes debug symbols from the binary, but makes them available in
  a separate symbols file.
- **"test"**: Used for test releases; supports the debug console, which expansion developers use to debug their OXPs.
  Removes debug symbols from the binary, but makes them available in a separate symbols file.

You can run this in your Bash or MSYS2 prompt to build Oolite for development:

```bash
./mk.sh build dev
```

Optionally you can pass `--setup-flags` and/or `--compile-flags` to pass specific options to meson. The completed build 
(executable and games files) can be found in the `build/meson_dev/oolite.app` directory.

build dev runs 2 actions which can be run independently: `setup dev` which runs meson setup and `compile dev` which runs
meson compile.

If for some reason the build fails, you can try cleaning the build folder first, although meson should not usually
require this step:

```bash
./mk.sh clean dev
```

You can test the development build from your Bash or MSYS2 prompt as follows. A smoke test loads the standard starting
game with a few OXPs, launches, fires a missile and docks with the docking computer, taking snapshots; JavaScript tests
then run inside the game, and a probe flies through hyperspace and compares what scripts see with stored output. Any
script error, or JavaScript objects leaked at shutdown, fails the test. See [tests/README.md](tests/README.md):

```bash
./mk.sh test dev
```

You can modify build options of the build directory (such as `--prefix`):

```bash
./mk.sh configure dev --configure-flags="<FLAGS>"
```

You can install the build folder:

```bash
./mk.sh install dev
```

Optionally you can pass `--install-flags` to pass specific options to meson.

### Other Linux ./mk.sh Actions

This builds an AppImage for development, which can be found in the `build` folder:

```bash
./mk.sh pkg-appimage dev
```

It runs the same steps as CI (`./mk.sh appimage-arch`) in a throwaway `archlinux` container, so the AppImage
matches the published ones whatever distribution you use. It does not install or replace anything on your
machine. The build type can be `deployment`, `test`, `dev` or `debug`. Any `./mk.sh` options are passed on unchanged
to the `./mk.sh` calls in the container.

It needs only Docker, which this installs if it's missing:

```bash
sudo ShellScripts/Linux/install_packages_root.sh --appimage
```

The container is needed because the AppImage bundles
[libdecor-mini](https://github.com/QaidVoid/libdecor-rs), which draws the game window's title bar on GNOME
Wayland, and installing it replaces the build machine's libdecor. The AppImage tools are therefore only installed
where `INSTALL_LIBDECOR_MINI=true`, which that container and CI set. Never set it on a machine you keep
(see `ShellScripts/Linux/install_libdecor_fn.sh`).

This action builds a Flatpak which can be found in the `build` folder:

```bash
./mk.sh pkg-flatpak deployment
```

### Other Windows ./mk.sh Actions

This action builds a Windows NSIS installer for development which can be found in the `build` folder:

```bash
./mk.sh pkg-win dev
```

### Other macOS ./mk.sh Actions

This action builds a disk image (.dmg) containing the app bundle, which can be found in the `build` folder:

```bash
./mk.sh pkg-dmg deployment
```

### Mac OS

Apple Silicon Macs can build and run Oolite from source. The macOS build uses Apple's Foundation framework instead of
GNUstep, with the same SDL front end as Linux and Windows. It needs Xcode (or the Xcode command line tools) and
[Homebrew](https://brew.sh). After checking out the repository, install the required packages:

```bash
ShellScripts/macOS/install_packages.sh
```

Then build with `./mk.sh` as described below. The result is a self-contained application bundle, for example
`build/meson_dev/oolite.app`, which you can open from Finder or with `open build/meson_dev/oolite.app`. The Homebrew
libraries it needs are copied into the bundle, so it also runs on Apple Silicon Macs without Homebrew installed (same
macOS version or later). `./mk.sh install dev` copies it to `/Applications/Oolite.app`. The bundle is only ad-hoc
signed, so on another Mac you may need to right-click it and choose Open the first time.

### Objective-C

Oolite is written in Objective-C although there is also some C and C++ code in the codebase. It was
originally coded on Mac, but was ported to Windows and Linux by way of the GNUstep runtime which
provides a similar API to what is available on Mac. Objective-C is supported by modern IDEs like
CLion and Visual Studio Code. The language can be easily picked up by programmers familiar with C
or C++ with which it is interoperable.

## Contents of repository

Oolite for all platforms can be built from this repository. Here is a quick
guide to the source tree.

- **DebugOXP**:  [Debug.oxp](http://wiki.alioth.net/index.php/Debug_OXP), the expansion pack that enables console
  support in debug and test release builds
- **Doc**:  Documentation (including user guides)
- **ShellScripts**:  Scripts to build from source on Windows, Linux and macOS
- **installers**:  Files used to create various installers
- **Resources**:  Game assets and resource files for Mac and GNUstep application bundles
    - **Schemata**:  Plist schema files for the [OXP Verifier](http://wiki.alioth.net/index.php/OXP_howto#OXP_Verifier)
- **src**:  Objective-C and C sources, incuding header files
    - **Core**:  Files that are compiled on all platforms
    - **SDL**:  Files that are only compiled for platforms that use SDL
- **tests**:  A mixed bag of test cases for manual testing and ad-hoc code tests.
- **tools**:  Various historical tools for preparing files.
