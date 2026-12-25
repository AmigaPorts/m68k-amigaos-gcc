Part of the [Amiga GCC User's Manual](manual.md).

# Small programs

Most of the code in a small program comes from the C runtime: the startup code
and the library functions that the program calls. Compiler options reduce the
size of the rest.

## The C runtime

[C runtimes](runtimes.md#size-of-programs) lists the size of the same
programs with each runtime. libnix (`-mcrt=nix20`, or `-mcrt=nix13` for
Kickstart 1.3) produces the smallest programs: an empty one is under 2 KB,
compared to about 5 KB with newlib and 15 KB with clib2. With `-mcrt=library`,
programs share most of libnix through `libnix4.library`.

## Options

| option | effect |
|---|---|
| `-Os` | optimizes for size |
| `-s` | strips the symbol table and the debug information |
| `-fbaserel` | a4-relative data: shorter instructions and fewer relocations, see [options.md](options.md#addressing-data) |
| `-mpcrel` | PC-relative references: fewer relocations, see [options.md](options.md#code-model) |
| `-msmall-code` | 16-bit branches only, see [options.md](options.md#code-model) |
| `-flto` | link-time optimization: inlines functions across source files and drops unreachable symbols, see [below](#-flto) |
| `-mregparm=N` | passes the first N arguments in registers: shorter calls, see [below](#-mregparmn) |
| `-Wl,--gc-sections` | drops unused functions and variables from libstdc++, and unused inline functions from the program, see [below](#-wl--gc-sections) |
| `-ffunction-sections -fdata-sections -Wl,--gc-sections` | drops unreferenced functions and variables, see [below](#-ffunction-sections--fdata-sections--wl--gc-sections) |
| `-fno-exceptions`, `-fno-rtti`, `-fno-threadsafe-statics` | C++ without exception handling, type information or thread-safe `static` variables, see [C++](#c) |
| `-m68020-60` | 68020 instructions, such as 32-bit multiplication and division, instead of calls; the program no longer runs on a 68000, see [options.md](options.md#cpu-and-fpu) |
| `-m68881` | with a 68020 or later CPU, FPU instructions instead of the software floating point in libgcc and libm |

`puts("hello, world")` with libnix and `-Os -s` is 5464 bytes, and 4660 with
`-fbaserel`. `-mpcrel` and `-msmall-code` have little effect on a program with
a C runtime, because its libraries are built without them. The program without
startup code below is 188 bytes, and 168 with `-mpcrel`.

`-m68020-60` and `-m68881` reduce the size of programs with a lot of
arithmetic: one with a loop of 32-bit multiplications and divisions, `sqrt()`,
`sin()` and `pow()` is 5452 bytes with libnix and `-Os -s`, 5284 with
`-m68020-60`, and 4524 with `-m68020-60 -m68881`. However, libnix's libm for
the FPU is optimized for speed: `printf()` with `-lm` grows by about 7 KB with
`-m68881`, see [C runtimes](runtimes.md#libnix).

The following options are most effective on large programs, with many
functions and source files. Each has its own requirements.

### -flto

Enables Link Time Optimizations: gcc optimizes the whole program at link
time, inlining functions across source files. A program that consists of a
single source file is unaffected.

- Pass `-flto` both when compiling and when linking, with the same `-O`
  option.
- gcc drops unreferenced functions and global variables. Use `[[gnu::used]]`
  to keep those that are only referenced by an `asm()` string, or found by
  scanning the program:
  - the entry point of a program without startup code, such as `start()`
    below;
  - a `$VER:` string;
  - the Resident structure of a library or device.

### -mregparm=N

Passes the first N arguments of each kind in registers instead of on the
stack, see [abi.md](abi.md#register-arguments). `-mregparm=3` can shrink a
large program by about 3%: [Benchwork results](https://github.com/codewiz/benchwork/blob/main/results/regparm.md).

A function that is called by code built without the option receives its
arguments on the stack, and must be declared `__stdargs`:

- `main()`, which the startup code calls, see [abi.md](abi.md#main-with--mregparm);
- a callback passed to a library, such as the comparison function of
  `qsort()`. gcc warns about these, see [abi.md](abi.md#mixing-conventions);
- a function written in assembler that reads its arguments from the stack.

The functions of the C runtime require no change: its headers declare them
`__stdargs`.

### -Wl,--gc-sections

The linker drops unreferenced sections. This removes unused functions and
variables from libraries built with `-ffunction-sections -fdata-sections`,
such as libstdc++, and unused inline functions and template instantiations,
which gcc always places in separate sections. The other functions in a source
file share one section, and can still call each other with short branches.

With newlib and `-Os -s`, the program in [C++](#c) shrinks by 6%, from 128,652
to 120,764 bytes. C programs benefit little: most source files in newlib,
libnix and clib2 define a single function, so the linker already takes only
the functions that are called.

Constructors, destructors, and the functions registered with libnix's
`ADD2INIT()` and `ADD2EXIT()` are always kept.

An unreferenced symbol, such as a `$VER:` string, is kept if it is in the same
section as referenced code. In a separate source file, such as `version.c`, it
is dropped: to keep it, make it global and pass `-Wl,-u,_<symbol>`.

### -ffunction-sections -fdata-sections -Wl,--gc-sections

This simpler technique is superseded by `-flto`. It often makes programs
larger and slower, because functions in the same source file can no longer
call each other with short branches: the program below grows from 188 to 204
bytes.

The compiler places each function and variable in a separate section, and the
linker drops unreferenced sections. It is useful when the source files contain
unused code, such as a bundled library.

- All three options are required: without `-Wl,--gc-sections`, the other
  two only make the program slightly larger.
- In a program linked with a C runtime, the linker also drops symbols that
  are found by scanning the program, even those marked `[[gnu::used]]`: a
  `$VER:` string, or the Resident structure of a library or device. Make
  such a symbol global and pass `-Wl,-u,_<symbol>`.
  `[[gnu::retain]]`, which keeps such symbols on ELF targets, is not
  supported by the m68k-amigaos target: it relies on an ELF section flag
  that the Hunk object format lacks.
- A program without startup code is a special case. The linker drops
  nothing from it, and with `-flto` it drops everything: `-Wl,-u,_start`
  keeps the entry point of the program below, and each `$VER:` string
  needs its own `-Wl,-u`.

## C++

| option | effect |
|---|---|
| `-fno-exceptions` | no exception handling: `throw` and `try` are errors, the program has no exception tables, and `new` aborts instead of throwing `std::bad_alloc` |
| `-fno-rtti` | no type information: `typeid`, and `dynamic_cast` other than upcasts, are errors |
| `-fno-threadsafe-statics` | no locking in the dynamic initialization of function-local `static` variables: for single-threaded programs |

With `-fno-exceptions`, g++ also omits the exception handling runtime, and
links an `operator new` that aborts when out of memory. libstdc++ itself is
built with exceptions, so calling functions that can throw, such as
`std::vector::push_back()`, still links the runtime. With newlib and `-Os -s`:

| program | default | `-fno-exceptions -fno-rtti` | `-fno-exceptions -fno-rtti -Wl,--gc-sections` |
|---|---|---|---|
| an empty `main()` | 17,328 | 4,808 | 4,808 |
| `new` and `delete` of an `int` | 102,816 | 12,024 | 11,568 |
| the program below | 128,652 | 128,020 | 120,132 |

```c++
#include <cstdio>
#include <memory>
#include <vector>

struct Shape {
    virtual ~Shape() = default;
    virtual int area() const = 0;
};

struct Square : Shape {
    int side;
    explicit Square(int s) : side(s) {}
    int area() const override { return side * side; }
};

int main()
{
    std::vector<std::unique_ptr<Shape>> shapes;
    for (int i = 1; i <= 4; i++) {
        shapes.push_back(std::make_unique<Square>(i));
    }

    int total = 0;
    for (const auto &s : shapes) {
        total += s->area();
    }
    std::printf("%d\n", total);
    return 0;
}
```

`-fno-exceptions` and `-fno-rtti` save more in a program that defines many
polymorphic classes, and functions with local objects that have non-trivial
destructors, and that links few functions from libstdc++.a.

`-fno-threadsafe-statics` saves about 1.5 KB of locking code from libstdc++ in
a program with function-local `static` variables that require dynamic
initialization, such as:

```c++
const Table &table()
{
    static Table t;
    return t;
}
```

Constant initialization, as in `static int n = 1;`, requires no locking.

## Without startup code

A program that calls only AmigaOS libraries needs no C runtime.
[examples/nostartup](../examples/nostartup/) prints its arguments using only
exec and dos.library, in 188 bytes with `-Os -s`:

```c
__asm__("\t.text\n\tjra _start");

#define __NOLIBBASE__
#include <proto/exec.h>
#include <proto/dos.h>

// used: only the asm above calls it, which -flto doesn't see
[[gnu::used]] LONG start(STRPTR args __asm("a0"), LONG len __asm("d0"))
{
    // Load a local SysBase variable from AbsExecBase. The absolute address
    // 4 is in slow Chip memory, and can be even slower on systems running
    // MuForce or similar debug tools.
    struct ExecBase *SysBase = *(struct ExecBase **)4;

    // V34 is Kickstart 1.3. Output() and Write() are in every version, so 0
    // would work too, and OldOpenLibrary() would save a few more bytes.
    struct Library *DOSBase = OpenLibrary((CONST_STRPTR)"dos.library", 34);

    if (DOSBase == nullptr) {
        return RETURN_FAIL;
    }

    static const char msg[] = "Hello, World, with the arguments: ";
    BPTR out = Output();
    Write(out, (APTR)msg, sizeof(msg) - 1);
    Write(out, args, len);

    CloseLibrary(DOSBase);
    return RETURN_OK;
}
```

```shell
m68k-amigaos-gcc -Os -s -nostdlib -o hello hello.c
```

`-nostdlib` combines `-nostartfiles` (no startup code) and `-nodefaultlibs` (no
libraries).

The program has to do what the startup code normally does:

- AmigaOS starts a program at the first byte of its code, with the arguments
  in a0 and their length in d0, and expects the return code in d0. gcc may
  place strings and other functions before `start()`, so the program begins
  with a jump to it, in a top-level `asm`, which gcc emits before the functions
  in the file. With several source files, the one with the jump must come
  first on the linker command line.
- The program must open the libraries it uses, except exec, whose base is at
  address 4. With `__NOLIBBASE__`, the library bases can be local variables,
  see [Libraries](libraries.md#library-bases-that-arent-global-variables).
- `-nostdlib` also omits libgcc: add `-lgcc` if the program needs its
  arithmetic functions, such as 32-bit multiplication and division on the
  68000, or 64-bit arithmetic.
- `-fbaserel` requires the startup code, which initializes a4: without it, a
  program with global variables fails to link. `-mpcrel` does not require it.
- A program started from Workbench receives a message, and must reply to it
  before exiting. This example only runs from a shell.
