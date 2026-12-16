Part of the [Amiga GCC User's Manual](manual.md).

# Keywords and attributes

## Keywords

The compiler predefines these keywords, each a macro for an attribute, as
SAS/C has them. This manual writes attributes in the syntax of C23 and C++11,
`[[gnu::name]]`. The older GNU extension `__attribute__((name))` has the
same meaning, and is also accepted in the language modes before C23.

| keyword | on | effect |
|---|---|---|
| `__chip` | variable | in chip memory, where the custom chips can reach it |
| `__fast` | variable | in fast memory |
| `__far` | variable | addressed absolutely, also in [base-relative code](options.md#addressing-data), so it doesn't count against the 64 KB a4 reaches |
| `__near` | variable | in the ordinary data section: a4-relative in base-relative code |
| `__saveds` | function | loads its own a4 on entry, for a function called from outside the program, such as a hook or a callback: see [options.md](options.md#addressing-data) |
| `__regargs` | function | arguments in registers: `[[gnu::regparm(2)]]`, see [abi.md](abi.md#register-arguments) |
| `__stdargs` | function | arguments on the stack, also with `-mregparm`: `[[gnu::stkparm]]` |
| `__saveallregs` | function | saves and restores every register but those that hold its return value: d0, d0/d1 for a 64-bit value or an 8-byte struct, fp0 for a floating-point value with an FPU, and d0 with the address of a value returned in memory. A `void` function restores all of them. See [below](#functions-that-save-all-registers) |
| `__entrypoint` | function | saves no registers, not even those a caller expects to keep |
| `__interrupt` | function | returns with `rte`, for a raw 68000 exception vector. Exec interrupt servers and handlers (`AddIntServer()`, `SetIntVector()`) are ordinary functions that return with `rts`: don't use it for them |
| `__stackext` | function | accepted and ignored: there is no stack extension |

Chip and fast variables go into sections of their own, which the linker turns
into hunks with that memory type. Far variables also get their own section, of
any memory type, outside the data that a4 reaches.

## Functions that save all registers

Code that calls a `__saveallregs` function relies on the attribute: it keeps
values in d0, d1, a0, a1, fp0 and fp1 across the call, unless the function
returns its value there. So the attribute must be true wherever it appears:

- A function written in assembly and declared `__saveallregs` has to preserve
  those registers too.
- A pointer to a `__saveallregs` function must not point to an ordinary
  function. The compiler [warns](abi.md#mixing-conventions) when one is
  converted to the other, unless by an explicit cast. An ordinary function
  pointer can point to a `__saveallregs` function.

In C++, and with `-flto`, only direct calls rely on the attribute, not calls
through a pointer or virtual calls.

## Arguments in registers

`__regargs`, `__stdargs`, `[[gnu::regparm(N)]]` and parameters that
name their register, such as `LONG value __asm("d2")`, are explained with
the other calling conventions in [abi.md](abi.md).
