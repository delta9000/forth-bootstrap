# The seed

`000-seed.hex0` is a 1,020-byte Forth for i386, written as commented
hex0.  builder-hex0's built-in `hex0` assembles it in the boot;
`seed/build.sh` assembles it on the host into `./seed-forth`
with stage0-posix's `hex0-seed`. The seed reads a library and a compiler
from Forth files. That compiler builds kaem, eleven tools and the first
TinyCC.

`SPEC.md` is its specification: the 21 words, 64-bit cells on a
32-bit machine, how it reads its input by file name, its memory map and
its system calls (`brk`, `open`, `read`, `write`, `exit`).

## What fits in one KiB

The entire executable occupies 1,020 bytes, including the ELF headers.
The kernel, the command runner, the Forth library and the C compiler
are separate inputs. This is a measure of the Forth seed alone.

| Part | Before (`7e17fbd`) | Now | Bytes saved |
|---|---:|---:|---:|
| ELF and program headers | 84 | 84 | 0 |
| 21 dictionary headers | 267 | 183 | 84 |
| Instructions | 840 | 753 | 87 |
| **Total** | **1,191** | **1,020** | **171** |

Each link stores one four-byte i386 pointer. On either stack it still
takes an eight-byte cell. For code that inspects headers, flags move
from offset 8 to 4, length from 9 to 5 and the name from 10 to 6.
Use `ptr@` to follow a link in the library. Load the seed and library
from the same revision.

The outer loop builds a number in the zero cell that `find` returns
on a miss. The reader saves the old stack top once per token. Four
arithmetic words share one return sequence. Both compiled calls and
return cells keep their original formats. All fifteen compiler outputs
must still match the same pins.

## How it was written

The original seed was written directly in hex0 from its specification
(HISTORY.md). The smaller layout keeps the annotated hex0 as the sole
source. During the edit a temporary script recalculated offsets, links
and displacements. The build needs only hex0-seed.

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

On a kernel without IA32 support, run
`I386_RUNNER=qemu-i386 tests/seed/test.sh`. This runs the 76 file
cases and checks 2,490 results in each of the two modes. The system
call trace still needs native execution.

To check the seed alone on builder-hex0, install `qemu-system-x86_64`
and allow room for a 4 GiB guest. The fetcher verifies the pinned
archive before extraction. For software emulation use

    archive=$(awk '{print $2}' tinycc/builder-hex0.SOURCES)
    python3 tools/fetch-archives.py "$archive" &&
        tar -xzf "$archive" -C build-out/tinycc-inputs &&
        QEMU_ACCEL=tcg tests/seed/boot-check.sh

With KVM available, omit `QEMU_ACCEL=tcg`. The guest assembles and
runs the seed, then prints its own image for comparison with the
host assembly.

An earlier seed for x86-64 (930 bytes, `seed/000-seed.hex0`) is at tag
`experiments-2026-11-21`.
