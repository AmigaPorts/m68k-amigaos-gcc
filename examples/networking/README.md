# A TCP echo server and client

`echoserver` sends back whatever its clients send, to any number of them at
once, until Ctrl-C. `echoclient` sends it a line and prints what comes back.
Both call bsdsocket.library directly, the API of every Amiga TCP/IP stack, so
they build with libnix, newlib and clib2 without a socket library, and run
with AmiTCP, Miami, Roadshow or AmiNetXDuo. [Sockets](../../doc/runtimes.md#sockets)
in the User's Manual compares this with each C runtime's own sockets.

| file | |
|---|---|
| `echoserver.c` | the server: one task serves every client with `WaitSelect()`, which also wakes on Ctrl-C |
| `echoclient.c` | the client |
| `Makefile` | builds both with each C runtime, and runs them under volamos |
| `check.sh` | each server with a client of each runtime, on the host's loopback |

```shell
make CC=/path/to/m68k-amigaos-gcc
make check VOLAMOS=/path/to/volamos
```

Both take the AmigaDOS template `HOST/A,PORT/A/N`: the server listens on
that address and port, and port 0 picks a free one, which it prints. On an
Amiga with a TCP/IP stack running:

```
1> run echoserver-nix20 0.0.0.0 2000
listening on 0.0.0.0 port 2000
1> echoclient-nix20 localhost 2000
Hello from echoclient!
```

`make check` runs them under volamos with `--net=loopback`, which gives the
programs a bsdsocket.library on the host's loopback interface only.
