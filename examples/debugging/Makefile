CC = m68k-amigaos-gcc
GDB = m68k-amigaos-gdb
VOLAMOS = volamos
CFLAGS = -g -Og -mcrt=nix20 -Wall -Wextra

all: lawbreaker logging

lawbreaker: lawbreaker.c
	$(CC) $(CFLAGS) -o $@ $<

# kprintf() is in libdebug
logging: logging.c
	$(CC) $(CFLAGS) -DDEBUG -o $@ $< -ldebug

# volamos reports the write to address 0 and exits with 99.  Then gdb stops
# the program where the report says, on the line of the write.
#
# The log goes to volamos's stderr, apart from the program's output.
check: all
	$(VOLAMOS) --sanitize-lowmem lawbreaker > check.out 2>&1; test $$? = 99
	grep "invalid 4-byte write at 0x00000000" check.out
	./gdb-check.sh "$(VOLAMOS)" "$(GDB)" > check-gdb.out 2>&1
	grep -F '*(volatile unsigned long *)0 = 0xABADC0DE;' check-gdb.out
	$(VOLAMOS) logging > check-logging.out 2> check-logging.err
	grep "^[0-9]* libraries" check-logging.out
	grep -a "count_libraries:[0-9]*: [0-9A-F]* exec.library" check-logging.err

clean:
	rm -f lawbreaker logging check.out check-gdb.out check-logging.out check-logging.err volamos.err

.PHONY: all check clean
