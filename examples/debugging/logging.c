// Logs debug messages to the serial port with kprintf(), which works where printf() doesn't: with
// multitasking disabled, in interrupts, and before or after the C runtime.

#include <clib/debug_protos.h>
#include <exec/execbase.h>
#include <proto/exec.h>
#include <stdio.h>

#ifdef DEBUG
    #define LOG_ENABLED 1
#else
    #define LOG_ENABLED 0
#endif

// LOG("size %ld", size) prints the function and the line too.  Without -DDEBUG, the compiler still
// checks its arguments, but generates no code for it.
//
// The format is RawDoFmt()'s, not printf()'s: %d takes a 16-bit WORD, so an int needs %ld, a
// pointer is %08lx, and there is no %f.
#define LOG(format, ...) \
    do { \
        if (LOG_ENABLED) { \
            kprintf((CONST_STRPTR)"%s:%ld: " format "\n", \
                    __func__, (LONG)__LINE__ __VA_OPT__(,) __VA_ARGS__); \
        } \
    } while (0)

static int count_libraries(void)
{
    int count = 0;

    // Forbid() keeps other tasks from changing the list.  printf() may wait for the console, which
    // lets them run; kprintf() doesn't wait for any task.
    Forbid();
    for (const struct Node *node = SysBase->LibList.lh_Head; node->ln_Succ; node = node->ln_Succ) {
        const struct Library *library = (const struct Library *)node;
        LOG("%08lx %s %ld.%ld", library, node->ln_Name,
            (LONG)library->lib_Version, (LONG)library->lib_Revision);
        count++;
    }
    Permit();

    return count;
}

int main(void)
{
    LOG("started");
    printf("%d libraries\n", count_libraries());
    LOG("done");
    return 0;
}
