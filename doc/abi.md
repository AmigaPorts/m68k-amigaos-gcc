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
| integers and pointers | d0 |
| `long long`, structures of up to 8 bytes | d0 and d1 |
| larger structures | memory: the caller passes its address in a1 |
| `float` and `double` | fp0 with `-m68881`; d0, or d0 and d1, without |

Other compilers return the larger structures differently, so a function
that returns one links only with callers built by this compiler:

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

The caller and the function have to agree, so every caller must see the
function's own prototype: a call through a prototype without `__regargs`
passes the arguments on the stack, where a register function doesn't look
for them, and the function reads garbage from its registers. The compiler
warns when a pointer
to a function is converted to a pointer to a function with another
convention:

```
warning: conversion between pointers to functions with different calling conventions [-Wcallconv-mismatch]
```

### Functions with both conventions

With `-mregparm-stack-entry`, a library compiled with register arguments
also works for programs that pass them on the stack, as with SAS/C's
`PARAMETERS=BOTH`. Every public function that takes arguments in registers
gets a second entry point, which loads them from the stack and continues
into the function:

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

The function is there only once, and calls in registers cost nothing extra.
The option goes with `-mregparm`, `-msasregparm` or `__regargs`, which still
choose the registers.

Callers reach the entry point that fits them by its name:

| caller compiled with | calls |
|---|---|
| no register arguments | `_sum` |
| the same register arguments and `-mmangle-regparm` | `@sum`; a function whose registers differ from SAS/C's is named after them instead, such as `_d0d1a0@three` |

**Register callers need `-mmangle-regparm`** or `-mregparm-stack-entry`
themselves. Without it they call `_sum` too, with their arguments in
registers, and the function reads garbage from the stack. With it, calls
through a declaration without a prototype, such as `long sum()` before C23,
pass their arguments on the stack and call `_sum`.

A pointer to a function has the convention of the code that takes its
address. A callback for code that calls it with stack arguments, such as
the comparison function of `qsort()`, still needs `__stdargs`.

These functions have no stack entry, and the compiler warns about them:

- a function with an argument in a register that functions preserve, such
  as d2 with `-mregparm=3`;
- a `__saveallregs` function, unless the declaration names the registers of
  all its register arguments;
- an `__interrupt` function.

The option doesn't work with `-flto`, `-mrtd` or `-mshort`. Programs compiled
with `-flto` can link with a library that has stack entries.

### main() with -mregparm

The startup code of every runtime calls `main()` with its arguments on the
stack, so with `-mregparm` `main()` reads `argc` and `argv` from registers
that hold something else. Declare it with `__stdargs`, or compile it with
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

- functions without arguments: SAS/C calls them `@name` and gcc `_name`;
- arguments in named registers, which the two compilers name differently;
- structures passed or returned by value.

With `-mregparm-stack-entry`, SAS/C code can also call gcc's functions with
arguments in named registers, and those with register arguments from code
compiled with `PARAMETERS=STACK`.

Two linker issues also get in the way. SAS/C's default `code=near` calls
with `bsr.w`, which can't reach gcc's functions in another hunk: build the
SAS/C code with `code=far`. And ld reads SAS/C's `HUNK_DREL32` relocations
as a4-relative, where SAS/C's own linker reads them as absolute.

The details, and the tests that check all this against SAS/C 6.58, are in
gcc's [sas/README](https://github.com/AmigaPorts/gcc/blob/amiga16.2/gcc/testsuite/gcc.target/m68k/amigaos/sas/README).
