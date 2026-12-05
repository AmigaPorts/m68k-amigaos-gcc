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
