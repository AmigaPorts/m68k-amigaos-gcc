# PowerPC target sources

Use this file to find upstream changes for `ppc-amigaos`, `ppc-morphos` and
`ppc-warpos`. The snapshots below are comparison points for the initial ports
in [AmigaPorts/m68k-amigaos-gcc#548](https://github.com/AmigaPorts/m68k-amigaos-gcc/pull/548).
Follow the project links for newer versions. Update the comparison point when
you port a new revision and record any changes you deliberately skipped.

## Credits

### MorphOS

The [MorphOS Team](https://www.morphos-team.net/sources) developed the
SDK and the GCC and binutils ports. The linker patch credits
[Emmanuel Lesueur](https://github.com/NetBSD/pkgsrc/blob/9e670519952ac8b58a60cbe611f540cda727b7c8/cross/ppc-morphos-binutils/files/binutils-2.45.1-morphos.diff#L1968-L1969)
and [Harry Sintonen](https://github.com/piru). The SDK's
[MorphOS gthr](https://github.com/NetBSD/pkgsrc/blob/97f4f3b911849f10b8e80de1f968d3b666ec7bfd/cross/ppc-morphos-gcc/files/gcc-15-morphos.diff#L1973)
and [libatomic](https://github.com/NetBSD/pkgsrc/blob/97f4f3b911849f10b8e80de1f968d3b666ec7bfd/cross/ppc-morphos-gcc/files/gcc-15-morphos.diff#L1656)
sources also credit Sintonen.
[Jonathan Schleifer](https://github.com/Midar)
maintains the [NetBSD pkgsrc packages](#ppc-morphos) and contributed fixes
for base-relative addressing and Objective-C.

### WarpOS

[Dennis van der Boon (Hedeon)](https://github.com/DvdBoon) wrote the
[WarpOS patches](https://github.com/DvdBoon/ppc-warpos-gcc) on top of the
MorphOS Team's GCC 9 and [Stefan “bebbo” Franke](https://github.com/bebbo)'s
Amiga binutils. We ported his work to GCC 16.2 and binutils 2.47.

- Van der Boon wrote the [WarpOS GCC target](https://github.com/DvdBoon/ppc-warpos-gcc/blob/525b9c521e1307c911821ec72309ee1da49a9ef0/warpos-target.patch)
  and [adapted MorphOS gthr to WarpOS](https://github.com/DvdBoon/ppc-warpos-gcc/blob/525b9c521e1307c911821ec72309ee1da49a9ef0/warpos-gthr.patch).
  He credits [Sebastian Bauer](https://github.com/sba1) for the earlier
  thread implementation he worked from.
- His [binutils patches](https://github.com/DvdBoon/ppc-warpos-gcc/tree/525b9c521e1307c911821ec72309ee1da49a9ef0/binutils)
  let GNU ld produce WarpOS Hunk executables directly. The Amiga Hunk
  backend also credits [Leonard Norrgård](https://github.com/vinsci) and
  [Stephan Thesing](https://github.com/AmigaPorts/binutils-gdb/blob/dda6e44f345eccc04d1ef1cd82c552535f6c02c6/bfd/amigaos.c#L1-L6).
- Van der Boon maintains [Newlib_WarpOS](https://github.com/DvdBoon/Newlib_WarpOS)
  and [WarpOS_Ports](https://github.com/DvdBoon/WarpOS_Ports). His pthread port
  builds on the work of [Szilárd Biró](https://github.com/BSzili).

[Claude Schwarz](https://github.com/captain-amygdala) assembled the
[Linux cross-toolchain](https://github.com/captain-amygdala/ppc-warpos-toolchain)
and included the relocatable prefix patch.
[Sam Jordan and Haage & Partner](https://amigamagazine.info/pdf/AM_94.pdf#page=16)
developed the WarpOS kernel.

### AmigaOS 4

[Hyperion Entertainment](https://www.hyperion-entertainment.com/index.php/corporate)
and the AmigaOS 4 developers provide the platform and SDK.
[Thomas Frieden](https://github.com/tfrieden)
contributed the [GCC backend](https://github.com/AmigaPorts/gcc/blob/amiga16.2/gcc/config/rs6000/amigaos.cc)
and [Jens Langner](https://github.com/AmigaPorts/gcc/blob/amiga16.2/gcc/config/rs6000/amigaos.opt#L4)
the target options.

[Sebastian Bauer](https://github.com/sba1) started the [adtools Git repository](https://github.com/sba1/adtools)
and contributed GCC and binutils patches, thread support and tests.
The [AmigaLabs/adtools history](https://github.com/AmigaLabs/adtools/commits/4551c9fb986f05decb37312641c96a9f0d240f4b/)
records the following contributions across releases.

| Contributors | Work in adtools |
|---|---|
| [Ola Söder](https://github.com/sodero) ([work account](https://github.com/olasoder-work)) | GCC 10 and 11, C++ headers and clib2 support |
| [Georgios Sokianos](https://github.com/walkero-gr) | GCC 15, binutils 2.40, clib4 support and build fixes |
| [rjd](https://github.com/3246251196) | clib4, `-pthread`, `std::call_once`, `std::strtold` and tests |
| [Jonathan Schleifer](https://github.com/Midar) | Objective-C and Objective-C++ builds |
| [Andrea Palmatè](https://github.com/afxgroup) | DWARF exceptions and native thread handling in libstdc++ |
| [Marcus Comstedt](https://github.com/zeldin) | DWARF 2 default for GCC 8 |
| [Fredrik Wikstrom](https://github.com/salass00) | Thread initialization, mutexes and `putenv` |
| [ksdhans](https://github.com/ksdhans) | Timing fixes for `wait_for` and `wait_until` |
| [Josef Wegner](https://github.com/josefwegner) | SDK 54.25, cross builds and binutils build fixes |
| [Le Philousophe](https://github.com/lephilousophe) | Dynamic relocations for data symbols |
| [Chris Young](https://github.com/chris-y) | Plugin support for cross-built binutils |
| [AV00](https://github.com/AV00) | SDK downloads and documentation installation |
| [damato](https://github.com/AmigaLabs/adtools/commit/6db2ff3dfe82460b1399b9d51920994b99285748) | SFDC prototype parsing and toolchain version information |

[Marlon Beijer](https://github.com/MBeijer) maintained the
[AmigaPorts fork](https://github.com/AmigaPorts/ppc-amigaos-gcc), including
GCC 11 and binutils patches and multi-architecture builds. We adapted
[rjd's `std::strtold` patch](https://github.com/AmigaPorts/ppc-amigaos-gcc/blob/d5dde77aa6a03991cb83792aef778e0f9468f751/gcc/11/patches/0041-Add-strtold-to-the-std-namespace.patch)
for GCC 16.2. Check the [full contributor list](https://github.com/AmigaLabs/adtools/graphs/contributors)
and individual patch headers when refreshing the port.

## Where the build gets its inputs

| Input | Where to look |
|---|---|
| Compiler and assembler/linker | [default-repos](default-repos) selects [GCC amiga16.2](https://github.com/AmigaPorts/gcc/tree/amiga16.2) and [binutils-gdb amiga-2.47](https://github.com/AmigaPorts/binutils-gdb/tree/amiga-2.47). The target changes live in those repositories. |
| Host tools | [sfdc and fd2sfd](https://github.com/AmigaPorts/sfdc), [fd2pragma](https://github.com/AmigaPorts/fd2pragma), [FlexCat](https://github.com/AmigaPorts/flexcat) and [lha](https://github.com/AmigaPorts/lha) also come from `default-repos`. |
| Base SDKs, WarpOS_Ports and clib4 | [default-archives](default-archives) records each filename, SHA-256 and download URL. [Makefile](Makefile) selects the archive by target. For all three PowerPC targets, [install-ppc-sdk](scripts/install-ppc-sdk) unpacks it in both the build and the downloaded toolchain. |
| C runtimes | See [runtime sources](#runtime-sources) and the [compiler options](doc/build.md#c-runtime-selection). |
| Additional SDKs | [sdk/](sdk/) contains the URLs, checksums, target lists and installation rules. `BUNDLED_SDKS` in the Makefile lists what each platform kit already supplies. See [SDK coverage](doc/build.md#beyond-make-all). |
| Release sources | [Release engineering](doc/releng.md) describes the module tags. Check the installed `.manifest` for the actual module commits and the matching wrapper tag for archive and submodule pins. |

For an existing build, run `scripts/repos list` to see the selected refs.
The first make copies `default-repos` to `.repos`. Later changes to the
defaults leave local overrides intact. See [version management](doc/branches.md).

## Runtime sources

- Both AmigaOS targets use [AmigaPorts/clib2](https://github.com/AmigaPorts/clib2)
  from `default-repos`. [clib2 #7](https://github.com/AmigaPorts/clib2/pull/7)
  imported the [sodero revision](https://github.com/sodero/clib2/tree/1a42c693e03881f6f969c43ab36ce20d2569751d)
  previously used for AmigaOS 4. Update the module once with `update-clib2`.
  Test both `library/GNUmakefile.68k` and `library/GNUmakefile.os4` through
  the wrapper's `clib2` target before tagging a release.
- Classic AmigaOS, MorphOS and WarpOS build static Newlib from
  [AmigaPorts/newlib-cygwin](https://github.com/AmigaPorts/newlib-cygwin/tree/amiga).
  Compare [the MorphOS port](https://github.com/AmigaPorts/newlib-cygwin/pull/95)
  and [the WarpOS port](https://github.com/AmigaPorts/newlib-cygwin/pull/93).
- The AmigaOS 4 SDK's `newlib/lib/libc.a` contains import stubs for
  [the system newlib.library](https://wiki.amigaos.net/wiki/Newlib_Library).
  Check a
  `-mcrt=newlib` link map for the SDK archive and the linked executable
  for `INewlib` when refreshing the SDK. The SDK supplies no implementation
  sources for that library.
- The m68k [ixemul](https://github.com/AmigaPorts/ixemul) and
  [libnix](https://github.com/AmigaPorts/libnix) modules use the classic ABI.
  Keep the MorphOS versions together with their ABox startup objects and
  r13 base-relative libraries from the [MorphOS SDK](#ppc-morphos).

## ppc-morphos

Compare the three packages under [NetBSD pkgsrc cross](https://github.com/NetBSD/pkgsrc/tree/trunk/cross).
Read each package's `Makefile` and `distinfo`. The main diffs are in `files/`.
Check the order and strip levels in `pre-patch`, the separate `patches/`
directory and any `post-patch` changes.

For example, list the most recent changes to the GCC package without
cloning the entire pkgsrc tree. Substitute the corresponding directory
for binutils or the SDK.

```sh
gh api 'repos/NetBSD/pkgsrc/commits?sha=trunk&path=cross/ppc-morphos-gcc&per_page=10' \
    --jq '.[] | [.sha, .commit.committer.date, .commit.message] | @tsv'
```

| Upstream package | Comparison point | AmigaPorts implementation |
|---|---|---|
| [ppc-morphos-gcc](https://github.com/NetBSD/pkgsrc/tree/trunk/cross/ppc-morphos-gcc) | [GCC 15.2.0, 97f4f3b9](https://github.com/NetBSD/pkgsrc/tree/97f4f3b911849f10b8e80de1f968d3b666ec7bfd/cross/ppc-morphos-gcc), starting with `files/gcc-15-morphos.diff` | [GCC #365](https://github.com/AmigaPorts/gcc/pull/365) |
| [ppc-morphos-binutils](https://github.com/NetBSD/pkgsrc/tree/trunk/cross/ppc-morphos-binutils) | [binutils 2.45.1, 9e670519](https://github.com/NetBSD/pkgsrc/tree/9e670519952ac8b58a60cbe611f540cda727b7c8/cross/ppc-morphos-binutils), starting with `files/binutils-2.45.1-morphos.diff` | [binutils #96](https://github.com/AmigaPorts/binutils-gdb/pull/96) |
| [ppc-morphos-sdk](https://github.com/NetBSD/pkgsrc/tree/trunk/cross/ppc-morphos-sdk) | [SDK 20260529, 31d219ee](https://github.com/NetBSD/pkgsrc/tree/31d219ee21c0698b9d7e26eca7fac8076f5af6f3/cross/ppc-morphos-sdk) | `ppc-morphos` in `default-archives` and the Makefile's `ndk-include_ndk` rule |

The [MorphOS Newlib port](https://github.com/AmigaPorts/newlib-cygwin/pull/95)
in `newlib/libc/sys/morphos/` uses the ABox SDK interfaces and shares
`sys/amigaos/dirent.c` with the classic port. Its startup objects are built
from source. Compare the SDK's Exec, DOS and timer.device declarations
and the pkgsrc GCC driver specs when updating. Keep
[the GCC multilib directories](https://github.com/AmigaPorts/gcc/pull/370)
in sync with Newlib's install paths. Check the link maps for `-mclib=newlib`
with and without `-mbaserel32` and `-mresident32`.

The MorphOS Team publishes [SDK downloads](https://www.morphos-team.net/downloads)
and [SDK sources](https://www.morphos-team.net/sources) separately. The build
unpacks `morphossdk/sdk.pack` from the SDK archive. Check the `Development/gg`
and `Development/Frameworks` paths, SDK ID, ixemul and libnix multilibs,
r13/DREL relocations, `__saveds` and resident programs when updating.

## ppc-warpos

Start with [DvdBoon/ppc-warpos-gcc](https://github.com/DvdBoon/ppc-warpos-gcc).
Use [525b9c5](https://github.com/DvdBoon/ppc-warpos-gcc/tree/525b9c521e1307c911821ec72309ee1da49a9ef0) as the
GCC 9 reference. It includes 15 binutils patches. Compare patches 13–15
with [binutils #97](https://github.com/AmigaPorts/binutils-gdb/pull/97) for
constructor order and partial links with `-r` and `-Ur`. Check the thread
and runtime changes in [GCC #371](https://github.com/AmigaPorts/gcc/pull/371),
[#373](https://github.com/AmigaPorts/gcc/pull/373) and
[#374](https://github.com/AmigaPorts/gcc/pull/374) before importing fixes.

At [691fea6c](https://github.com/DvdBoon/ppc-warpos-gcc/tree/691fea6c3b6956af4ea8ad0f327f3681133a65e8),
both GCC patches, all 12 binutils patches and `Makefile.targetlibs` match the
copies in [captain-amygdala/ppc-warpos-toolchain](https://github.com/captain-amygdala/ppc-warpos-toolchain/tree/f6d35e340f774c8579ee95c87ee150ecc952c30f/patches).
Compare those trees before importing updates to avoid applying changes twice.
The [reference build.sh](https://github.com/captain-amygdala/ppc-warpos-toolchain/blob/f6d35e340f774c8579ee95c87ee150ecc952c30f/build.sh)
records patch order and adds the relocatable prefix patch.

- Apply [warpos-gthr.patch](https://github.com/DvdBoon/ppc-warpos-gcc/blob/525b9c521e1307c911821ec72309ee1da49a9ef0/warpos-gthr.patch)
  and [warpos-target.patch](https://github.com/DvdBoon/ppc-warpos-gcc/blob/525b9c521e1307c911821ec72309ee1da49a9ef0/warpos-target.patch)
  in that order when reproducing the GCC 9 MorphOS-based build. Compare
  the [relocatable prefix patch](https://github.com/captain-amygdala/ppc-warpos-toolchain/blob/f6d35e340f774c8579ee95c87ee150ecc952c30f/patches/gcc/warpos-relocatable-prefix.patch) separately.
  Skip `warpup-spec-mrelocatable.patch` for the native `ppc-warpos` driver.
  It fixes a legacy MorphOS spec file. The WarpOS driver already defaults
  to `-mrelocatable`.
  Compare with [GCC #364](https://github.com/AmigaPorts/gcc/pull/364). Keep the
  WarpOS driver independent of MorphOS DREL and the AmigaOS 4 ELF target.
- [Numbered binutils patches](https://github.com/DvdBoon/ppc-warpos-gcc/tree/525b9c521e1307c911821ec72309ee1da49a9ef0/binutils)
  cover ELF input and Hunk output. Compare with [binutils #95](https://github.com/AmigaPorts/binutils-gdb/pull/95)
  and link the [upstream C and C++ examples](https://github.com/captain-amygdala/ppc-warpos-toolchain/tree/main/tests).
- [ppc-warpos-headers 1.0](https://github.com/DvdBoon/ppc-warpos-gcc/releases/tag/headers-1.0)
  supplies the SDK through the `ppc-warpos` archive entry. It has the WarpOS,
  AmigaOS and TCP/IP headers and four headers that Newlib 4.6 does not install,
  but no libraries. `README-headers.txt` in the archive lists the changes to the
  GCC 9 SDK. Each version has its own file name. Update the name, URL and
  SHA-256 together. Build libgcc, libstdc++ and libsupc++ from the same
  GCC. Install the entire libgcc archive as `libgccwos.a`. Run
  `make TARGET=ppc-warpos check-package` to verify the two copies match.
  Compare [the GCC include paths](https://github.com/AmigaPorts/gcc/pull/369)
  and [Makefile.targetlibs](https://github.com/DvdBoon/ppc-warpos-gcc/blob/525b9c521e1307c911821ec72309ee1da49a9ef0/Makefile.targetlibs).
  Check for `R_PPC_ADDR32` relocations and reject
  `R_PPC_ADDR16_HA`, `R_PPC_ADDR16_LO`, `R_PPC_REL16_HA` and `R_PPC_REL16_LO`
  in the runtime archives. Check C++ initialization order against
  [binutils #97](https://github.com/AmigaPorts/binutils-gdb/pull/97).
- [DvdBoon/WarpOS_Ports at 8623fe48](https://github.com/DvdBoon/WarpOS_Ports/tree/8623fe4825f279e7de9453f1879727131c8c30e3)
  supplies `pthreads/` and `libamigawos/` through the `warpos-ports` entry in `default-archives`.
  Update the commit and SHA-256 together. Run `make TARGET=ppc-warpos update-libpthread`
  and then `make TARGET=ppc-warpos libpthread` to build both libraries.
- [Dennis van der Boon (Hedeon)](https://github.com/DvdBoon) supplies the
  [startup sources](https://github.com/DvdBoon/Newlib_WarpOS/tree/0e9c0e9d4b0f3618c526c9a91257261e4b47528d/startup).
  Compare [Newlib #93](https://github.com/AmigaPorts/newlib-cygwin/pull/93)
  and [the WarpOS copy routines in #97](https://github.com/AmigaPorts/newlib-cygwin/pull/97)
  before updating the runtime.
  Port changes from `startup/`, `libgloss/` and the target headers into
  `newlib/libc/sys/warpos/` in AmigaPorts/newlib-cygwin. Review changes
  to generic Newlib separately, especially stdio, environment and locking.
  Port the [descriptor lifetime fixes](https://github.com/DvdBoon/Newlib_WarpOS/commit/4f1577b98b7dabf86f84471f3ade5f52299fb2f7)
  together with the [fdopen and tmpfile follow-up](https://github.com/AmigaPorts/newlib-cygwin/pull/93#issuecomment-8166699090).
  Compare [nonblocking sockets](https://github.com/DvdBoon/Newlib_WarpOS/commit/2bcaadc0eee6922e0e144cc18ed78a3585f8989f)
  with the BSD error translation in `sys/warpos/bsdsocket.c`.
  Keep `devices/timer.h` in the SDK in sync with
  [Hedeon’s signed timeval fields](https://github.com/DvdBoon/Newlib_WarpOS/commit/524dcca283e3bbfe3ffc2326b8895921a440ee93).
  `make TARGET=ppc-warpos check-package` checks both header orders, the thread
  tags and the FPF masks.
  Compare the build flags and checks with [Makefile.startup](https://github.com/DvdBoon/Newlib_WarpOS/blob/0e9c0e9d4b0f3618c526c9a91257261e4b47528d/Makefile.startup).
  Run `make TARGET=ppc-warpos update-newlib` and `make TARGET=ppc-warpos newlib`.
  Check the 68k loader (`wosstart68k.o`) for code relocations to
  `_LinkerDB` and `_start`. Build `startupwos.o` and `end.o` with the WarpOS
  compiler and `-mrelocatable`.
  For updates compare the upstream Newlib 3.2 port and libgloss with `Makefile.newlib`,
  `Makefile.libc` and `Makefile.libgloss`. Check that `netinclude/sys/ioctl.h`
  declares `ioctl` with C linkage in C++.

## ppc-amigaos

AmigaOS 4 already had a GCC backend and binutils emulation. Compare individual
changes against the existing implementation before importing older patches.

- [AmigaPorts/ppc-amigaos-gcc](https://github.com/AmigaPorts/ppc-amigaos-gcc)
  has [GCC 11 patches](https://github.com/AmigaPorts/ppc-amigaos-gcc/tree/d5dde77aa6a03991cb83792aef778e0f9468f751/gcc/11/patches)
  and [binutils 2.40](https://github.com/AmigaPorts/ppc-amigaos-gcc/tree/d5dde77aa6a03991cb83792aef778e0f9468f751/binutils/2.40).
  rjd's patch `0041-Add-strtold-to-the-std-namespace.patch` is the source
  of the newlib `std::strtold` change in
  [GCC #366](https://github.com/AmigaPorts/gcc/pull/366).
- [AmigaLabs/adtools](https://github.com/AmigaLabs/adtools/tree/master)
  provides [GCC and binutils patch series](https://github.com/AmigaLabs/adtools/tree/4551c9fb986f05decb37312641c96a9f0d240f4b)
  and [tests](https://github.com/AmigaLabs/adtools/tree/master/tests) for linear
  varargs, r2/BREL, dynamic linking, threading and C++ exceptions.
- [Hyperion's SDK downloads](https://www.hyperion-entertainment.com/index.php/downloads?parent=30&view=files)
  include [SDK 54.25](https://www.hyperion-entertainment.com/index.php/downloads?file=137&view=details).
  Check the nested `SDK_Install` archives for base, ExecSG, newlib and MUI
  when changing the `ppc-amigaos` entry.
- The `os4-clib4` entry pins [AmigaLabs/clib4](https://github.com/AmigaLabs/clib4)
  by commit. Use `make TARGET=ppc-amigaos update-clib4` to fetch it.
  See [runtime sources](#runtime-sources) for clib2 and newlib.

## SDK add-ons and generated headers

The linked recipes contain the exact fetch URLs. Check the `Targets:` sections
before changing shared recipes.

| Targets using the recipe | Source and local recipe |
|---|---|
| All three | [AmigaPorts/SDI](https://github.com/AmigaPorts/SDI) in [sdi.sdk](sdk/sdi.sdk) |
| AmigaOS 4 and MorphOS | [libcodesets releases](https://github.com/jens-maus/libcodesets/releases) in [codesets.sdk](sdk/codesets.sdk) |
| AmigaOS 4 | [AmiSSL releases](https://github.com/jens-maus/amissl/releases) in [amissl.sdk](sdk/amissl.sdk), Aminet [Render](sdk/render.sdk) and [GuiGFX](sdk/guigfx.sdk) |
| WarpOS | [MUI developer releases](https://github.com/amiga-mui/muidev/releases) in [mui.sdk](sdk/mui.sdk) for type and class headers |
| MorphOS and WarpOS | Aminet MUI classes [BetterString](sdk/mcc_betterstring.sdk), [Guigfx](sdk/mcc_guigfx.sdk), [NList](sdk/mcc_nlist.sdk), [TextEditor](sdk/mcc_texteditor.sdk) and [TheBar](sdk/mcc_thebar.sdk) |

Follow [scripts/sdk-install](scripts/sdk-install) and [SFDC #28](https://github.com/AmigaPorts/sfdc/pull/28).
Use `fd2sfd` for FD files with C prototypes, then `clib` and `sfdc` for
generated bindings. Copy only files the generator cannot produce. Fix bad
inputs under `patches/<sdk>/` and apply the patch in the recipe before
generation, as in [AmiSSL](patches/amissl/), [Render](patches/render/) and
[GuiGFX](patches/guigfx/).

## Docker and CMake

- [AmigaPorts/docker-base](https://github.com/AmigaPorts/docker-base)
  supplies `amigadev/docker-base:latest` for both stages.
- [docker-amiga-gcc at ff8e1fdf](https://github.com/AmigaPorts/docker-amiga-gcc/tree/ff8e1fdfee17953974c4922d817933fb2451cac4)
  supplied the packaging stage of [Dockerfile](Dockerfile), [imagefiles/](imagefiles/),
  the original [platforms/](https://github.com/AmigaPorts/docker-amiga-gcc/tree/ff8e1fdfee17953974c4922d817933fb2451cac4/platforms) scripts, the CMake submodule and
  the Podman workflow. Preserve the local `build-env` stage and the
  [Jenkins release rules](doc/ci.md#docker-and-jenkins) when comparing updates.
- [AmigaCMakeCrossToolchains](https://github.com/AmigaPorts/AmigaCMakeCrossToolchains)
  is pinned by the Git submodule at `dependencies/toolchains`.
  Run `git submodule update --init --recursive dependencies/toolchains`.
  The [pinned revision](https://github.com/AmigaPorts/AmigaCMakeCrossToolchains/tree/9bea29cbf9a3f370c48ce2b32ffcb65ba19aeae0)
  includes the [WarpOS toolchain](https://github.com/AmigaPorts/AmigaCMakeCrossToolchains/pull/32),
  [MorphOS SDK search paths](https://github.com/AmigaPorts/AmigaCMakeCrossToolchains/pull/33)
  and [AmigaOS 4 runtime selection](https://github.com/AmigaPorts/AmigaCMakeCrossToolchains/pull/34).
  When updating the pin, test C++ and zlib on all four targets, PowerSDL
  on MorphOS and SDL, SDL2 and MiniGL with the default AmigaOS 4 Newlib.
- The platform scripts have been replaced by the regular SDK recipes.
  Update [zlib](https://github.com/madler/zlib/releases) for all targets in
  [default-archives](default-archives). Classic [SDL](https://github.com/AmigaPorts/SDL_old/tree/eb484f4a1b70257f962c295647ad262c8257c1dd)
  is pinned there too. Check [its patches](patches/sdl/) against the new source.
- On AmigaOS 4, check OS4Depot [MiniGL](sdk/minigl.sdk),
  [SDL 1.2](https://github.com/AmigaPorts/SDL-1.2/releases) in [sdl.sdk](sdk/sdl.sdk)
  and [SDL2](https://github.com/AmigaPorts/SDL/releases) in [sdl2.sdk](sdk/sdl2.sdk).
- For MorphOS, update the [PowerSDL SDK](sdk/powersdl.sdk) and the matching
  [PowerSDL sources](https://aminet.net/package/util/libs/powersdl_src) in
  [default-archives](default-archives) together. The PowerSDL SDK supplies
  headers, FD files and tools. `make sdk-powersdl` builds the MorphOS
  Development Team’s `sdl-startup.c` and `libSDLstubs.c` and the startup
  code for the six SDL add-ons and SMPEG. For their flat and base-relative
  stubs, extract `Development/gg/bin/cvinclude.pl` and `Tie/IxHash.pm` from
  the MorphOS SDK’s `sdk.pack`. The generator credits [Emmanuel Lesueur](#morphos),
  [Sigbjørn Skjæret](https://github.com/CISC) and [Harry Sintonen](https://github.com/piru).
  SMPEG needs `smpeg_protos_real.h` from the source archive.
  Recheck [the patches](patches/powersdl) against the upstream Makefile
  and constructor aliases when updating.
- Update each version, URL and SHA-256 together. Run `make all-sdk zlib` and `make check-package`
  for the selected target. Docker uses the same prefix.
- For a precedent for installing the system SDK after unpacking, see the
  [adtools Debian package](https://github.com/AmigaLabs/adtools/blob/4551c9fb986f05decb37312641c96a9f0d240f4b/packaging/deb/adtools-sdk/debian/adtools-sdk.postinst)
  and its [SDK downloader](https://github.com/AmigaLabs/adtools/blob/4551c9fb986f05decb37312641c96a9f0d240f4b/packaging/deb/adtools-sdk/update-adtools-sdk-nonfree).
  Check the [SDK terms](#powerpc-sdk-redistribution)
  when changing what goes into packages and images.

## Refreshing a target

### Example request for a maintainer or coding agent

> Read SOURCES.md and refresh `ppc-morphos`. Compare each recorded pkgsrc
> directory with today's trunk. List the changed patches and which fixes
> AmigaPorts already has. Port the missing changes to the branches in
> default-repos, preserving the other targets. Check for a newer SDK and
> update its archive entry and extraction rules if needed. Record the new
> upstream revisions, checksums, test results and any untested hardware.

### Update and verification steps

1. Check the working tree and `.repos` for local overrides. Use a fresh
   checkout and prefix when testing a different SDK. Keep changes to GCC,
   binutils and SFDC in their respective repositories. Preserve authorship
   and check [third-party notices](#third-party-notices).
2. Inspect new archive contents and verify the source and SHA-256 before
   changing the filename, URL and hash in `default-archives` or `sdk/*.sdk`.
   [scripts/sdk-download](scripts/sdk-download) verifies downloads.
3. Build one target at a time because `projects/` is shared. In a clean
   checkout with the desired module refs, run the following for each target.

   ```sh
   target=ppc-morphos
   make TARGET="$target" update
   make -j4 TARGET="$target" PREFIX="$HOME/$target-gcc" all-dist
   make TARGET="$target" package check-binutils
   if [ "$target" = ppc-amigaos ]; then
       make TARGET="$target" check-sfdc
   fi
   ```

4. Follow [toolchain.yml](.github/workflows/toolchain.yml) to link C, C++17
   and Objective-C probes from the unpacked package. Verify the SDK headers,
   libraries and developer tools. For shared code, repeat for the other
   targets including `m68k-amigaos`. Distinguish link tests from execution
   on hardware or under emulation.

## Third-party notices

See the [PowerPC credits](#credits) for the MorphOS, WarpOS and
AmigaOS 4 developers and the origins of the toolchain patches.

* amiga-netinclude: 'Roadshow' -- Amiga TCP/IP stack, Copyright (C) 2001-2016 by Olaf Barthel. Freely Distributable.
* aros-stuff: libpthread, Copyright (C) 2014 [Szilard Biro](https://github.com/BSzili).
* binutils and gdb: Free Software Foundation, GNU GENERAL PUBLIC LICENSE V3.
* clib2: Copyright (c) 2002-2015 by Olaf Barthel, BSD 3-Clause License.
* clib4 for AmigaOS 4, copyright (c) 2016 Olaf Barthel and 2021 Clib4Developers, BSD 3-Clause License. See also LICENSE-GPL and LICENSE-OPENLIBM installed with clib4.
* fd2pragma: Dirk Stoecker, public domain.
* fd2sfd's inline/alib.h: Martin Blom et al, GNU GENERAL PUBLIC LICENSE V2.
* freetype: David Turner, Robert Wilhelm, Werner Lemberg et al, the FreeType License or GNU GENERAL PUBLIC LICENSE V2, at your choice.
* gcc: Free Software Foundation, GNU GENERAL PUBLIC LICENSE V3; libgcc, libstdc++ and the other runtime libraries with the GCC Runtime Library Exception 3.1.
* ira: Tim Ruehsen, Ilkka Lehtoranta, Frank Wille, Nicolas Bastien. Freeware.
* ixemul: Markus Wild, Rafael W. Luebbert, Leonard Norrgard, Jeff Shepherd, Matthias Fleischer, Hans Verkuil. GNU GENERAL PUBLIC LICENSE V2.
* lha: LHa for UNIX, Masaru Oki, Tsugio Okamoto, Koji Arai et al, the redistribution terms in its man/lha.man.
* libc-test: the libc-test authors, MIT License. Used only by the test targets, not installed.
* libnix: Matthias Fleischer, Gunther Nikl. Public Domain.
* libpng: Cosmin Truta, Glenn Randers-Pehrson et al, the PNG Reference Library License version 2.
* [NDK 3.2 R4](https://aminet.net/dev/misc/NDK3.2.readme) includes Hyperion and third-party material. See `ReadMe-NDK.txt` and individual file notices. The Aminet readme gives no blanket grant to redistribute extracted files.
* Classic SDL, GNU Lesser General Public License 2.1. See the installed `usr/share/doc/SDL/COPYING` and [source and patches](#docker-and-cmake).
* newlib: Red Hat and others, a collection of BSD-style licenses (see COPYING.NEWLIB in its sources).
* sfdc: Martin Blom, GNU GENERAL PUBLIC LICENSE V2.
* vasm: copyright in 2002-2022 by Volker Barthelmann, free for non-commercial purposes.
* vbcc: copyright in 1995-2022 by Volker Barthelmann, free for non-commercial purposes.
* vlink: copyright 1995-2022 by Frank Wille, free for non-commercial purposes.
* volamos: Simon Dick, MIT License or Apache License 2.0, at your choice.
* WarpOS pthreads and semaphores, copyright (c) 2014–2015 [Szilard Biro](https://github.com/BSzili). See the [WarpOS port](https://github.com/DvdBoon/WarpOS_Ports/tree/8623fe4825f279e7de9453f1879727131c8c30e3/pthreads) by [Dennis van der Boon (Hedeon)](https://github.com/DvdBoon) and the notices in the installed headers.
* zlib: Jean-loup Gailly and Mark Adler, the zlib License.

### PowerPC SDK redistribution

The [build](Makefile) extracts parts of the SDKs listed in
[default-archives](default-archives). We found no permission covering
redistribution of any of these three selections as a whole in a toolchain
package or container image. Individual components have their own terms.

* **AmigaOS 4** (`ppc-amigaos`). Section 13 of `SDK_Install/AmigaOS 4.1 SDK.pdf`
  in [SDK 54.25](https://www.hyperion-entertainment.com/index.php/downloads?file=137&view=details)
  reserves all rights to Hyperion Entertainment BV, © 2004–2025, except
  where otherwise stated. The SDK lists separate Newlib terms in
  `Documentation/Libs/newlib/COPYING.NEWLIB`. In `MUI-5.0.lha`, `MUI/ReadMe`
  allows free redistribution of the complete, unchanged developer archive
  with copyrights preserved and prohibits sale for profit. That grant does
  not cover the extracted MUI headers and XML files alone.
* **MorphOS** (`ppc-morphos`). The [MorphOS 3.20 SDK](https://www.morphos-team.net/downloads)
  (`sdk-20260529.lha`) is © 2011–2026 MorphOS Team. The team's
  [SDK notice](https://www.morphos-team.net/sdk/index.html) requires
  permission to distribute system headers separately, even unchanged.
  This includes the headers extracted from `Development/gg/os-include`.
  The contact in `morphossdk/Readme.txt` is <devenv@morphos-team.net>.
* **WarpOS** (`ppc-warpos`). [Dennis van der Boon (Hedeon)](https://github.com/DvdBoon)
  publishes the headers without libraries as
  [ppc-warpos-headers 1.0](https://github.com/DvdBoon/ppc-warpos-gcc/releases/tag/headers-1.0).
  The archive has no blanket license. The headers keep the notices of their authors.
  In `ppc-warpos/os-includeppc`, `exec/types.h` reserves rights to
  Amiga, Inc. (1985–1999) and `powerpc/powerpc_protos.h` to Haage & Partner
  Computer GmbH (1998). The [compiler patches](https://github.com/DvdBoon/ppc-warpos-gcc)
  are a separate source from the SDK archive.

All three PowerPC tarballs supply a [local installer](doc/build.md#powerpc-downloads).
Docker images and local builds contain the development kits. Acceptance of
the SDK terms for installation does not itself grant redistribution rights.
The [additional SDKs](sdk/) are subject to their own licenses.

### Project changes

AmigaOS-specific changes are maintained in the upstream AmigaPorts repositories.
The optional `patches/<module>/` directories can still be used for downstream patches,
but no GCC or binutils patches are required by default. None of these changes modify
the original copyright in any way. All other changes are published under the terms of
the GNU GENERAL PUBLIC LICENSE V2.
