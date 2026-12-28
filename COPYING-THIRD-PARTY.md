# COPYRIGHTS

See the [PowerPC credits](SOURCES.md#credits) for the MorphOS, WarpOS and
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
* Classic SDL, GNU Lesser General Public License 2.1. See the installed `usr/share/doc/SDL/COPYING` and [source and patches](SOURCES.md#docker-and-cmake).
* newlib: Red Hat and others, a collection of BSD-style licenses (see COPYING.NEWLIB in its sources).
* sfdc: Martin Blom, GNU GENERAL PUBLIC LICENSE V2.
* vasm: copyright in 2002-2022 by Volker Barthelmann, free for non-commercial purposes.
* vbcc: copyright in 1995-2022 by Volker Barthelmann, free for non-commercial purposes.
* vlink: copyright 1995-2022 by Frank Wille, free for non-commercial purposes.
* volamos: Simon Dick, MIT License or Apache License 2.0, at your choice.
* WarpOS pthreads and semaphores, copyright (c) 2014–2015 [Szilard Biro](https://github.com/BSzili). See the [WarpOS port](https://github.com/DvdBoon/WarpOS_Ports/tree/8623fe4825f279e7de9453f1879727131c8c30e3/pthreads) by [Dennis van der Boon (Hedeon)](https://github.com/DvdBoon) and the notices in the installed headers.
* zlib: Jean-loup Gailly and Mark Adler, the zlib License.

## PowerPC SDK redistribution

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
  specifies `Distribution: Aminet` in the
  [ppc-warpos-gcc 1.0 readme](https://aminet.net/dev/gcc/ppc-warpos-gcc.readme).
  [Aminet's field definition](https://wiki.aminet.net/The_Readme_file)
  limits redistribution of the upload to Aminet and its own media.
  In `gg/ppc-warpos/os-includeppc`, `exec/types.h` reserves rights to
  Amiga, Inc. (1985–1999) and `powerpc/powerpc_protos.h` to Haage & Partner
  Computer GmbH (1998). The [compiler patches](https://github.com/DvdBoon/ppc-warpos-gcc)
  are a separate source from the SDK archive.

The MorphOS and AmigaOS 4 tarballs supply a [local installer](README.md#amigaos-4-and-morphos-downloads).
Docker images and local builds contain the development kits. Acceptance of
the SDK terms for installation does not itself grant redistribution rights.
The [additional SDKs](sdk/) are subject to their own licenses.

## Project changes

AmigaOS-specific changes are maintained in the upstream AmigaPorts repositories.
The optional `patches/<module>/` directories can still be used for downstream patches,
but no GCC or binutils patches are required by default. None of these changes modify
the original copyright in any way. All other changes are published under the terms of
the GNU GENERAL PUBLIC LICENSE V2.
