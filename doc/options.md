Part of the [Amiga GCC User's Manual](manual.md).

# Compiler and linker options

The options that m68k-amigaos-gcc adds to GCC's own. `m68k-amigaos-gcc --help=target`
lists them with one line each.

## Choosing a C runtime

`-mcrt=` picks the C runtime. When not specified, it defaults to newlib. The
recommended choice for native Amiga programs is libnix (`-mcrt=nix20`). The
[runtimes.md](runtimes.md) page lists and compares all possible values.

**Important:** pass the same `-mcrt=` when compiling and when linking. It
picks the headers when compiling, and the startup code and libraries when
linking, so an object compiled for one runtime and linked with another
fails at run time, without a diagnostic from the linker.

## Addressing data

By default, code reaches global and static data by absolute address, and the
loader relocates those addresses when it loads the program. The base-relative
models address data relative to register a4 instead, which the startup code
loads:

| option | data model |
|---|---|
| `-fbaserel` | a4-relative with 16-bit offsets: up to 64 KB of data and BSS |
| `-fbaserel32` | a4-relative with 32-bit offsets, for more data; needs the 68020 or later |
| `-resident` | as `-fbaserel`, and linked as a pure program: each run gets its own copy of the data, so one copy of the code can be made resident with `Resident` |
| `-resident32` | as `-fbaserel32`, linked as a pure program |

Base-relative code is smaller and faster than absolute code. The whole
program, libraries included, must use one data model: the driver links the
matching variant of each runtime library.

Functions called from outside the program, such as hooks, interrupt handlers
and OS callbacks, run with the caller's a4 and must load their own before they
access data:

| option | loads a4 in |
|---|---|
| `__saveds` on the function | that function |
| `-mrestore-a4` | every public function |
| `-malways-restore-a4` | every function, static ones included |

They load a4 with `___restore_a4` from the startup code, and restore the
caller's a4 on return. In a pure program (`-resident`), each run has its own
a4, which the libnix and newlib startup code stores in the task's
`tc_TrapData` for `___restore_a4`. There, these functions work only when
called from the program's own task: not from an interrupt handler or another
task.

## Code model

By default, code calls functions and reaches data by absolute address, which
the loader relocates.

`-mpcrel` makes every reference to a function or to data PC-relative, with a
16-bit offset, so the code needs fewer relocations. Everything it references
must be within 32 KB of it, and the data in the same hunk as the code:
writable global variables in their own hunk fail, with the linker warning
that a reloc "is out of range".

`-msmall-code` keeps function addresses out of registers and makes the
assembler reject a branch too far for a 16-bit displacement. It doesn't
change the code otherwise.

## Register arguments

By default, arguments are passed on the stack. These options pass some of
them in registers instead:

| option | arguments in registers |
|---|---|
| `-mregparm` | up to two integers in d0/d1, two pointers in a0/a1 and, with an FPU, two floating point values in fp0/fp1 |
| `-mregparm=N` | up to N of each kind |
| `-msasregparm` | the same registers as SAS/C's `__regargs`: the first two integers, pointers and floating point values; the rest on the stack |
| `-mmangle-regparm` | adds a prefix for the registers to the names of functions with register arguments, as SAS/C does, so that SAS/C objects link with them |
| `-mregparm-stack-entry` | adds [a second entry point](abi.md#functions-with-both-conventions) for callers with stack arguments, as SAS/C's `PARAMETERS=BOTH` does; implies `-mmangle-regparm` |

Code with register arguments and code with stack arguments can call each
other's functions only if the prototypes name the convention, as with
`__regargs` and `__stdargs`. With `-mregparm-stack-entry`, a library works
with both kinds of callers. [abi.md](abi.md) explains the conventions and how
to mix them.

## Libraries, devices and threads

| option | links |
|---|---|
| `-ramiga-lib` | a shared library: libnix's library startup code instead of a program's |
| `-ramiga-libr` | a shared library whose data is copied for each opener |
| `-ramiga-dev` | a device |
| `-pthread` | the POSIX threads library, as in [examples/pthreads](../examples/pthreads/) |

The `-ramiga-*` options need libnix (`-mcrt=nix20` or `-mcrt=nix13`).

## CPU and FPU

Code runs on the 68000 by default. These options allow the instructions of
a later CPU, and the result no longer runs on a lesser one:

| option | the same as | code for |
|---|---|---|
| `-m68020-60` | | the 68020, tuned for the 68020 to 68060: fast on the A1200, A3000 and A4000, accelerated Amigas and emulators |
| `-m68020-40` | | the 68020, tuned for the 68020 to 68040 |
| `-m68020` | `-march=68020`, `-mcpu=68020` | the 68020 |
| `-m68030` | `-march=68030`, `-mcpu=68030` | the 68030 |
| `-m68040` | `-march=68040`, `-mcpu=68040` | the 68040 |
| `-m68060` | `-march=68060`, `-mcpu=68060` | the 68060 |

Floating point code uses the FPU only with `-m68881` (or `-mhard-float`),
also on the 68040 and 68060, whose FPU is built in. Without it, floating
point is done in software.

### -m68020-40 and -m68020-60

The 68040 and 68060 leave out some instructions of the 68020 and the 68881,
which `68040.library` and `68060.library` emulate in software, far more
slowly. `-m68020-40` and `-m68020-60` generate 68020 code that avoids them,
and schedule instructions for the later CPUs:

| instruction | emulated on | avoided by | instead |
|---|---|---|---|
| `fintrz`, rounding a floating point value toward zero | 68040 | both | a call to `trunc()`; a conversion to an integer changes the FPU rounding mode |
| `fscale`, multiplying by a power of 2 | 68040, 68060 | both | `fmul` |
| `mulu.l` and `muls.l` with a 64-bit result | 68060 | `-m68020-60` | four 16-bit multiplies |
| `fscc`, setting a byte from an FPU comparison | 68060 | `-m68020-60` | a branch |

Limits of these options:

- `-m68020-40` code runs on a 68060 too, but traps on each 64-bit multiply.
- With `-ffast-math -m68881`, the compiler emits `fsin` and `fcos` for
  `sin()` and `cos()` whatever the CPU, and both the 68040 and the 68060
  emulate them.
- Without `-ffast-math`, `sin()` and `cos()` are library calls.
- Neither option uses the 68040's instructions that round to single or
  double precision, so the code still runs on a 68881.

On an emulated 68040, `-m68020-60 -m68881` code is as fast as `-m68040
-m68881` code except where it multiplies 64-bit values, and on a 68060
`-m68060` generates practically the same code as `-m68020-60`:
[Benchwork](https://github.com/codewiz/benchwork/blob/main/results/cpus.md)
has the numbers.

The driver links the runtime libraries built for the options:

| options | libraries |
|---|---|
| none, or `-m68010` | 68000 |
| `-m68020-60` | 68020 |
| `-m68020-60 -m68881` | 68020 with FPU |
| `-fbaserel`, `-resident` | base-relative 68000 |
| `-fbaserel` or `-resident` with `-m68020-60` | base-relative 68020, with FPU for `-m68881` |
| `-fbaserel32`, `-resident32` with `-m68020-60` | 32-bit base-relative 68020, with FPU for `-m68881` |

The 68020 libraries are built with `-m68020-60`, and `-m68020` to `-m68060`
pick them too.

`m68k-amigaos-gcc -print-multi-lib` lists them, and
`m68k-amigaos-gcc <options> -print-multi-directory` names the one a set of
options picks.

## Debugging

`-g` writes DWARF debugging information into a debug hunk of the executable,
which `m68k-amigaos-gdb` reads. AmigaOS ignores it when loading the program;
`m68k-amigaos-strip` removes it. [Debugging](debugging.md) shows gdb at work.
