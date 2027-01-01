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

PowerPC downloads omit the base SDK because of its redistribution terms.
Run [`./install-sdk.sh`](doc/build.md#powerpc-downloads) once from the unpacked
toolchain directory before compiling.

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

See [COPYING](COPYING) and [third-party notices](SOURCES.md#third-party-notices).
