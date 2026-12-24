# Debugging

The programs that [Debugging](../../doc/debugging.md) in the User's Manual
uses:

- `lawbreaker` writes to address 0, the bug Enforcer and MuForce exist for,
  and a gdb session finds it.
- `logging` logs debug messages to the serial port with `kprintf()`.

| file | |
|---|---|
| `lawbreaker.c`, `logging.c` | the programs |
| `Makefile` | builds them with `-g`, and runs the checks |
| `gdb-check.sh` | runs `lawbreaker` under `volamos --gdbserver` and drives `m68k-amigaos-gdb` |

```shell
make CC=/path/to/m68k-amigaos-gcc
make check VOLAMOS=/path/to/volamos GDB=/path/to/m68k-amigaos-gdb
```

`make check` runs `lawbreaker` under `volamos --sanitize-lowmem`, which
reports the write. Then it runs it again under `--gdbserver`, and gdb stops
it where the report says, on the line of the write. Last, it runs `logging`,
and looks for its messages in the serial output, which volamos writes to
stderr.
