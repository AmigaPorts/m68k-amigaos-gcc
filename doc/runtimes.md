Part of the [Amiga GCC User's Manual](manual.md).

# C runtimes

A program links one C runtime, chosen with `-mcrt=`:

| option | runtime | for |
|---|---|---|
| `-mcrt=nix20` | libnix | native Amiga programs, Kickstart 2.0 and later: the recommended choice, with the smallest executables |
| `-mcrt=nix13` | libnix | the same for Kickstart 1.3, with the NDK 1.3 headers from `ndk13-include`; defines `__KICK13__` |
| `-mcrt=library` | libnix | the same as `nix20`, in the shared `libnix4.library` |
| `-mcrt=newlib` | newlib | the default without `-mcrt=`: portable code, with good POSIX and C99 compatibility and some C11 and C23 features, time zones, and the only thread-safe C library, but larger executables |
| `-mcrt=ixemul` | ixemul | Unix programs: `ixemul.library` emulates much of a Unix system |
| `-mcrt=clib2` | clib2 | portable code that needs correct math, with full precision `long double` and UTF-8 |
| `-noixemul` | libnix | the same as `-mcrt=nix20`, under an older name: prefer `-mcrt=nix20` |

**Important:** pass the same `-mcrt=` when compiling and when linking. It
picks the headers when compiling, and the startup code and libraries when
linking, so an object compiled for one runtime and linked with another
fails at run time, without a diagnostic from the linker.

## Optional newlib.library

The classic `make TARGET=m68k-amigaos all` build installs
`$PREFIX/m68k-amigaos/newlib.library` and the import archives.
You can also build just that target with `make TARGET=m68k-amigaos newlib.library`.
Copy the library to `LIBS:` on the classic Amiga. To opt in, put
`-lnewlib` after the application objects when linking.

```sh
m68k-amigaos-gcc -mcrt=newlib main.o -lnewlib -o app
```

This shares 63 stateless functions, including `qsort`, `bsearch` and
`strstr`. Startup, errno, stdio, the heap and thread state stay in the
executable. Only programs that import a function need the library.
Version 1 requires the program's `__oslibversion` minimum to be at most 1.
Omit `-lnewlib` for the usual static link. The AmigaOS 4 library with the
same name is for PowerPC and uses a different interface.

## Size of programs

The executables built with `-Os` for the 68000, stripped, in bytes:

| runtime | empty | hello | `%f` | date | minigzip |
|---|---:|---:|---:|---:|---:|
| `-mcrt=nix20` | 1928 | 5476 | 15256 | 7904 | 66328 |
| `-mcrt=nix13` | 2152 | 5708 | 15516 | 8100 | 66796 |
| `-mcrt=library` | 1928 | 2340 | 12196 | 2508 | 53688 |
| `-mcrt=newlib` | 4792 | 12984 | 39140 | 36628 | 104684 |
| `-mcrt=clib2` | 15244 | 15680 | 28780 | 22956 | 79820 |
| `-mcrt=ixemul` | 1980 | 2028 | 2956 | 9484 | 52748 |

- empty: `int main(void) { return 0; }`, the startup code alone
- hello: `puts("hello, world")`, which adds stdio
- `%f`: `printf("%f\n", x)`, which adds floating-point formatting
- date: `strftime(buf, sizeof(buf), "%c", localtime(&t))`, which adds time zones and dates
- minigzip: zlib 1.4's example program, a typical C program: file I/O through stdio and POSIX calls, `malloc()` and the string functions, plus about 50 KB of its own code

`-mcrt=library` and `-mcrt=ixemul` keep most of the C library in a shared
library, `libnix4.library` or `ixemul.library`, which these sizes leave out.
libnix's floating-point `printf()` comes from libm, and so is linked into
the program even with `-mcrt=library`.

<details>
<summary>How to reproduce the size table</summary>

To reproduce the table, write the four small programs:

```c
// empty.c
int main(void)
{
    return 0;
}

// hello.c
#include <stdio.h>

int main(void)
{
    puts("hello, world");
    return 0;
}

// printf-f.c
#include <stdio.h>

int main(int argc, char **argv)
{
    printf("%f\n", argc * 3.14159);
    return 0;
}

// date.c
#include <stdio.h>
#include <time.h>

int main(void)
{
    char buf[64];
    const time_t t = time(nullptr);

    strftime(buf, sizeof(buf), "%c", localtime(&t));
    puts(buf);
    return 0;
}
```

and build them with each runtime, and minigzip from the zlib sources that
`make zlib` unpacks in `projects/` of the toolchain checkout, with the
changes zlib needs on AmigaOS; `-s` links them stripped:

```shell
z=<toolchain checkout>/projects/zlib-1.4
for crt in nix20 nix13 library newlib clib2 ixemul; do
  for p in empty hello printf-f date; do
    m68k-amigaos-gcc -mcrt=$crt -Os -s -o $p-$crt $p.c -lm
  done
  m68k-amigaos-gcc -mcrt=$crt -Os -s -DZ_HAVE_UNISTD_H -I$z \
    -o minigzip-$crt $z/test/minigzip.c \
    $z/{adler32,crc32,deflate,inflate,inffast,inftrees,trees,zutil,gzlib,gzread,gzwrite,gzclose}.c
done
ls -l *-nix20 *-nix13 *-library *-newlib *-clib2 *-ixemul
```

</details>

## Features

| | libnix | newlib | ixemul | clib2 |
|---|---|---|---|---|
| minimum Kickstart | 2.0 (V36)[^nix13] | 2.0 (V36) | 2.04 (V37) | 2.04 (V37) |
| C99 math | all functions | all functions, with `-lm` | the C89 functions | all functions, with `-lm` |
| `long double` math | computed in `double` | full precision[^ldio] | none | full precision |
| `long long` | yes | yes | yes | yes |
| sockets (see [Sockets](#sockets)) | `-lsocket` | no | `ixnet.library` | `-lnet` |
| random numbers | yes[^entropy] | yes[^entropy] | no | no |
| locale at startup | "C" | "C" | "C" | `locale.library`'s |
| `setlocale()` | `locale.library` | no | no | `locale.library` |
| time zone | none: the clock is UTC | `locale.library`'s, or `TZ`[^tz] | `TZ` | `locale.library`'s |
| wide character I/O | no | yes | no | yes |
| UTF-8 | no | no | no | yes[^utf8] |
| threads | `-pthread`, but stdio isn't thread-safe | `-pthread`, with a thread-safe C library | no | no |
| stack overflow check | no | no | no | no |
| stack usage report | `-Wl,-u___checkstack` | no | `ixstack -s` | no |
| minimum stack (see [stack.md](stack.md#a-minimum-in-the-program)) | `__stack` with `__stkinit()` | no | `__stack` | `__stack_size` |
| C++ | yes | yes | without exceptions and iostreams | yes, but not `std::random_device` |
| Workbench startup | yes | yes | yes | yes |

[^nix13]: 1.3 (V34) with `-mcrt=nix13`.
[^ldio]: `printf()` and `scanf()` convert `long double` through `double`, so `%Lf` has only 17 significant digits.
[^utf8]: when the locale name given to `setlocale()` contains `UTF-8`.
[^tz]: set by the program with `setenv()`: newlib's `getenv()` doesn't see AmigaDOS variables.
[^entropy]: the seed comes from the E-clock, the date and exec's counters; it is not cryptographically secure and can repeat under deterministic emulation.

### C headers

`✅` means unqualified usable support. A ✅ or ❌ followed by a footnote marker
links to a qualification or failure; an empty cell means missing or not
linkable. A declaration alone does not count: libnix's own and newlib's
headers can declare functions that libnix doesn't implement.

| Header | Standard | libnix | newlib | ixemul | clib2 |
|---|---|:---:|:---:|:---:|:---:|
| `<fenv.h>` | C99 | ✅[^fenv] | ✅[^fenv] | ✅[^fenv] | ✅[^fenv] |
| `<threads.h>` | C11 | ❌[^threads] | ❌[^threads] | ❌[^threads] | ❌[^threads] |
| `<uchar.h>` | C11 |  |  |  | ❌[^uchar] |
| `<stdbit.h>` | C23 | ✅[^stdbit] | ✅[^stdbit] | ✅[^stdbit] | ✅[^stdbit] |
| `<stdckdint.h>` | C23 | ✅ | ✅ | ✅ | ✅ |

[^fenv]: **`<fenv.h>`**: the common inline header on libnix, newlib and ixemul, with soft-float stubs; clib2 needs `-lm`. ixemul falls through to this header even though it has no own `<fenv.h>`.
[^stdbit]: **`<stdbit.h>`**: calls are GCC builtins on every runtime; taking a function's address needs newlib's `libc.a`.
[^threads]: **`<threads.h>`**: an `#error` stub on every runtime.
[^uchar]: **clib2 `<uchar.h>`**: functions are stubs that return 0.

### C and POSIX functions

| Function | Standard | libnix | newlib | ixemul | clib2 |
|---|---|:---:|:---:|:---:|:---:|
| `getenv()` | C89 | ✅ | ✅ | ✅ | ✅ |
| `raise()` | C89 | ✅ | ✅ | ✅ | ✅ |
| `rename()` | C89 | ✅ | ✅ | ✅ | ✅ |
| `signal()` | C89 | ✅ | ✅ | ✅ | ✅ |
| `system()` | C89 | ✅ | ✅ | ✅ | ✅ |
| `aligned_alloc()` | C11 |  |  |  |  |
| `quick_exit()` | C11 |  | ✅ |  |  |
| `strfromd()` | C11 |  |  |  |  |
| `timespec_get()` | C11 |  |  |  |  |
| `memccpy()` | C23 |  | ✅ | ✅ | ✅ |
| `strdup()` | C23 | ✅ | ✅ | ✅ | ✅ |
| `strndup()` | C23 | ✅ | ✅ | ✅ | ✅ |
| `access()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `chdir()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `clock_gettime()` | POSIX | ✅ | ✅ | ✅ |  |
| `dup()` | POSIX | ✅ |  | ✅ | ✅ |
| `dup2()` | POSIX | ✅ |  | ✅ | ✅ |
| `exec*()` | POSIX | ❌[^libnix] |  | ✅ | ✅[^libs] |
| `fcntl()` | POSIX | ✅ |  | ✅ | ✅ |
| `fork()` | POSIX | ❌[^fork] |  | ❌[^fork] |  |
| `fstat()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `getcwd()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `getpid()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `getrlimit()` | POSIX | ✅ | ✅ | ✅ | ✅[^libs] |
| `gettimeofday()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `glob()` | POSIX |  |  | ✅ |  |
| `kill()` | POSIX | ✅[^kill] | ✅[^kill] | ✅ | ✅[^kill] |
| `link()` | POSIX | ❌[^libnix] | ✅ | ✅ | ✅ |
| `lstat()` | POSIX | ❌[^libnix] | ✅ | ✅ | ✅ |
| `mkdir()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `mmap()` | POSIX |  |  | ❌[^mmap] |  |
| `mkstemp()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `nanosleep()` | POSIX | ✅ |  | ✅ |  |
| `open()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `opendir()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `pipe()` | POSIX | ✅ | ✅[^newlib] | ✅ | ✅ |
| `poll()` | POSIX | ✅[^libs] |  | ✅ |  |
| `popen()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `posix_spawn()` | POSIX | ✅ | ✅ |  |  |
| `realpath()` | POSIX | ✅ |  | ✅ | ✅ |
| `regcomp()` | POSIX |  |  | ✅ |  |
| `select()` | POSIX | ✅[^libs] |  | ✅ | ✅[^libs] |
| `setenv()` | POSIX | ✅ | ✅[^newlib] | ✅ | ✅ |
| `sigaction()` | POSIX |  |  | ✅ |  |
| `sleep()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `stat()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `symlink()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `usleep()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `utime()` | POSIX | ✅ | ✅ | ✅ | ✅ |
| `vfork()` | POSIX |  |  | ✅ |  |
| `waitpid()` | POSIX | ✅ | ✅ | ✅ |  |
| `getopt_long()` | GNU | ✅ | ✅ |  | ✅[^libs] |

[^libnix]: **libnix qualifications**: `execv()`, `execve()`, `execvp()` and `execlp()` run a command and return instead of replacing the process image; `execl()` and `execle()` are missing. `link()` creates a soft link, and `lstat()` follows symlinks like `stat()`.
[^libs]: **Link libraries**: libnix's `select()` and `poll()` need `-lsocket`; clib2's `select()` needs `-lnet`, and its `exec*()`, `getrlimit()` and `getopt_long()` need `-lunix`.
[^fork]: **`fork()`**: creates no child on any runtime; libnix returns 0 in the same process, and ixemul fails with `ENOSYS`.
[^kill]: **`kill()`**: libnix, newlib and clib2 are limited to `SIGINT` and `SIGTERM`; clib2 delivers `SIGINT` from Ctrl-C.
[^mmap]: **ixemul `mmap()`**: copies instead of mapping.
[^newlib]: **newlib qualifications**: `pipe()` connects threads of one program, `setenv()` changes only the program's copy, and `aligned_alloc()` is declared but doesn't link.

### Consoles, files and pipes

`fstat()` tells the kind of an AmigaDOS handle differently in each runtime:

| handle | libnix | newlib | ixemul | clib2 |
|---|---|---|---|---|
| console, `NIL:` | `S_IFCHR` | `S_IFCHR` | `S_IFCHR` | `S_IFCHR` |
| file | `S_IFREG` | `S_IFREG` | `S_IFREG` | `S_IFREG` |
| `PIPE:` | `S_IFCHR` | `S_IFCHR` | `S_IFREG` | fails with `ENOSYS` |

None of them returns `S_IFIFO`, not even ixemul for its own `pipe()`, which
it reports as `S_IFCHR`. To tell a pipe from a console, use `isatty()`: it
is true only for consoles. newlib's `isatty()` is true for file descriptors
0, 1 and 2 whatever they are, and libnix's returns 2 instead of 1. With
`-mcrt=nix13`, `fstat()` reports files and directories as `S_IFLNK`, and
consoles as `S_IFDIR`.

### Sockets

The socket functions, and the name and address conversions, call
`bsdsocket.library`, which the TCP/IP stack provides: AmiNetXDuo, Roadshow,
AmiTCP or Miami. AmiNetXDuo's is a library on disk: opening it starts the
stack, with only the loopback interface until a network interface is added,
so it opens and converts addresses while the network is down. With the
other stacks, the library exists only while the stack runs.

| | libnix | newlib | ixemul | clib2 |
|---|---|---|---|---|
| link with | `-lsocket` | no sockets | nothing: `ixnet.library` | `-lnet` |
| sockets are file descriptors | yes | | yes | yes |
| `select()` | yes | | yes | yes |
| `poll()` | yes | | yes | no |
| `inet_aton()`, `inet_addr()` | yes | yes | yes | yes |
| `inet_pton()`, `inet_ntop()` | from the stack[^bsdv4] | no | yes | no |
| `getaddrinfo()`, `getnameinfo()` | from the stack[^bsdv4] | no | no[^ixgai] | no |

[^bsdv4]: calls of `bsdsocket.library` that AmiNetXDuo and Roadshow have, and AmiTCP 3 and Miami don't: with those stacks, `inet_pton()` and `inet_ntop()` fail with `ENOSYS`, and `getaddrinfo()` and `getnameinfo()` return `EAI_SYSTEM`.
[^ixgai]: `<netdb.h>` declares them, but ixemul's libraries don't have them.

libnix and clib2 open the library at startup. Without a stack, a libnix
program runs and its calls fail; a clib2 program doesn't start.

With sockets as file descriptors, `read()`, `write()` and `close()` work on
them. A program can also call `bsdsocket.library` directly, through
`<proto/bsdsocket.h>`, with any runtime, newlib included. Then a socket is
not a file descriptor: it is closed with
`CloseSocket()`, and read and written with `recv()` and `send()`. The
program opens the library itself, and gets `errno` through
`SocketBaseTags()`. Each task that opens it gets a base of its own: see
[Library bases that aren't global
variables](libraries.md#library-bases-that-arent-global-variables).

IPv6 goes through the same calls, with `AF_INET6`, and only AmiNetXDuo has
it. The network headers of libnix and newlib have AmiNetXDuo's definitions,
`<netinet6/in6.h>` included; those of ixemul and clib2 have no IPv6. No runtime
defines `in6addr_any` and `in6addr_loopback`: use `IN6ADDR_ANY_INIT` and
`IN6ADDR_LOOPBACK_INIT`.

### Threading

Threads are AmigaOS processes that share the program's console and current
directory, and need OS 2.0. `-pthread` adds the POSIX threads library. The
rest depends on the thread model the toolchain was built with (see
[Thread model](build.md#thread-model)):

| | `THREADS=no` | `THREADS=amigaos` (default) |
|---|---|---|
| C++'s `std::thread`, `std::mutex` | `<thread>` and `<mutex>` don't compile | need `-pthread` with newlib |
| `thread_local`, `_Thread_local` | one per program | one per thread |
| newlib's `malloc()` and stdio | not thread-safe | thread-safe with `-pthread` |
| newlib's `errno`, `strtok()` | one per program | one per thread with `-pthread` |

With `THREADS=amigaos`, a newlib program starts threads only when it is
built and linked with `-pthread` (or `-lpthread`), which brings the C
library's locks: without it, starting a thread fails with `ENOSYS`, and
`std::thread` throws a `std::system_error`. In a newlib program without
`-pthread`, a lock is an empty call. libnix's stdio isn't thread-safe with
either model.
[examples/cxx_thread](../examples/cxx_thread/) and
[examples/pthreads](../examples/pthreads/) say hello from four threads.

Two rules that AmigaOS can't enforce:
- **Every thread ends before `main()` returns.** Join it or let it finish:
  the program's code is unloaded when it exits, and a thread still running
  then crashes.
- **Thread-local variables need `std::thread` or `pthread_create()`.** With
  `THREADS=amigaos`, both give a thread its own `thread_local` and
  `_Thread_local` variables, and free them, running their destructors, when
  it ends. A task started with a plain
  `CreateNewProc()` must not use them: it may access the variables of
  another thread.

## Runtime details

### libnix

**Standards:** C99, including all of the C99 math functions.

`long double` is 12 bytes with a 64-bit mantissa, but the `long double` math
functions and `strtold()` compute in `double` precision. There is no wide
character I/O, and `mbstowcs()` doesn't decode UTF-8. A program starts in the
"C" locale, whose `<ctype.h>` classes are ASCII only: `setlocale(LC_ALL, "")`
opens the user's `locale.library` locale. `-pthread` links a POSIX threads
library.

Its libraries are built for size (`-Os`), with two exceptions built for
speed (`-O2`):

- the string and memory functions (`mem*()`, `str*()`, `bcopy()` and
  `bzero()`), which sit in their callers' inner loops;
- the FPU libm, used with `-m68881`, as Amigas with an FPU usually have more
  memory too. That includes the `printf()` and `scanf()` libm provides:
  `printf()` with `-lm` is about 7 KB larger with `-m68881`.

**C++ support:** C++ works, with exceptions and the standard library.

**OS support:** Kickstart 2.0 and later, or 1.3 with `-mcrt=nix13`.

**Known bugs:** [the open libnix issues](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues?q=is%3Aissue%20is%3Aopen%20label%3Alibnix).

**Runtime settings:** a program changes these by defining the variable:

| variable | default | effect |
|---|---|---|
| `unsigned long __stack` | none | the minimum stack size: a larger stack is allocated at startup if the program gets less. It takes effect only if the program also references `__stkinit()`: see [stack.md](stack.md#a-minimum-in-the-program) |
| `const char *__stdiowin` | `"CON://///AUTO/CLOSE/WAIT"` | the console window for a program started from Workbench; none with `-mcrt=nix13` |
| `unsigned *__BUFSIZE` | 8192 | the buffer size of the files the program opens |

### newlib

**Standards:** newlib 4.6, with most of C99. The math functions are in
`libm.a`: link with `-lm`. The `long double` math functions compute in full
80-bit precision, but `printf()` and `scanf()` convert `long double` through
`double`, so `%Lf` prints and reads only 17 significant digits.

`environ` starts with the local variables of the shell.

The system clock runs on local time, the time zone of the default locale:
`time()` and file dates are UTC, and `localtime()` gives the clock's time
back. The offset comes from `locale.library` when it is in memory at
startup, as it is once IPrefs has run; without it, the clock is taken as
UTC. A `TZ` the program sets with `setenv()`, in POSIX form such as
`CET-1CEST,M3.5.0,M10.5.0/3`, changes what `localtime()` makes of it,
daylight saving time included.

newlib is built without multibyte support: `setlocale()` accepts only "C",
and a byte is a character, as in the ISO 8859-1 text of AmigaOS.

**C++ support:** C++ works, with exceptions and the standard library.

**OS support:** Kickstart 2.0 and later. `uname()` needs `workbench.library`.

**Known bugs:** [the open newlib issues](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues?q=is%3Aissue%20is%3Aopen%20label%3Anewlib).

**Runtime settings:** a program changes these by defining the variable:

| variable | default | effect |
|---|---|---|
| `const char *__stdiowin` | `"CON://///AUTO/CLOSE/WAIT"` | the console window for a program started from Workbench |

newlib has no setting for the stack size: use a
[stack cookie](stack.md#a-stack-cookie-for-any-runtime).

### ixemul

**Standards:** much of a 4.4BSD Unix system, emulated by `ixemul.library`:
files and directories, `termios`, users and groups, System V IPC, and sockets
through `ixnet.library` and the TCP/IP stack. Unix paths work: `/` lists the
volumes, and `/Work/x` is `Work:x`.

The math functions are those of C89. With `-m68881`,
`<math.h>` defines some C99 math functions as inline functions, such as
`round()`, `trunc()`, `log2()` and `hypot()`. There are no `long double`
variants and no C11 or C23 math functions. Also missing:
`strtof()`, `getline()`, `strtok_r()`, `getaddrinfo()` and
most wide-character functions; `mbstowcs()`, `mbtowc()` and `wcstombs()`
exist. `printf()` doesn't support `%a`; `%Lf` works but converts through
`double`.

**C++ support:** C++ works with `-fno-exceptions`; global constructors
and headers such as `<vector>` work. Exceptions don't link, and `<cstdio>`,
`<string>` and `<iostream>` don't compile. For `<cstdio>`, libstdc++ reaches
newlib's headers through `#include_next`, and ixemul has no `vfscanf()`
declaration ([#428](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues/428)).

**OS support:** Kickstart 2.04 and later.

**Requirements:** programs need `ixemul.library` 80 or later at run time.
`ixemul.library` comes in builds for each CPU, with and without FPU: code
compiled with `-m68881` needs one of the FPU builds, because it expects
floating point results in an FPU register. The toolchain installs the builds for
the 68000 and for the 68020 with FPU in `m68k-amigaos/ixemul/Sys/libs`;
`make ixemul-full` adds those for the other CPUs, and utilities such as
`ixprefs` and `ixstack`.

**Known bugs:** [the open ixemul issues](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues?q=is%3Aissue%20is%3Aopen%20label%3Aixemul).

**Runtime settings:** a program changes these by defining the variable:

| variable | default | effect |
|---|---|---|
| `unsigned long __stack` | 16384 | the minimum stack size: a larger stack is allocated at startup if the program gets less; `ixstack` changes it in an executable |
| `int ix_expand_cmd_line` | 1 | 0 turns off the expansion of wildcards in the arguments |
| `char *ix_default_wb_window` | none | the console window for a program started from Workbench |

The `ixprefs` program sets the options of `ixemul.library` itself, such as
the translation of `/`, in `ENV:ixemul.prefs`. The environment variables
`USER`, `HOME`, `UID`, `GID` and `TZ` stand in for the user database and
the timezone.

### clib2

**Standards:** C99, with all of the math functions and full 80-bit
`long double` precision. The math functions are in `libm.a`: link with `-lm`,
without which `printf()` and `scanf()` don't support floating point either.

`-lunix` adds Unix path semantics, wildcard expansion of the arguments and
`termios`. `-lnet` adds sockets through `bsdsocket.library`.

`setlocale()` opens `locale.library` locales. A byte is a character, as in
ISO 8859-1, unless the locale name given to `setlocale()` for `LC_CTYPE`
contains `UTF-8`: then the multibyte and wide character functions use UTF-8.

**C++ support:** C++ works, with exceptions and the standard library,
but `std::random_device` doesn't link
([#506](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues/506)).

**OS support:** Kickstart 2.04 and later.

**Known bugs:** [the open clib2 issues](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues?q=is%3Aissue%20is%3Aopen%20label%3Aclib2).

**Runtime settings:** a program changes these by defining the variable:

| variable | default | effect |
|---|---|---|
| `unsigned int __stack_size` | 0 | the minimum stack size: a larger stack is allocated at startup if the program gets less |
| `int __priority` | 256: unchanged | the task priority, -128 to 127 |
| `BOOL __detach` | `FALSE` | run in the background, detached from the shell |
| `char *__process_name` | none | the name of the detached process |
| `int __minimum_os_lib_version` | 0: 37 | the minimum version of `dos.library` and `utility.library`, if higher than 37 |
| `char *__minimum_os_lib_error` | none | the message shown if they're older |
| `char *__stdio_window_specification` | none | the console window for a program started from Workbench |
| `BOOL __unix_path_semantics` | `TRUE` | Unix paths with `-lunix` |
| `BOOL __expand_wildcard_args` | `TRUE` | expand wildcards in the arguments |
| `BOOL __check_abort_enabled` | `TRUE` | stop the program on Ctrl-C |
| `BOOL __open_locale` | `TRUE` | open the default locale at startup |
| `BOOL __disable_dos_requesters` | `FALSE` | turn off the "please insert volume" requesters |
