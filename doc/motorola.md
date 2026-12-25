Part of the [Amiga GCC User's Manual](manual.md).

# Motorola assembler syntax

The assembler normally reads GNU syntax, as in GCC's output. With
`--amiga-compat`, it reads the syntax of the native Amiga assemblers instead:

```shell
m68k-amigaos-as --amiga-compat=vasm -m68000 -o length.o length.s
m68k-amigaos-gcc -mcrt=nix20 -O2 -o main main.c length.o
```

```
; LONG length (const char *);
	section	.text,code
	xdef	_length
_length	move.l	4(sp),a0
	move.l	a0,d0
.next	tst.b	(a0)+
	bne.s	.next
	sub.l	a0,d0
	not.l	d0
	rts
```

C functions and variables have an underscore in front of their names.
[Calling conventions](abi.md) describes the arguments and the registers that a
function must preserve.

The mode applies to a whole source file. It is only available in the
assembler for `m68k-amigaos`, not for `m68k-amigaoself`. To assemble with `gcc`,
use `-Wa,--amiga-compat=vasm`, but only for the assembler sources: GCC's own
output is GNU syntax.

## Choosing an assembler

The native assemblers disagree in details. `--amiga-compat` takes the name of
the one that the source was written for:

| option | assembler | optimizes |
|---|---|---|
| `--amiga-compat=vasm` | vasm with its Motorola syntax | yes |
| `--amiga-compat=devpac` | Devpac 3 | after `opt o+` |
| `--amiga-compat=genam` | GenAm 2.14, the assembler of Devpac 2 | after `opt o+` |
| `--amiga-compat=phxass` | PhxAss 4.40 | yes |

Use `vasm` for new sources, or if you don't know the assembler.

The differences are:

| | vasm | devpac, genam | phxass |
|---|---|---|---|
| `13\|6&3` | 13\|(6&3) = 15 | (13\|6)&3 = 3 | (13\|6)&3 = 3 |
| `2*3&1` | 2*(3&1) = 2 | 2*(3&1) = 2 | (2*3)&1 = 0 |
| `dc.w` and `dc.l` at an odd address | packed | aligned | packed |
| `rs.w` and `rs.l` at an odd offset | packed | aligned | packed |
| `cnop` in code fills with | `nop` | zeros | zeros |
| `\n` in a string | two characters | two characters | a newline |

## Optimization

The assembler replaces an instruction with a shorter one that does the same,
such as `move.l #1,d0` with `moveq #1,d0`, or `lea label,a0` with
`lea label(pc),a0`. The condition codes stay the same.

`--amiga-no-opt` turns this off with any of the assemblers. The source can
turn it on and off with `opt o+` and `opt o-`.

`bra`, `bsr` and `bcc` without a size take the shortest form that reaches
the label when the source is optimized, and a word otherwise.

## CPU

Like the rest of the toolchain's assembler, the mode accepts 68020
instructions unless an option such as `-m68000` selects another CPU.
`machine 68030`, `mc68030` and `opt p=68030` do the same in the source, and
`fpu` adds the FPU. The symbol `__CPU` has the number of the CPU.

## Syntax

- `;` starts a comment, as does `*` in the first column. The operands end at
  the first blank outside of quotes, unless it follows a comma. Text after
  that is a comment too: `dc.w 1 + 2` is just 1.
- A label starts in the first column, or ends with a colon. `label::` also
  exports it.
- `.label` and `1$` are local to the code between two ordinary labels.
  `label\.local` refers to a local label elsewhere.
- The names of symbols are case-sensitive, unless `opt c-` turns that off. A
  macro is also found if only the case differs.
- A symbol in `d(An)` is a 16-bit displacement on every CPU. An index register
  without a size is a word.

### Directives

| | |
|---|---|
| sections | `section name,type[,chip\|fast]`, `code`, `data`, `bss` and their `_c` and `_f` forms, `cseg`, `dseg`, `pushsection`, `popsection`, `idnt` |
| data | `dc`, `dcb`, `blk`, `ds`, `dr`, `asciiz`, `incbin`, `inciff` |
| alignment | `even`, `cnop`, `align` |
| symbols | `equ`, `=`, `set`, `equr`, `reg`, `freg`, `equ.x`, `xdef`, `xref`, `public` |
| structures | `rsreset`, `rsset`, `rs`, and likewise `so` and `fo`; `cargs`, `offset` |
| conditions | `if`, `ifeq`, `ifne`, `ifgt`, `ifge`, `iflt`, `ifle`, `ifd`, `ifnd`, `ifc`, `ifnc`, `ifb`, `ifnb`, `ifmacrod`, `ifmacrond`, `iif`, `else`, `elseif`, `endc` |
| macros | `macro`, `endm`, `mexit`, `purgem`, `rept`, `endr`, `inline`, `einline` |
| files | `include`, `incdir`, `end` |
| messages | `fail`, `assert`, `echo`, `printt`, `printv` |
| CPU and options | `machine`, `mc68000` to `mc68080`, `fpu`, `opt` |
| small data | `near`, `far`, `basereg`, `endb` |

`section gfx,data_c` and `section gfx,data,chip` both put data into chip RAM.

A macro finds its arguments in `\1` to `\9`, their number in `NARG`, and the
size after the macro's name in `\0`. `\@` is a different text in each call, for
labels. `\+`, `\-` and `\.` step through the arguments, and `REPTN` counts the
turns of `rept`.

`near a4` makes the following `label(a4)` a small data reference, like those of
code compiled with [`-fbaserel`](options.md#addressing-data).

## Limits

- `org` only sets the offset in an empty `bss` section, to describe hardware
  registers. Programs for a fixed address and `load` are not supported.
- Directives of the GNU syntax with a leading dot, such as `.globl`, are not
  available.
- A condition such as `ifgt *-start-1024` can depend on code whose branches
  may still become shorter. If this matters for the result, the condition can
  only contain `fail`, or a `dc` of the same size in both arms.
- An undefined symbol is external even without `xref`; the linker reports it
  if no other file defines it.
