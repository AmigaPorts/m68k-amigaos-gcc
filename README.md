# m68k-amigaos-gcc

The GNU C Compiler with binutils and other useful tools for cross compiling software for AmigaOS.
This is the AmigaPorts continuation of bebbo's amiga-gcc; fixes flow both ways.

* [Amiga GCC User's Manual](doc/manual.md): using the toolchain, and its Amiga-specific options, attributes and C runtimes.
* [Amiga GCC Development Manual](doc/devel.md): building, packaging, testing and releasing the toolchain, its branches, and making changes to it.

[Building the toolchain](doc/build.md) defaults to `m68k-amigaos`.
For PowerPC, pass `TARGET=ppc-amigaos`, `TARGET=ppc-morphos` or
`TARGET=ppc-warpos` to make.
Each target uses its own installation prefix and SDK.
See the [PowerPC credits](SOURCES.md#credits) for the people behind the ports
and the [source guide](SOURCES.md) for upstream patches, SDKs and update instructions.

## PowerPC downloads

**Run this once from the unpacked toolchain directory, next to `bin/`, before compiling.**

```sh
./install-sdk.sh
```

The [MorphOS Team](https://www.morphos-team.net/sdk/index.html) requires
permission to distribute its system headers separately. The [AmigaOS 4 SDK](https://www.hyperion-entertainment.com/index.php/downloads?file=137&view=details)
also lacks a blanket redistribution grant for the extracted files.
The [WarpOS headers](https://github.com/DvdBoon/ppc-warpos-gcc/releases/tag/headers-1.0)
have individual copyright notices and no blanket redistribution grant either.
For these [licensing reasons](COPYING-THIRD-PARTY.md#powerpc-sdk-redistribution),
all three PowerPC tarballs leave out the base SDK. The installer asks you to accept the
terms, downloads the right SDK from its publisher and verifies its SHA-256.
It needs Bash, curl, rsync, tar with xz support and either sha256sum or shasum.
The toolchain supplies LHa.

For CI, use `./install-sdk.sh --accept-license` if you accept the SDK terms.
You can also pass the path to a cached SDK archive as the last argument.
Source builds and Docker images already install the SDK. To include it in
a [local package](doc/package.md), use `make package TARGET=ppc-morphos WITH_SDK=1`
or substitute `ppc-amigaos` or `ppc-warpos`.

## Bundled tools

Currently, these tools are bundled; some are built only on request (see [Beyond `make all`](doc/build.md#beyond-make-all)):

* binutils with Hunk binary format support
* gcc with frontends for C/C++/ObjC; the experimental Rust frontend (gccrs) builds with `make ADDLANG=rust` (see [examples/rust](examples/rust/))
* libnix, newlib, clib2
* sfdc, with fd2sfd for FD files
* fd2pragma
* vbcc, vasm, vlink
* ira (m68k reassembler)
* FlexCat (locale catalogs and their source files; only for Linux and macOS)
* zlib, libpng, freetype
* Various Amiga SDKs (see [sdk](sdk/))

## Copyrights

See [COPYING](COPYING) and [COPYING-THIRD-PARTY](COPYING-THIRD-PARTY.md).
