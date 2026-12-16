Part of the [Amiga GCC User's Manual](manual.md).

# Calling conventions

How functions pass their arguments and return values: on the stack, in
registers the compiler picks, or in registers the function names. The
[options](options.md#register-arguments) and [keywords](attributes.md)
that choose between them are listed on their own pages; this page explains
and compares them.

## Registers

| registers | use | kept across calls |
|---|---|---|
| d0, d1, a0, a1, fp0, fp1 | scratch, arguments in registers, return values | no |
| d2-d7, a2, a3, fp2-fp7 | the function's own | yes |
| a4 | the data base in [base-relative](options.md#addressing-data) code | yes |
| a5 | the frame pointer at `-O0` or with `-fno-omit-frame-pointer`; otherwise free | yes |
| a6 | the library base when calling AmigaOS libraries | yes |
| a7 | the stack pointer | |

## Return values

| type | returned in |
|---|---|
| integers, pointers, structures of 1, 2 or 4 bytes | d0 |
| `long long`, structures of 8 bytes | d0 and d1 |
| all other structures | memory: the caller passes its address in a1 |
| floating point values, with `-m68881` | fp0 |
| floating point values, without | `float`: d0; `double`: d0 and d1; `long double`: memory, as a structure |

A structure of two or more `char`s and nothing wider is always returned in
memory.

`-mfp-ret-also-in-d0` is for the FPU build of a shared library, such as
ixemul.library, that programs compiled without `-m68881` or by GCC 2.95 also
use. Both expect floating point values in d0 and d1. With this option,
functions return a `float` in fp0 and d0, and a `double` in fp0, d0 and d1.

Compile only the library with it: programs compiled with `-m68881` still
read the value from fp0. Arguments and `long double` values are passed and
returned as without the option.

Other compilers expect the address of a structure in memory elsewhere, so a
function that returns one works only with callers built by this compiler:

| compiler | address of the returned structure |
|---|---|
| this one | a1 |
| GCC 6 | a0 |
| SAS/C | on the stack, as a hidden first argument |
| vbcc | on the stack, as a hidden first argument; structures of up to 16 bytes come back in d0, d1, a0 and a1 |

This includes `_Complex double` and `_Complex long double` results:
`cexp()` and the other complex functions of a libm built by GCC 6 don't
work with this compiler.

## Stack arguments

By default, every argument goes on the stack: pushed from the last to the
first, each taking at least 4 bytes, and removed by the caller. This is what
code compiled without any of the options below does, and what C runtimes,
libraries and other compilers expect unless their headers say otherwise.

`__stdargs`, or `[[gnu::stkparm]]`, keeps the arguments of a
function on the stack, also in code compiled with `-mregparm`. The runtimes'
headers declare their functions this way, so they keep working when a
program uses register arguments.

## Register arguments

`-mregparm` on the command line, or `__regargs` (`[[gnu::regparm(2)]]`) on a
function, passes the first arguments in registers:

- up to two integers in d0 and d1;
- up to two pointers in a0 and a1;
- with an FPU, up to two floating point values in fp0 and fp1;
- an integer or pointer with no register of its kind left takes a free one
  of the other kind;
- the rest go on the stack.

`-mregparm=N` and `[[gnu::regparm(N)]]` allow N of each kind. `-msasregparm` puts an
integer or pointer on the stack when the registers of its own kind are
exhausted, as SAS/C's `__regargs` does. Register arguments make code about
3% smaller and up to
10% faster on call-heavy code ([Benchwork](https://github.com/codewiz/benchwork/blob/main/results/regparm.md)).

## Arguments in named registers

A parameter can name its register, as AmigaOS library functions and hooks
take their arguments:

```c
LONG MyFunc(LONG value __asm("d2"), struct Node *node __asm("a2"));
```

The caller puts each argument in its register; the function saves the
registers that it must keep, d2 and a2 here, as usual.

a5 can't be named: `__asm("a5")` on a parameter fails with "register 'a5'
is reserved for the frame or stack pointer", at every optimization level.

A named register must be able to hold the argument:

- **wider values:** an argument wider than its register takes the
  registers after it. A `long long`, a `double` without an FPU or a
  `_Complex int` named d0 takes d0 and d1, and `-mregparm` places the
  arguments after it in the registers left. Two arguments that share a
  register are an error.
- **FP registers:** fp0 to fp7 hold a floating point argument of any size,
  one each, and only with an FPU (`-m68881`). A `_Complex double` takes two,
  so fp7 can't hold one.
- **anything else** is an error, such as "register 'fp0' cannot hold an
  argument of type 'double'" without an FPU, or a structure with no integer
  mode in a data register.

A hook, for example, is called with the hook in a0, the object in a2 and
the message in a1:

```c
ULONG hook_func(struct Hook *h __asm("a0"), APTR obj __asm("a2"), APTR msg __asm("a1"));
```

In base-relative code it also needs `__saveds`, because the OS calls it
with its own a4, not the program's.

## Calling AmigaOS libraries

A library function takes the library base in a6 and its arguments in the
registers its `.fd` or `.sfd` file names. The NDK's `proto/` headers do this:
`#include <proto/exec.h>` declares exec's functions as macros that load
those registers and call through the library base, with no stubs to link.
A library function may change d0, d1, a0 and a1, and returns its result in
d0. [libraries.md](libraries.md) covers opening libraries and building them.

The few library functions that take an argument in a5, such as exec's
`Supervisor()` and graphics' `LockLayerRom()`, can't be declared that way,
because a5 can't be named (see above). Their macros in the NDK's `inline/`
headers pass the argument in d7 instead, and swap d7 and a5 around the call
with `exg`.

## Mixing conventions

The caller and the function have to use the same convention, so every caller
must see the function's own prototype. If the prototype lacks `__regargs`, for
example, the caller passes the arguments on the stack, while the function
reads them from registers. The compiler warns when a pointer to a function is
converted to a pointer to a function with another convention:

```
warning: conversion between pointers to functions with different calling conventions [-Wcallconv-mismatch]
```

Compile all objects and static libraries of a program with the same release of
the toolchain. The internal functions that the compiler calls, such as
libgcc's for a 32-bit division on the 68000, and their conventions can change
in each release.

### Functions with both conventions

`-mregparm-stack-entry` is for a library with register arguments that
programs with stack arguments also use. It works like SAS/C's
`PARAMETERS=BOTH`: every public function with register arguments gets a
second entry point, which loads the registers from the stack:

```c
long sum(long a, long b, long *p) { return a + b + *p; }
```

```
_sum:                           ; arguments on the stack
	movem.l 4(sp),d0/d1/a0
"@sum":                         ; arguments in registers
	add.l d1,d0
	add.l (a0),d0
	rts
```

Calls with register arguments don't get slower. The registers are those of
`-mregparm`, `-msasregparm` or `__regargs`, one of which is needed as well.

The two entry points have different names:

| caller compiled with | calls |
|---|---|
| no register arguments | `_sum` |
| the same register arguments and `-mmangle-regparm` | `@sum`, or a name with the registers, such as `_d0d1a0@three`, if they aren't those that SAS/C uses |

**Callers with register arguments need `-mmangle-regparm`** or
`-mregparm-stack-entry`. Without either, they also call `_sum`, which looks
for the arguments on the stack. With one of them, only calls without a
prototype, such as after `long sum();` before C23, use the stack and `_sum`.

**Pointers** to a function follow the convention of the code that takes its
address:

- A callback for code that uses stack arguments, such as the comparison
  function of `qsort()`, still needs `__stdargs`.
- Virtual functions in C++ are called through pointers in the class's
  vtable. So all code that calls them needs the convention of the class.
- `&sum` has a different value in each kind of code: don't compare them.

The compiler warns about functions that can't have a stack entry:

- those with an argument in a register that functions must preserve, such as
  d2 with `-mregparm=3`;
- `__saveallregs` functions, unless the declaration names the registers of
  all register arguments;
- `__interrupt` functions.

The option can't be combined with `-flto`, `-mrtd` or `-mshort`. But programs
compiled with `-flto` can use a library compiled with this option.

### main() with -mregparm

The startup code of every runtime passes the arguments of `main()` on the
stack. With `-mregparm`, `main()` would read `argc` and `argv` from registers
instead. Declare it with `__stdargs`, or compile it with
`-mregparm-stack-entry`:

```c
int __stdargs main(int argc, char **argv)
```

## SAS/C

`-msasregparm -mmangle-regparm` makes gcc's register functions take their
arguments where SAS/C's `__regargs` functions do, and gives them SAS/C's
`@name` symbols, so that objects of the two compilers call each other.
Integer, pointer, `char`, `short` and, with an FPU, `double` arguments
match, in registers and on the stack. They don't match for:

- functions without arguments that gcc calls: it calls `_name`, but SAS/C
  defines `@name`;
- arguments in named registers, which the two compilers name differently;
- structures passed or returned by value.

With `-mregparm-stack-entry`, SAS/C code can also call gcc functions with
arguments in named registers. And SAS/C code compiled with `PARAMETERS=STACK`
can call gcc functions with register arguments.

Two linker issues also get in the way. SAS/C's default `code=near` calls
with `bsr.w`, which can't reach gcc's functions in another hunk: build the
SAS/C code with `code=far`. And ld reads SAS/C's `HUNK_DREL32` relocations
as a4-relative, where SAS/C's own linker reads them as absolute.

The details, and the tests that check all this against SAS/C 6.58, are in
gcc's [sas/README](https://github.com/AmigaPorts/gcc/blob/amiga16.2/gcc/testsuite/gcc.target/m68k/amigaos/sas/README).
