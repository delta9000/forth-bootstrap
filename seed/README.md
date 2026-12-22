# The seed

`000-seed.hex0` is a 1,191-byte Forth for i386, written as commented
hex0.  builder-hex0's built-in `hex0` assembles it in the boot;
`seed/build.sh` assembles it on the host into `./seed-forth`
with stage0-posix's `hex0-seed`. The seed reads a library and a compiler
from Forth files. That compiler builds kaem, eleven tools and the first
TinyCC.

`SPEC.md` is its specification: the 21 words, 64-bit cells on a
32-bit machine, how it reads its input by file name, its memory map and
its system calls (`brk`, `open`, `read`, `write`, `exit`).

## How it was written

The file was written directly in hex0, byte by byte, from the
specification alone, with an AI model under the owner's direction, as
most of this repository was (HISTORY.md).  There is no assembler source it
was converted from and no program that generated it.

Because nobody should have to trust hand-written hex, it is checked by
independent assemblers: `tests/seed/asm-check.py` takes the
instruction written in each line's comment, assembles the comments with
GNU as and, when installed, llvm-mc, and requires each assembler to
produce exactly the bytes in the file. The seed's behavior is tested
by `tests/seed/test.sh` (76 cases, and again under strace) and
by `tests/seed/boot-check.sh` on builder-hex0.

## How to read the file

A hex0 file is pairs of hex digits; `;` or `#` starts a comment that runs
to the end of the line.  Each line with bytes holds one thing only: an ELF
field, a field of a dictionary header, or one instruction.  The first
comment on a line is the instruction, and it is what the assemblers check;
a second comment is prose.  The comment block at the top of the file gives
the memory map, the registers with a fixed role and the layout of a
dictionary header.  Read that first; after it every routine can be read on
its own.

## Checking it

From the repository root:

    seed/build.sh
    sha256sum -c tests/pins/seed.sha256
    python3 tests/seed/asm-check.py
    tests/seed/test.sh

An earlier seed for x86-64 (930 bytes, `seed/000-seed.hex0`) is at tag
`experiments-2026-11-21`.
