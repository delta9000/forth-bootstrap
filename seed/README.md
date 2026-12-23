# The seed

`000-seed.hex0` is an 854-byte Forth for i386, written as commented
hex0.  builder-hex0's built-in `hex0` assembles it in the boot;
`seed/build.sh` assembles it on the host into `./seed-forth`
with stage0-posix's `hex0-seed`. The seed reads a library and a compiler
from Forth files. That compiler builds kaem, eleven tools and the first
TinyCC.

The [direct Forth boot](../boot/README.md) shares this seed's
64-bit cells, calling convention and library. Its sector starts a
dictionary that stays in RAM through the TinyCC job. That path
never loads this ELF.

`SPEC.md` is its specification: the 21 words, 64-bit cells on a
32-bit machine, how it reads its input by file name, its memory map and
its system calls (`brk`, `open`, `read`, `write`, `exit`).

## What fits in one KiB

The ELF headers, dictionary and code together occupy 854 bytes.

| Part | `7e17fbd` | `68d4fb5` | `393b8fb` | Now |
|---|---:|---:|---:|---:|
| ELF and program headers | 84 | 84 | 84 | 84 |
| 21 dictionary headers | 267 | 183 | 183 | 103 |
| Instructions | 840 | 753 | 683 | 667 |
| **Total** | **1,191** | **1,020** | **950** | **854** |

The latest reduction saves **96 bytes**. Of those, 80 come from
the dictionary. The 21 built-in words are close together, so 20
links can share the byte that holds the immediate flag. For example,
the header of `!` starts 12 bytes after the header of `dup`. Its tag is 24.
Shift right once to recover 12, then subtract 12 from the address
of the tag to find `dup`.

A zero distance means the previous address occupies the four bytes
just before the tag. This is how `dup` ends the chain with a null
pointer. The colon word always uses this form, so a new definition
can follow a body of any size that fits in memory. On either stack
an address still occupies an eight-byte cell.

The other 16 bytes come from the instructions. Division now uses
one loop for all nonzero divisors, computing a bit of the quotient
on each of 64 steps. This costs time for small divisors. In `token`,
the address saved by `key` doubles as the first result of `token`.

## What the kernel assembles

At `68d4fb5`, builder-hex0 assembled two programs from hex0 text.
It needed a 632-byte command runner to start the 1,020-byte Forth
with several arguments. The shell itself can pass one argument, so
the [disk writer](../tinycc/one-boot-disk.py) joins the library and
[the first job](../tinycc/jobs/build-kaem.fth) into one file. The
kernel starts Forth directly. Forth builds kaem from C.

Together the smaller Forth and the simpler startup remove 798 of the
1,652 decoded bytes after the kernel (48.3%). The boot sector remains
512 bytes. The second stage still decodes to 4,096 bytes and includes
the built-in assembler. Counting both kernel stages too, the total
falls from 6,260 to 5,462 bytes. Only the boot sector arrives
assembled. The Forth and C sources are additional inputs.

On the host, the 229-byte AMD64 `hex0-seed` assembles the boot sector
and a reference copy of the Forth. The [boot check](../tests/seed/boot-check.sh)
compares that copy with the executable assembled inside the guest.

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
by `tests/seed/test.sh` (83 cases, and again under strace) and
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
`I386_RUNNER=qemu-i386 tests/seed/test.sh`. This runs the 83 file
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
