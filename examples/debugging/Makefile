CC = m68k-amigaos-gcc
GDB = m68k-amigaos-gdb
VOLAMOS = volamos
CFLAGS = -g -Og -mcrt=nix20 -Wall -Wextra

all: lawbreaker

lawbreaker: lawbreaker.c
	$(CC) $(CFLAGS) -o $@ $<

# volamos reports the write to address 0 and exits with 99.  Then gdb stops
# the program where the report says, on the line of the write.
check: all
	$(VOLAMOS) --sanitize-lowmem lawbreaker > check.out 2>&1; test $$? = 99
	grep "invalid 4-byte write at 0x00000000" check.out
	./gdb-check.sh "$(VOLAMOS)" "$(GDB)" > check-gdb.out 2>&1
	grep -F '*(volatile unsigned long *)0 = 0xABADC0DE;' check-gdb.out

clean:
	rm -f lawbreaker check.out check-gdb.out volamos.err

.PHONY: all check clean
