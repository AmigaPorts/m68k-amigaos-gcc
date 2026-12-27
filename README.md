# m68k-amigaos-gcc

The GNU C Compiler with binutils and other useful tools for cross compiling software for AmigaOS.
This is the AmigaPorts continuation of bebbo's amiga-gcc; fixes flow both ways.

* [Amiga GCC User's Manual](doc/manual.md): using the toolchain, and its Amiga-specific options, attributes and C runtimes.
* [Amiga GCC Development Manual](doc/devel.md): building, packaging, testing and releasing the toolchain, its branches, and making changes to it.

Select `TARGET=m68k-amigaos`, `TARGET=ppc-amigaos`, `TARGET=ppc-morphos`
or `TARGET=ppc-warpos` when [building the toolchain](doc/build.md).
The checkout remembers your last selection in `.target`.
Each target uses its own installation prefix and SDK.
See the [PowerPC credits](SOURCES.md#credits) for the people behind the ports
and the [source guide](SOURCES.md) for upstream patches, SDKs and update instructions.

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
