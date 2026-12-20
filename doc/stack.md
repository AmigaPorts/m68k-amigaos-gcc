Part of the [Amiga GCC User's Manual](manual.md).

# The stack

An AmigaOS program runs on a stack of fixed size, 4 KB unless the user sets
more. Nothing guards its end: a program that needs more trashes the memory
below it, and the Guru Meditation comes later, somewhere else. Library calls
run on the caller's stack, so they count too.

- [Measuring stack usage](#measuring-stack-usage)
- [Getting more stack](#getting-more-stack)
- [Using less stack](#using-less-stack)
- [Finding an overflow](#finding-an-overflow)

## Measuring stack usage

### On the Amiga

Linked with `-Wl,-u___checkstack`, a program built with `-mcrt=nix20` or
`-mcrt=nix13` reports its stack usage when it exits, on Kickstart 2.0 and
later:

```console
$ m68k-amigaos-gcc -mcrt=nix20 -O2 -Wl,-u___checkstack -o myprog myprog.c
$ myprog
used stack 6688
```

The startup code fills the free stack with a pattern, and the exit code
finds the deepest word overwritten. The number is at most the stack size
plus 4: a number that close to the stack size means the stack overflowed,
not how much the program needs. Run it again with a larger stack to measure.
The other runtimes ignore the option.

Don't use it on Kickstart 1.3: a Shell command runs on a stack the Shell
allocates, not the one the task structure describes, and the fill trashes
the memory in between.

With ixemul, enable "Show stack usage" in `ixprefs` (`ixprefs -u 1`), then
start `ixstack -s` before the program: it prints the stack size and usage of
each ixemul program as it exits, until Ctrl-C.

### In volamos

`--stack-report` works with every runtime:

```console
$ volamos --stack 10000 --stack-report myprog
...
volamos: stack at 0x009fd8f0 (task 0x002000d4): 288/10000 bytes used (2.9%)
```

volamos checks the stack pointer only at library calls, so the true maximum
can be higher.

### At compile time

| option | |
|---|---|
| `-fstack-usage` | writes each function's frame size to a `.su` file |
| `-Wstack-usage=1000` | warns about functions with frames over 1000 bytes, or of unknown size |
| `-Walloca`, `-Wvla` | warn about `alloca()` and variable-length arrays |
| `-fcallgraph-info=su` | writes the call graph with the frame sizes to a `.ci` file |

A frame excludes the functions it calls: the stack a call chain needs is the
sum of its frames.

## Getting more stack

### Stack command and icons

`Stack 40000` sets the stack of the commands started from that Shell. For a
program started from Workbench, set it in the icon's Information window.

### A stack cookie, for any runtime

A `$STACK:` string in the executable tells the Shell and Workbench the
minimum stack the program needs:

```c
// stack.c
[[gnu::used]] char stack_cookie[] = "$STACK:40000";
```

```shell
m68k-amigaos-gcc -mcrt=newlib -O2 -o myprog stack.c myprog.c
```

- The Shell reads it from version 45, as in AmigaOS 3.9, and `workbench.library`
  from 45.165. Older versions ignore it.
- The Shell scans only the first KB of each hunk. Keep the cookie in a file of
  its own, first on the command line, and not `const`: then it opens the data
  hunk, where constants would land among the code.
- `-Wl,--gc-sections` drops the cookie, as it drops a `$VER:` string (see
  [small.md](small.md#-ffunction-sections--fdata-sections--wl--gc-sections)):
  pass `-Wl,-u,_stack_cookie` to keep it.
- The size is in decimal bytes.

### A minimum in the program

libnix, clib2 and ixemul check the stack at startup. If it's smaller than the
program's minimum, they allocate a larger one, and free it at exit. This works
on any Kickstart the runtime supports:

| runtime | variable | default |
|---|---|---|
| `-mcrt=nix20`, `-mcrt=nix13` | `unsigned long __stack`, with a reference to `__stkinit()` | none |
| `-mcrt=clib2` | `unsigned int __stack_size` | none |
| `-mcrt=ixemul` | `unsigned long __stack` | 16384 |

With libnix:

```c
unsigned long __stack = 40000;

// Pulls in the startup code that allocates the stack.
extern void __stkinit(void);
void (*keep_stkinit)(void) = __stkinit;
```

In C++, declare `__stkinit()` `extern "C"`. newlib and `-mcrt=library` have
no such variable: use the stack cookie.

`ixstack 40000 myprog` sets the minimum of an ixemul executable.

### Threads

Every thread has its own stack, so code that needs a lot of it can also run in
a thread:

| created with | stack size |
|---|---|
| `std::thread` | the creator's, at least 32768 |
| `pthread_create()` | the creator's, or the one from `pthread_attr_setstacksize()` |
| `CreateNewProc()` | `NP_StackSize`, 4000 if not given |

## Using less stack

- Large local arrays are the usual culprit. Make them `static`, unless the
  function is recursive or runs in several threads, or `malloc()` them.
- `alloca()` and variable-length arrays live on the stack too.
- Turn deep recursion into a loop.

## Finding an overflow

volamos checks the stack pointer at each library call, and stops a program
whose stack overflowed with exit status 98:

```console
$ volamos --stack 10000 myprog
volamos: myprog: stack overflow: A7 0x009fd838 is outside the current task's stack bounds [0x009fd8f0, 0x00a00000] -- try running with a larger --stack
```

Its default stack is 64 KB, which hides the problem: test with `--stack` set
to what the program gets on the Amiga. The smallest is 4096 bytes: volamos
rounds a smaller `--stack` up to it.

An overflow between two library calls that runs into other memory goes
unnoticed, and a stack the program allocates and switches to itself is not
the one `--stack` sets. The [`--stack`
reference](https://sidick.github.io/volamos/latest/CLI-Reference/#-stack-size)
has the details.

GCC's own options are of little help:

| option | |
|---|---|
| `-fstack-protector-strong` | catches writes past the end of a local array when the function returns, not a stack overflow. Links only with newlib |
| `-fstack-limit-symbol=`, `-fstack-limit-register=` | don't use them: gcc ignores them with a warning on the 68000, and from `-m68020` up `-fstack-limit-symbol=` compares the stack pointer with the symbol's address, fixed at link time, while the stack is allocated at run time |
| `-fstack-check` | don't use it: it probes the memory below the stack, expecting an MMU guard page, and trashes whatever is there |

The stack never grows at run time: the `-mstackextend` option of GCC 2.95 and
GCC 6 is gone, and `__stackext` is ignored.
