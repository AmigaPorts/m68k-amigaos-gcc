# Debugging a write to address 0

A program that writes to address 0, the bug Enforcer and MuForce exist
for, and the gdb session that finds it, as
[Debugging](../../doc/debugging.md) in the User's Manual explains.

| file | |
|---|---|
| `lawbreaker.c` | the program |
| `Makefile` | builds it with `-g`, and runs the checks |
| `gdb-check.sh` | runs it under `volamos --gdbserver` and drives `m68k-amigaos-gdb` |

```shell
make CC=/path/to/m68k-amigaos-gcc
make check VOLAMOS=/path/to/volamos GDB=/path/to/m68k-amigaos-gdb
```

`make check` runs `lawbreaker` under `volamos --sanitize-lowmem`, which
reports the write. Then it runs it again under `--gdbserver`, and gdb stops
it where the report says, on the line of the write.
