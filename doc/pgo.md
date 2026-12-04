Part of the [Amiga GCC User's Manual](manual.md).

# Faster programs with a profile

With profile-guided optimization (PGO), gcc compiles a program twice. The
first build counts how often each branch is taken and each function is
called, and writes the counts to a `.gcda` file for each object when it
exits. The second build reads them. It lays out the common path of each
branch as straight-line code, inlines the calls that are made often, and
optimizes for size the code that never ran.

It works best on programs with a few hot loops and many branches, such as
games, codecs, compressors and parsers. Programs that are already
straight-line code gain little.

## The three steps

1. Build with `-fprofile-generate`, both when compiling and when linking:

   ```shell
   m68k-amigaos-gcc -O2 -m68020-60 -m68881 -fprofile-generate=PROGDIR:prof \
     -fprofile-prefix-path=$PWD -c foo.c
   m68k-amigaos-gcc -O2 -m68020-60 -m68881 -fprofile-generate -o prog foo.o bar.o
   ```

2. Run the program on a workload like the real one. At its exit it writes
   one `.gcda` file for each object into `PROGDIR:prof`, and makes the
   directory if it is not there.

3. Copy the `.gcda` files back into one directory on the build host, and
   build again with the same options and `-fprofile-use`:

   ```shell
   m68k-amigaos-gcc -O2 -m68020-60 -m68881 -fprofile-use=prof \
     -fprofile-prefix-path=$PWD -c foo.c
   m68k-amigaos-gcc -O2 -m68020-60 -m68881 -o prog foo.o bar.o
   ```

   A source file that changed since the profile run gets a
   `coverage mismatch` error; `-Wno-error=coverage-mismatch` builds it
   without its profile instead.

Use the same object names in both builds: the name of each `.gcda` file is
the object's path, with every `/` replaced by `#`, below the directory that
`-fprofile-prefix-path` names.

## Where the data files go

| how | the data file of `/home/me/src/foo.o` |
|---|---|
| `-fprofile-generate=PROGDIR:prof -fprofile-prefix-path=/home/me` | `PROGDIR:prof/src#foo.gcda` |
| `-fprofile-generate=RAM:` without `-fprofile-prefix-path` | `RAM:#home#me#src#foo.gcda` |
| `-fprofile-generate`, no directory | `home/me/src/foo.gcda` below the program's current directory |
| `-fprofile-generate=RAM:prof/` | `RAM:prof/#home#me#src#foo.gcda` |
| `GCOV_PREFIX=RAM:prof`, `GCOV_PREFIX_STRIP=2` | `RAM:prof/src/foo.gcda` |

These need a toolchain with AmigaPorts/gcc#263. Before it, a directory that
ends in `:` or `/` got a `/` after it, which on AmigaOS names its parent;
the directory had to exist; and without a directory the data file was
skipped. Without `GCOV_PREFIX`, the build host's path is kept as a hierarchy
below the current directory, so that two objects with the same name in
different directories stay apart; its `.` and `..` are resolved.

- The names can be long. FFS without long file name support keeps the first
  30 characters, and names that differ only after them overwrite each
  other. Keep `-fprofile-prefix-path` close to the objects, or write to
  `RAM:`, which keeps long names.
- With libnix, the program sees `GCOV_PREFIX` and `GCOV_PREFIX_STRIP` only
  as local shell variables, set with `Set`, not with `SetEnv`.
- The files are written by `exit()`. A program that ends another way, such
  as through `_exit()` or its own exit code, must call `__gcov_dump()`
  first:

  ```c
  extern void __gcov_dump(void);
  ```

## Taking the profile in an emulator

The counts depend on the code and its input, not on the CPU that ran it.
The instrumented program can run under
[volamos](https://github.com/sidick/volamos) on the build host, with a
host directory as the volume the data files go to:

```shell
volamos --cpu 68060 --fpu -V RAM:$PWD/ram prog <arguments>
```

Its data files are then in `ram/prof`.

The training run should do a fixed amount of work, such as a timedemo, a
set of files to compress, or a fixed number of loops. Work that is measured
in time gives each machine different counts. Benchwork, for example, loops
each test until a second has passed, so it runs more loops of a test on
the machine that is faster at it:

| Benchwork profile run | counters that match between volamos and an A3000 |
|---|---|
| `MINTIME 1000`, each test for a second | 9354 of 11189 |
| `MINTIME 0`, each test once | 11316 of 11347; the other 31 count Benchwork's own wait for the clock |

Builds from the two time-based profiles differed in 43 of 60 objects. On
each machine, the build from the machine's own time-based profile was the
slower one (the geometric mean of the 25 tests):

| machine | profile from volamos | profile from the machine itself |
|---|---|---|
| A3000 | 445.9 ms | 451.8 ms |
| A1200, Emu68 | 13.14 ms | 13.79 ms |

## Results

Unreal (arczi84/UE1-68k) built with 16.2-rc26, `-O3 -m68060 -mhard-float`,
2000 timedemo frames on an A1200 with a PiStorm32-lite and Emu68
1.1.0-beta.2, with the profile from the same timedemo on the A1200:

| build | time |
|---|---|
| `-O3` | 43.41 s (46.1 fps) |
| `-O3 -fprofile-use` | 39.75 s (50.3 fps) |

[Benchwork](https://github.com/codewiz/benchwork) 013b74e, `-O2
-fomit-frame-pointer -m68881` with `-m68040` or `-m68060`, the geometric
mean of its 25 tests. gcc 16 is amiga16.2 7f42205c7 with AmigaPorts/gcc#263,
and its profile comes from one `MINTIME 1000` run under volamos 0.24.0:

| machine | gcc 6.5 | gcc 16 | gcc 16 with `-fprofile-use` |
|---|---|---|---|
| A1200, 68040 code, Emu68 1.1.0-beta.2 with exit chaining (michalsc/Emu68#360) | 15.45 ms | 14.60 ms | 13.14 ms |
| A3000, 68060 code, 68060 at 50 MHz | 541.7 ms | 462.7 ms | 445.9 ms |

The biggest gains are in `scene-2d`, 11.13 to 6.36 ms on the A1200 and
880.7 to 593.1 ms on the A3000, and in `lha-pack` and `nfs3-clip`. The
memory copies get slower on the A3000: `memcpy-small` 1401.6 to 1537.4 ms.

## gcov

The same data files give line and branch counts with `m68k-amigaos-gcov`:
build with `--coverage`, run the program, copy its `.gcda` files next to the
`.gcno` files the compiler wrote, and run `m68k-amigaos-gcov foo.c`.
`-fcondition-coverage` and `-fpath-coverage` work the same way.
