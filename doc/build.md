Part of the [Amiga GCC Development Manual](devel.md).

# Building the toolchain

## Prerequisites

### Fedora
```
sudo dnf install curl gcc gcc-c++ patch make bison flex python3 rsync ncurses-devel which
```

### Ubuntu, Debian
```
sudo apt install make curl gcc g++ flex bison gettext python3 rsync libreadline-dev
```

### macOS
The compiler is installed with Xcode. The other packages come from
[Homebrew](https://brew.sh/), or from another package manager:

```
brew install bash bison coreutils curl flex gettext \
  gnu-sed gnu-tar grep make wget xz
```

Apple ships old or BSD versions of many of these tools. The Homebrew GNU
versions must come first on `PATH` under their plain names, so that the
build needs no BSD workarounds. These lines in the shell profile make the
setting permanent:

```
export PATH="$(brew --prefix bison)/bin:$(brew --prefix flex)/bin:$PATH"
for pkg in coreutils gnu-sed gnu-tar grep make; do
  export PATH="$(brew --prefix $pkg)/libexec/gnubin:$PATH"
done
```

Notes:

* With the `PATH` above, `make` is Homebrew's GNU make 4.x. The toolchain
  needs GNU make 4.2 or newer and stops with an error on Apple's 3.81, which
  is also known to produce link failures in other projects.
* `m68k-amigaos-gdb` must be built with `gcc` rather than the default Apple
  toolchain, for example after `brew install gcc@12`:

```
CC=gcc-12 CXX=g++-12 make all TARGET=m68k-amigaos
```

### Nix
`nix develop` enters a shell with all build prerequisites, for the
`make update` and `make all` steps below. The toolchain itself is also
available as a Nix package, see [Nix package](package.md#nix-package).

### Windows with msys2

```
pacman -S curl git base-devel gcc flex rsync
```

`make` must be run from a directory entered by its absolute path, such as
`cd /c/msys64/home/test/amiga-gcc/`: otherwise the build may fail to find
some files, because of a bug in msys2.

## Cloning and downloading the sources

```
git clone https://github.com/AmigaPorts/m68k-amigaos-gcc
cd m68k-amigaos-gcc
make update TARGET=m68k-amigaos
```

Choose a target once per checkout. A fresh checkout has no default.
Passing `TARGET=` on the make command line saves the selection in `.target`
at the root of the checkout. Later builds, updates, tests, packages and
clean commands reuse it. Run `make print-TARGET` to see the active target.
An exported `TARGET` overrides the saved choice until you unset it.

The default configuration builds GCC 16.2. `make branch` selects another GCC
branch, as described under [Version management](branches.md).

`make help` lists the targets.

## Install prefix

The build installs the toolchain as it goes: there is no separate
`make install` step.

The first build must set the installation directory with `PREFIX=<path>`,
which must be writable for the user doing the build:

```
make all TARGET=m68k-amigaos PREFIX=$HOME/m68k-amigaos-gcc
```

The build tree remembers that prefix, so later invocations in the same
checkout need no `PREFIX=`, except to change it.

## Building

`-j$(nproc)` runs the build in parallel:

```
time make all -j$(nproc) TARGET=m68k-amigaos
```
A full bootstrap takes roughly 5 to 15 minutes on current Linux hardware,
most of it in the multilib phases.

## PowerPC cross compilers

Run the builds one at a time in the same checkout. They share the sources
in `projects/` and remember a separate installation prefix for each target.

```sh
make -j4 all TARGET=ppc-amigaos PREFIX=$HOME/ppc-amigaos-gcc
make -j4 all TARGET=ppc-morphos PREFIX=$HOME/ppc-morphos-gcc
make -j4 all TARGET=ppc-warpos PREFIX=$HOME/ppc-warpos-gcc
```

The prefix is saved in `build-<system>-<target>/.prefix`. Switching back
to a target automatically restores its prefix. After the builds above,
the following commands use the WarpOS prefix first and the MorphOS prefix
for the last two commands.

```sh
make package
make TARGET=ppc-morphos ndk
make all
```

`make clean` removes the active build tree and its prefix setting.
The target stays selected. Remove `.target` to forget that selection.

| Target | SDK archive | Target files under the prefix |
|---|---|---|
| `ppc-amigaos` | Hyperion SDK 54.25 | `ppc-amigaos/SDK/` with the OS4 and ExecSG headers and newlib |
| `ppc-morphos` | MorphOS SDK 20260529 | `ppc-morphos/` with the ABox headers, ixemul and libnix files |
| `ppc-warpos` | Aminet ppc-warpos-gcc | `ppc-warpos/` with WarpOS headers and Hunk support libraries |

Each cross build includes binutils, C, C++ and Objective-C compilers,
`fd2pragma`, `sfdc` and `fd2sfd`. As on m68k, `all-dist` adds FlexCat
and its translation templates on Linux and macOS.

### C runtime selection

Use the same runtime option when compiling and linking. The table covers
the runtimes installed by `make all`. See [C runtimes](runtimes.md) for
the differences between the m68k variants.

| Target | Default | Other options |
|---|---|---|
| `m68k-amigaos` | `-mcrt=newlib` | `-mcrt=clib2`, `-mcrt=ixemul`, `-mcrt=nix20`, `-mcrt=nix13`, `-mcrt=library` |
| `ppc-amigaos` | `-mcrt=newlib` | `-mcrt=clib2`, `-mcrt=clib2-ts`, `-mcrt=clib4` |
| `ppc-morphos` | `-mclib=ixemul` | `-mclib=libnix` (also `-noixemul`), `-mclib=newlib` |
| `ppc-warpos` | `-mclib=newlib` | — |

Use the runtime name as a make target, for example
`make TARGET=ppc-morphos libnix` or `make TARGET=ppc-warpos newlib`.
When the SDK supplies the runtime, `update-<runtime>` fetches the SDK
archive and `make <runtime>` installs it through the existing `ndk` rule.
The source builds of `ixemul-full`, `libnix4.library` and `newlib.library` are m68k only.

Classic AmigaOS, MorphOS and WarpOS build static Newlib from the same
`projects/newlib-cygwin` checkout. Run `make TARGET=ppc-warpos update-newlib`
to update it. The classic build also installs an [optional shared
library](runtimes.md#optional-newliblibrary) for 63 stateless functions.
AmigaOS 4 uses the SDK's import stubs for the native PowerPC
[`newlib.library`](https://wiki.amigaos.net/wiki/Newlib_Library).
The two libraries have different ABIs.

On MorphOS, `make TARGET=ppc-morphos newlib` builds the ABox startup objects
and libraries for the normal, `-mbaserel32` and `-mresident32` modes. Use
`-mclib=newlib` when compiling and linking. The port uses AmigaDOS paths
and requires timer.device V51. It shares Newlib state such as errno between
tasks. The SDK supplies the default ixemul and optional libnix.

Both AmigaOS targets build clib2 from the same `projects/clib2` checkout.
Run `make TARGET=ppc-amigaos update-clib2` once, then rebuild each target
in turn. Each has its own build directory and installed libraries.
The [runtime sources](../SOURCES.md#runtime-sources) describe which
libraries depend on target-specific startup code and SDK interfaces.

AmigaOS 4 installs clib2 and clib4 in the SDK. For dynamic linking with the C driver,
use `-use-dynld -athread=native`. These libraries lack the SPE startup
files needed to link A1222 programs with `-mcpu=8548`. For Objective-C
with clib2 or exceptions, use `-athread=native` when linking with gcc.

MorphOS defaults to ixemul. Use `-noixemul` for libnix. Both have
base-relative libraries for `-mbaserel32`. The Objective-C framework
headers are installed alongside the system headers.

For WarpOS, the `newlib` target builds `libcwos.a`, `libglosswos.a`,
`libm.a` and [Hedeon's startup code](../SOURCES.md#ppc-warpos) from source.
It builds a private 68k assembler from the same binutils checkout to
assemble `wosstart68k.o`. The WarpOS compiler builds `startupwos.o` and `end.o`.

All four targets build libstdc++ and libsupc++ from the selected GCC.
WarpOS retains the SDK's `libgccwos.a` with the thread implementation from
that GCC when WarpOS threads are enabled. Rebuild applications using old
C++ headers, embedded locks or Newlib's private structures when upgrading.

The WarpOS `libpthread` target builds [WarpOS_Ports](../SOURCES.md#ppc-warpos)
and installs `pthread.h` and `semaphore.h` with the library. It is part of
`make all`. Compile POSIX thread and semaphore users with `-D_POSIX_THREADS`
and link with `-lpthread`. Use `-lamigawos` for the SDK's Amiga support
functions. The SDK installation also handles the spelling of `SDL_image`
expected by `-woslibs` on case-sensitive filesystems.

The build downloads and checks the archives listed in `default-archives`.
As for m68k, `make package` archives the entire installation prefix,
including the target SDK. The SDKs retain their own license terms.

## Beyond `make all`

These parts are built only when named on the command line, after `all`:

| target | builds and installs |
|---|---|
| `all-sdk` | every SDK described in [sdk/](../sdk/): headers, inlines and link libraries |
| `sdk-<name>` | the SDK of `sdk/<name>.sdk`, e.g. `sdk-mui` |
| `zlib`, `libpng`, `libfreetype2` | zlib, libpng and FreeType, for every multilib |
| `vbcc`, `vlink` | the vbcc compiler and the vlink linker |
| `flexcat` | FlexCat, which makes locale catalogs and their C sources (only for Linux and macOS), and its `.sd` templates in `$PREFIX/share/flexcat`: set `FLEXCAT_SDDIR` to it to name them without their path |

For m68k, `make all-dist` adds all of these except `libfreetype2`.
On PowerPC it adds FlexCat and `all-sdk`. Each target uses the SDKs
available for its platform. For example, `make sdk-ahi TARGET=ppc-morphos`
uses the AHI files in the MorphOS SDK.

| Target | SDKs included by `all-sdk` |
|---|---|
| `m68k-amigaos` | All [SDK descriptors](../sdk/) |
| `ppc-amigaos` | AHI, AmiSSL, CAMD, CyberGraphX, codesets, Filesysbox, guigfx, MUI and its classes, Picasso96, render, SDI, Warp3D, xad |
| `ppc-morphos` | AHI, CAMD, CyberGraphX, codesets, guigfx, MUI and its classes, OpenPCI, Poseidon, render, ReqTools, SDI, xad |
| `ppc-warpos` | AHI, CAMD, CyberGraphX, SDI, Warp3D, plus MUI and class headers, ReqTools prototypes and xad types |

The WarpOS kit has no MUI call bindings. Its MUI headers provide types and
class definitions. The MorphOS SDK provides native OpenSSL libraries.

The Codesets bindings for AmigaOS 4 and MorphOS are generated from SFD.
On AmigaOS 4 the same applies to AmiSSL and AmiSSLMaster. Render and
GuiGFX use `fd2sfd` on their FD files and C declarations first.

## The toolchain that runs on AmigaOS

After `make all`, the same checkout builds the toolchain that runs on
AmigaOS, with the one it just installed:

| target | builds |
|---|---|
| `m68k-amigaos-native` | `all` and `all-sdk` for AmigaOS, installed in `NATIVE_PREFIX` |
| `m68k-amigaos-native-lha` | an `.lha` archive of `NATIVE_PREFIX`, to unpack on AmigaOS |

The toolchain that runs on AmigaOS has the tools by their short names only
(`gcc`, `as`, `ld`, ...), no Objective-C, and no man and info pages.

`NATIVE_PREFIX` is `output/amigaos/<name of PREFIX>` in the checkout,
unless set; like `PREFIX`, the build remembers it. The build has a
directory of its own, so it doesn't disturb the cross toolchain's.

## Self-checking compiler

`GCC_CHECKING=` sets how much gcc checks itself for bugs, which it reports as
internal compiler errors:

| `GCC_CHECKING=` | checks | speed |
|---|---|---|
| `no` | none, so a bug in gcc can generate wrong code unnoticed | fastest |
| `release`, the default | assertions and other cheap checks | fast |
| `yes` | also gcc's data structures | slower |
| `yes,rtl` | also every access to RTL, for changes to the m68k backend; CI tests gcc pull requests with it | slow |
| `yes,rtl,df` | also data-flow information, such as register liveness | very slow |

The generated code is the same. The build tree remembers the value, so pass it
once; another value compiles all of gcc again.

## Thread model

`THREADS=` picks the thread model gcc is built with, which C++'s
`std::thread`, `std::mutex`, `thread_local` and static-local guards use
(see [Runtimes](runtimes.md)):

| `THREADS=` | threads | newlib's stdio and `malloc()` |
|---|---|---|
| `amigaos`, the default | DOS processes, locked with gcc's `<benaphore.h>` | locked in a program built with `-pthread`, which a newlib program needs to start threads; without it, they cost an empty call |
| `no` | none: one task, no longer tested | not locked, so they cost nothing |

The release binaries are built with the default.

A build tree keeps the model it was configured with: building it with
another `THREADS` stops with an error that names the tree. The remedies are
that `THREADS`, another `BUILD`, or `make clean-gcc` and
`make clean-newlib`.
