Part of the [Amiga GCC User's Manual](manual.md).

# Debugging

The cross-toolchain version of `m68k-amigaos-gdb` can debug an Amiga program
running under [volamos](https://github.com/sidick/volamos) or on an Amiga,
under [bgdbserver](https://github.com/AmigaPorts/bgdbserver). Both are gdb
servers: they run the program and stop it where gdb asks, and gdb reads the
symbols and source lines from the executable on the host.

The gdb examples use [lawbreaker.c](../examples/debugging/lawbreaker.c), a program
that writes to address 0, the bug Enforcer and MuForce were written to catch.
AmigaOS has no memory protection, so the write succeeds and the program keeps
running:

```c
// Writes to address 0, which no program may do: on an Amiga the write
// quietly succeeds, and Enforcer and MuForce exist to catch it.

#include <stdio.h>

int main(void)
{
    printf("Breaking the law...\n");

    *(volatile unsigned long *)0 = 0xABADC0DE;

    printf("...and getting away with it\n");
    return 0;
}
```

## Building for gdb

```shell
m68k-amigaos-gcc -mcrt=nix20 -g -Og -o lawbreaker lawbreaker.c
```

| option | |
|---|---|
| `-g` | writes the DWARF debugging information into a debug hunk, which AmigaOS does not load |
| `-Og` | optimizes without losing the variables and lines gdb shows |

At `-O2`, gcc knows that a write through a null pointer is undefined, and
replaces it with a `trap #7`: the program stops there with an exception, even
without an MMU.

## In volamos

[volamos](https://github.com/sidick/volamos) runs the program on the host and
checks its memory accesses. `--sanitize-lowmem` reports the accesses to
addresses 0 to `$1FF`, where a NULL pointer plus a small offset lands;
`--sanitize` alone checks the heap and the stack, not low memory.

```console
$ volamos --sanitize-lowmem lawbreaker
Breaking the law...
...and getting away with it
sanitizer: 1 site(s), 1 violation(s):
  invalid 4-byte write at 0x00000000 (NULL pointer or small offset from one) from PC 0x00003b16 (at _main+0xa)
```

volamos prints the report when the program ends, after its output, and exits
with 99. The report names the instruction with its address and its function
and offset. To stop the program at that instruction, run it again with
`--gdbserver`. volamos loads the program and waits for gdb before its first
instruction:

```console
$ volamos --sanitize-lowmem --gdbserver 2345 lawbreaker
volamos: gdbserver: waiting for gdb on 127.0.0.1:2345
```

In another terminal, give gdb the same file, connect, and stop at the
instruction the report names:

```console
$ m68k-amigaos-gdb lawbreaker
(gdb) target remote :2345
0x00003a04 in start ()
(gdb) break *(main+0xa)
Breakpoint 1 at 0x3b16: file lawbreaker.c, line 10.
(gdb) continue
Breakpoint 1, main () at lawbreaker.c:10
10	    *(volatile unsigned long *)0 = 0xABADC0DE;
(gdb) x/i $pc
=> 0x3b16 <main+10>:	movel #-1414676258,0x0
```

The program's output appears in volamos's terminal. Breakpoints by function,
by line and by address, stepping, `backtrace`, `print` and `x` work as on any
gdb server. volamos does not write breakpoints into the program, so they also
work in code that runs under `Forbid()` and in libraries loaded from disk;
`monitor segments` lists where those were loaded. volamos's
[`--gdbserver` reference](https://github.com/sidick/volamos/blob/main/userdocs/CLI-Reference.md#-gdbserver-addrport)
has the rest.

One low-memory access is not reported: a longword read of address 4. Every
program reads `AbsExecBase` from there, so a longword at offset 4 read through
a NULL pointer returns `AbsExecBase`, with no report. MuForce allows that read
too.

## On an Amiga

[bgdbserver](https://github.com/AmigaPorts/bgdbserver) runs the program on the
Amiga and serves gdb over TCP/IP, so the Amiga needs a TCP/IP stack. Build it
with the toolchain:

```shell
git clone https://github.com/AmigaPorts/bgdbserver
m68k-amigaos-gcc -Os -fomit-frame-pointer -mcrt=nix20 bgdbserver/src/*.c -o bgdbserver -s
```

Copy `bgdbserver` and the program to the Amiga, and start the program under
it. It listens on port 2345, or on the port given as its first argument, as
in `bgdbserver :3456 lawbreaker`:

```console
1.Work:> bgdbserver lawbreaker
```

Then connect gdb on the host to the Amiga's host name or address. Under an
emulator whose `bsdsocket.library` uses the host's network, such as
Amiberry's or WinUAE's, the Amiga's sockets are the host's: connect to
`localhost:2345`.

To stop at the bad write, MuForce must run with `FATALHITS`. It reports the
hit and then hands the exception to the program, where bgdbserver catches it.
Without `FATALHITS`, MuForce only reports the hit, and the program keeps
running.

```console
$ m68k-amigaos-gdb lawbreaker
(gdb) target remote amiga:2345
(gdb) continue
Program received signal SIGTRAP, Trace/breakpoint trap.
main () at lawbreaker.c:12
12	    printf("...and getting away with it\n");
```

bgdbserver reports every stop as `SIGTRAP`. A 68040 reports a write's fault
after the instruction has completed, so gdb shows the next line, and
`x/2i $pc-8` shows the write before it. A bad read stops at the instruction
itself. End the session with `kill`.

## Reading a hit report

Without a debugger, MuForce with SegTracker names the hunk and the offset of
the instruction. In the first code hunk, the offset is the address gdb uses
for that code, and gdb finds its line without a running program:

```console
$ m68k-amigaos-gdb -batch -ex 'info line *0x112' lawbreaker
Line 10 of "lawbreaker.c" starts at address 0x112 <main+10> and ends at 0x11a <main+18>.
```

For an offset in a later hunk, add the address of its section, which
`m68k-amigaos-objdump -h` lists.

## Logging to the serial port

`kprintf()` writes a message to the Amiga's serial port through exec. It needs
no console, no file and no C runtime, and it doesn't wait for any task, so it
also works where `printf()` doesn't: under `Forbid()` and `Disable()`, in
interrupt servers, and in the init code of libraries and devices.

[logging.c](../examples/debugging/logging.c) wraps it in a `LOG()` macro that
adds the function and the line, and generates no code unless the program is
built with `-DDEBUG`:

```c
LOG("%08lx %s %ld.%ld", library, node->ln_Name,
    (LONG)library->lib_Version, (LONG)library->lib_Revision);
```

`kprintf()` is declared in `<clib/debug_protos.h>`, and is in `libdebug`, which
works with every C runtime:

```shell
m68k-amigaos-gcc -mcrt=nix20 -g -Og -DDEBUG -o logging logging.c -ldebug
```

volamos writes the serial output to stderr:

```console
$ volamos logging >/dev/null
main:48: started
count_libraries:37: 00000C00 dos.library 40.10
count_libraries:37: 00001300 exec.library 40.10
count_libraries:37: 00000E60 utility.library 40.10
main:50: done
```

On an Amiga, there are two ways to read it:

- On another computer, with a null modem cable and a terminal program set to
  9600 baud, 8 data bits, no parity and 1 stop bit. An emulator can connect
  the serial port to the host instead, such as to a TCP port with
  `serial_port=TCP://127.0.0.1:1234` in an Amiberry configuration.
- On the Amiga itself, with [Sashimi](https://aminet.net/package/dev/debug/Sashimi),
  which redirects the output to the shell it runs in. The messages just before
  a crash can get lost, as Sashimi doesn't get to show them.

The format string is `RawDoFmt()`'s, not `printf()`'s, and gcc doesn't check it:

| to print | use |
|---|---|
| `int`, `long`, `LONG` | `%ld`, as `%d` takes a 16-bit `WORD` |
| a pointer | `%08lx`: there is no `%p` |
| a string | `%s` |
| a character | `%lc` |
| `float`, `double` | not supported |

At 9600 baud, a character takes about a millisecond, and `kprintf()` waits until
all of them are sent. Messages from code that runs often slow down the program,
and can hide a timing bug.
