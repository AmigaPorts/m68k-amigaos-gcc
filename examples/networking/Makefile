CC = m68k-amigaos-gcc
VOLAMOS = volamos
CFLAGS = -Os -Wall -Wextra
RUNTIMES = nix20 newlib clib2
PROGRAMS = $(foreach crt,$(RUNTIMES),echoserver-$(crt) echoclient-$(crt))

all: $(PROGRAMS)

# The same sources with each C runtime: the programs call bsdsocket.library
# directly, so they need no socket library.
echoserver-%: echoserver.c
	$(CC) $(CFLAGS) -mcrt=$* -o $@ $<

echoclient-%: echoclient.c
	$(CC) $(CFLAGS) -mcrt=$* -o $@ $<

# Each server under volamos --net=loopback, with a client of each runtime: every
# client gets its line back, and Ctrl-C stops the server.
check: all
	./check.sh "$(VOLAMOS)" $(RUNTIMES) > check.out 2>&1

clean:
	rm -f $(PROGRAMS) check.out server.out

.PHONY: all check clean
