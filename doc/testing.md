Part of the [Amiga GCC Development Manual](devel.md).

# Testing

The testsuites are ordinary make targets. They run the compiled tests under
[volamos](https://github.com/sidick/volamos), which emulates the AmigaOS
APIs, so no Amiga is needed. CI runs the same targets (see [ci.md](ci.md)),
so a failure in CI can be reproduced with the same command here.

## Setup

Install dejagnu and shellcheck:

- Debian and Ubuntu: `sudo apt install dejagnu shellcheck`
- Fedora: `sudo dnf install dejagnu ShellCheck`
- macOS: `brew install dejagnu shellcheck`

volamos itself needs nothing: `make all` installs its release binary in
`$PREFIX/bin`, and a target that needs it does so first (`make volamos` does
just that).

## Running

```shell
make -j$(nproc) check                                  # the usual set, see below
make -j$(nproc) check-gcc-c board=volamos/-mcrt=newlib # one testsuite on one board
make -j$(nproc) check-gcc-c++                          # the g++ testsuite (slow)
```

In a fresh tree a check target first builds what it tests (`min`, or just
`binutils` or `gcc`). In an existing tree it tests the build as it is, even
an old one: rebuild with `make min` (or `make all`) first after changing
sources.

`make check` runs the pre-release tests, in less than 20 minutes on a fast
laptop, with the gcc testsuites on the boards marked in [Tested
configurations](#tested-configurations), and `check-libc-test` on clib2 at
`-O2`: both groups, and the math one with `-m68020-60 -m68881` too.
`make check-fast check-gcc-fast` runs the quick tests, in less than 5
minutes; CI runs them on every build.

`make check` runs `check-fast` and two groups, each of which can also run
alone. With `make -j`, the three run side by side:

| group | runs |
|---|---|
| `check-libc` | `check-newlib`, `check-libnix` and `check-libc-test` |
| `check-gcc` | `check-gcc-fast` (`check-gcc-amigaos` and `check-gcc-m68k`), `check-gcc-c` on four boards and `check-gcc-c++` |

| target | `check` | `check-fast` or `check-gcc-fast` | what |
|---|---|---|---|
| `check-gcc-amigaos` | yes | yes | gcc's AmigaOS target tests (`amigaos.exp`) |
| `check-gcc-m68k` | yes | yes | gcc's tests for any m68k target (`m68k.exp`) |
| `check-gcc-c` | yes | | gcc's `execute.exp` under the simulator |
| `check-gcc-c++` | yes | | the whole g++ testsuite (slow) |
| `check-gcc-rust` | | | the gccrs testsuite, for a toolchain built with `ADDLANG=rust`. It only reports, as its standing failures are test bugs on this target |
| `check-libstdc++` | | | libstdc++'s testsuite (slow). It has known failures ([#495](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues/495)) |
| `check-newlib` | yes | | newlib's own testsuite, on both newlib boards |
| `check-libc-test` | yes | | musl's testsuite, [libc-test](https://wiki.musl-libc.org/libc-test.html), see below. It has known failures ([#239](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues/239)) |
| `check-libnix` | yes | | libnix's target tests |
| `check-libpthread` | yes | yes | builds libpthread's test programs, runs its link checks, and runs under volamos the programs that pass there |
| `check-examples` | yes | yes | `make check` in each of the [examples](../examples/), under volamos; `make -j` runs them in parallel. The C++ threads example needs `THREADS=amigaos` |
| `check-binutils` | yes | yes | the gas and ld tests for the Amiga hunk format |
| `check-sfdc` | yes | yes | sfdc's tests, and what it writes for a link library compiled with the cross compiler |
| `check-multilib` | yes | yes | the multilib list against the driver's |
| `check-shell` | yes | yes | shellcheck on the shell scripts of `scripts/` and `.github/scripts/` |
| `check-python` | | | [ruff](https://docs.astral.sh/ruff/) on the Python scripts of `scripts/` and `.github/scripts/`; it needs ruff installed |

Each gcc testsuite run works in a directory of its own,
`build-*/gcc/gcc/testsuite.<name>`, so `make -j` runs them side by side;
the `.sum` and `.log` files are then copied to `testsuite/gcc/` and
`testsuite/g++/`. The same target on the same board, started twice on one
build tree, shares that directory, and the two runs spoil each other.

The tests run under the volamos in `$PREFIX/bin`, which a check installs if
it is missing. `SIM=` runs every check under another one, such as a local
build:

```shell
make check SIM=~/src/volamos/target/release/volamos
```

## Boards

A board is a `baseboards/*.exp` file: the compiler flags the tests are built
with and the simulator that runs them. `board=` picks one for `check-gcc-amigaos`,
`check-gcc-m68k`, `check-gcc-c`, `check-gcc-c++` and `check-libstdc++`, and
defaults to `volamos`, which runs the tests on a 68000 under volamos with 11 MB
of RAM. `check-libstdc++` defaults to `volamos/-mcrt=newlib/-m68020-60/-m68881`
instead: its thread tests need more memory than a 68000 addresses, and on a
68020 or later the board has 32 MB.

Options after `volamos` and a slash are added to every compile and link, so
any combination of runtime, CPU, FPU and code model works without a board
file of its own:

```shell
make check-gcc-c board=volamos/-mcrt=clib2
make check-gcc-c board=volamos/-mcrt=newlib/-m68020-60/-m68881/-fbaserel32
```

volamos follows them: it emulates the CPU that `-m680x0` or `-mcpu=680x0`
names, the 68020 for `-m68020-60`, adds the FPU for `-m68881`, and loads
ixemul.library for `-mcrt=ixemul`. Test the 68020 and later with
`-m68020-60`, which the libraries are built with and which we recommend for
programs, rather than `-m68020` alone.

**Always give the runtime with `-mcrt=`.** Without one, the board uses
`-mcrt=nix20` today, but that default may change.

## libc-test

[libc-test](https://wiki.musl-libc.org/libc-test.html) is musl's testsuite:
plain C tests of the C library against the standards, which build for
m68k-amigaos and run under volamos. It's built from
[AmigaPorts/libc-test](https://github.com/AmigaPorts/libc-test), whose
`amiga` branch adds the fixes not yet merged upstream. `check-libc-test`
runs them on one C runtime, chosen with these variables:

- `libc-test-group` picks the groups, both by default:
  - `math` runs all of libc-test's `src/math`;
  - `functional` runs the part of its `src/functional` that needs no POSIX
    process or resource calls: the printf, scanf, `strto*`, `fnmatch`,
    `qsort` and string tests.
- `libc-test-crt=nix20`, the default, `newlib` or `clib2` picks the C runtime.
- `libc-test-cflags=` adds compiler flags, such as `-m68020-60 -m68881`;
  volamos then emulates that CPU and FPU.
- `libc-test-timeout=120` is the seconds a test may run before it is killed
  and counted as failed; the summary names the tests that timed out.

```shell
make check-libc-test libc-test-group=functional libc-test-crt=newlib libc-test-cflags="-m68020-60 -m68881"
```

The failures it finds are tracked in
[#239](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues/239). Those we
don't plan to fix are listed in `scripts/libc-test`: the summary shows them
as XFAIL, and the run still passes.

## Tested configurations

The board combinations worth running, and their latest results:

| board | `check-gcc-c` | `check-gcc-c++` | `check`[^check] |
|---|---|---|---|
| `volamos/-mcrt=nix20` | ✅ | ✅ | yes |
| `volamos/-mcrt=nix20/-m68020-60` | ✅ | ✅ | |
| `volamos/-mcrt=nix20/-m68020-60/-m68881` | ✅ | [❌ 2](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues/254) | |
| `volamos/-mcrt=nix20/-m68020-60/-m68881/-fbaserel32` | ✅ | [❌ 198](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues/385) | yes |
| `volamos/-mcrt=newlib` | ✅ | ✅ | |
| `volamos/-mcrt=newlib/-m68060` | ✅ | ✅ | yes |
| `volamos/-mcrt=newlib/-m68020-60/-m68881` | ✅ | [❌ 2](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues/254) | |
| `volamos/-mcrt=newlib/-m68020-60/-m68881/-fbaserel32` | ✅ | [❌ 198](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues/385) | |
| `volamos/-mcrt=ixemul` | ✅ | [❌ 7235](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues/234) | |
| `volamos/-mcrt=ixemul/-m68020-60` | ✅ | ? | |
| `volamos/-mcrt=ixemul/-m68020-60/-m68881` | ✅ | ? | yes |
| `volamos/-mcrt=ixemul/-m68020-60/-m68881/-fbaserel32` | ? | ? | |
| `volamos/-mcrt=clib2` | ✅ | [❌ 31](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues/470) | |
| `volamos/-mcrt=clib2/-m68020-60/-m68881` | ✅ | [❌ 31](https://github.com/AmigaPorts/m68k-amigaos-gcc/issues/470) | |

[^check]: `make check` runs `check-gcc-c` on these, and gates releases.

## Results

Each target prints a summary, saves it as `<target>.summary.txt` in the
top directory, and ends with a `results:` line naming its result files. A
`.log` has each test's command line and output: search it for the test's
name to see why it failed.

## Running a few tests

To rerun some tests, call the check target of gcc's own build tree with a
filter, as `check-gcc-amigaos` and `check-gcc-c` do. Outside the top
Makefile it needs the boards (`DEJAGNU`) and the installed tools on the
`PATH`. Run `make check-gcc-c` once first: it links the installed libnix into the gcc build tree, where
the tests look for it.

```shell
export DEJAGNU=$PWD/dejagnu-site.exp PATH=$(cat build-*/.prefix)/bin:$PATH
make -C build-*/gcc check-gcc-c \
  RUNTESTFLAGS="--target_board=volamos execute.exp=pr58831*.c"
make -C build-*/gcc check-gcc-c \
  RUNTESTFLAGS="--target_board=volamos/-mcrt=nix20/-m68020-60/-m68881 gcc.target/m68k/amigaos/amigaos.exp=regparm*.c"
```

They write `gcc.sum` and `gcc.log` in `build-*/gcc/gcc/testsuite/gcc/`.

The volamos board, `check-libnix` and `check-libc-test` run every program
with two volamos options:

- `--sanitize`, the memory sanitizer: a bad access fails the run.
  On the board, `SANITIZE=0` in `RUNTESTFLAGS` turns it off. `check-gcc-c++`
  always does, because its `-fstrub` tests read the scrubbed stack below the
  stack pointer on purpose.
- `--dirty-heap`: memory allocated without `MEMF_CLEAR` is filled with `0xA5`
  rather than zeros, as on real hardware, where it holds whatever was there.

## Random programs

`scripts/fuzz-gcc` looks for wrong code that no testsuite covers. It writes
random C programs, and compares what they print with a build by the host's gcc:

```shell
scripts/fuzz-gcc $PREFIX --kind int64 --count 1000
scripts/fuzz-gcc $PREFIX --kind loops --seed 5000 --baseline ~/m68k-amigaos-gcc-16.2-rc29
```

| `--kind` | programs |
|---|---|
| `calls` | functions that call each other with all kinds of arguments, with conditions and loops |
| `loops` | small loops that move pointers, with conditional accesses to a structure |
| `int64` | 64-bit arithmetic, comparisons and indexed memory |

Each program is built with five random sets of options (`--configs`): a CPU, an
`-O` level, and often `-fbaserel`, `-flto`, `-mregparm` or options that turn a
pass off. The seed decides everything, so a failure can be repeated with
`--seed N --count 1`. Use seeds that nobody has tried before to find something
new.

For each failure the script prints the two commands that repeat it, and keeps
the program in `build-fuzz` (`--work`). With `--baseline`, it says whether another
toolchain fails too. The programs are valid C: a program that the host's
address and undefined behavior sanitizers reject is skipped.

A new optimization needs programs that trigger it. Compare the assembly with
and without its option for a few seeds, and extend the script if there is no
difference.

The script needs the host's gcc with libasan and libubsan. It is not part of
`make check`.

## vamos

The `vamos` board runs the tests under
[vamos](https://github.com/AmigaPorts/amitools) instead of volamos, always as
a 68020, and takes the same options after a slash: `board=vamos/-mcrt=newlib`.
CI doesn't run it. Install amitools in a venv, to keep it out of the system
Python:

```shell
python3 -m venv .venv
.venv/bin/pip install "amitools[vamos] @ git+https://github.com/AmigaPorts/amitools.git"
source .venv/bin/activate
make -j$(nproc) check-gcc-c board=vamos
```
