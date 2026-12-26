# Amiga GCC User's Manual

<img src="cover.png" width="282" align="right" alt="The GNU bursting out of an Amiga monitor at a knight in armour typing at the keyboard">

Using the m68k-amigaos toolchain to build programs, libraries and devices for
AmigaOS. GCC's own manual covers everything else; these pages cover what is
specific to the Amiga.

- [Compiler and linker options](options.md): Amiga-specific options to control code generation, register arguments and libraries.
- [C runtimes](runtimes.md): libnix, newlib, clib2 and ixemul compared.
- [Keywords and attributes](attributes.md): `__chip`, `__saveds`, `__regargs` and friends.
- [Calling conventions](abi.md): arguments on the stack or in registers, calling AmigaOS libraries, and SAS/C compatibility.
- [Predefined macros](predefines.md): the macros that tell runtimes and CPUs apart.
- [Motorola assembler syntax](motorola.md): assembling sources written for Devpac, PhxAss or vasm.

### How to

- [Libraries](libraries.md): calling AmigaOS libraries and creating your own libraries and devices.
- [The stack](stack.md): measuring how much a program needs, getting more than the default 4 KB, and finding overflows.
- [Small programs](small.md): minimizing code size, C runtime overhead, and writing programs with no C startup.
- [Profile-Guided Optimization](pgo.md): faster programs with feedback from runtime coverage data.
- [Workbench programs](wbstartup.md): WBStartup arguments, icon tool types, and opening a console window.
- [Debugging](debugging.md): gdb on a program in volamos or on an Amiga, finding the line of an Enforcer or MuForce hit, and logging to the serial port.

<br clear="right" />

### Quick start

A program for Kickstart 2.0 and later, on any 68000 Amiga:

```shell
m68k-amigaos-gcc -mcrt=nix20 -Os -o hello hello.c
```

The options worth choosing early:

- the C runtime, the same for every object and the link: `-mcrt=nix20`
  unless you need another one;
- the CPU: `-m68020-60` for code that is fast on the A1200, A3000 and
  A4000, accelerated Amigas and emulators, but no longer runs on a 68000;
  `-m68881` to use the FPU;
- `-fbaserel` for smaller, faster code, or `-resident` for a program that
  can be made resident.
