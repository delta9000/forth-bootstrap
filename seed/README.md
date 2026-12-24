# The Forth seed for Linux and builder-hex0

Part of the [builder-hex0 appendix](../APPENDIX.md).

[`000-seed.hex0`](000-seed.hex0) is the source for a small Forth
interpreter. The resulting i386 ELF executable occupies 854 bytes
and runs on Linux and in the comparison boot.

- On the Linux host, `seed/build.sh` uses stage0-posix's `hex0-seed`
  to assemble `./seed-forth`.
- In the comparison boot, builder-hex0's built-in `hex0` command
  assembles the same source into `/seed-forth`.

The [direct Forth boot](../boot/README.md) starts with eleven words
in its boot sector and keeps its dictionary in RAM through the TinyCC
build. It never loads the ELF. Both boots use the same 64-bit cells,
calling convention, Forth library and C compiler.

The C compiler is written in Forth. The first of fifteen Forth jobs
builds the command runner kaem from C. Kaem starts the other fourteen
jobs. Two build early copies of `ungz` and `untar`. Eleven build the
installed tools, including patched versions of those two. The last
builds the first TinyCC, `tcc-mes`.

The [seed specification](SPEC.md) describes the 21 built-in words
and the memory map. It explains how the seed stores 64-bit cells on
a 32-bit machine, reads input from a named file and uses five system
calls (`brk`, `open`, `read`, `write`, `exit`).

## What fits in one KiB

Here is how the size of the i386 executable changed, in bytes.

| Part | `7e17fbd` | `68d4fb5` | `393b8fb` | Now |
|---|---:|---:|---:|---:|
| ELF and program headers | 84 | 84 | 84 | 84 |
| 21 dictionary headers | 267 | 183 | 183 | 103 |
| Instructions | 840 | 753 | 683 | 667 |
| **Total** | **1,191** | **1,020** | **950** | **854** |

The change from 950 to 854 bytes saves **96 bytes**. The dictionary
accounts for 80 of them. Each word links back to the previous word.
For 20 of the 21 built-in words, the distance fits in the upper seven
bits of a one-byte tag. The low bit holds the immediate flag. Each
short link saves a four-byte pointer.

For example, the header of `!` starts 12 bytes after the header of
`dup`. The tag for `!` is 24. Shift it right one bit to recover 12,
then subtract 12 from the tag's address to find `dup`.

A distance of zero tells Forth to read a four-byte pointer just
before the tag. The oldest word, `dup`, ends the chain with a null
pointer. The word `:` always writes a full pointer, so a new definition
can follow a body of any size that fits in memory. On either stack
an address still occupies an eight-byte cell.

Changes to the instructions save the other 16 bytes. Division now
uses one loop for all nonzero divisors, computing one bit of the
quotient on each of 64 steps. This costs time for small divisors.
When `key` reads a byte, it saves the buffer address on the stack.
The word `token` leaves that address in place as its first result.

## What the kernel assembles

At `68d4fb5`, builder-hex0 assembled two programs from hex0 text.
A 632-byte command runner started the 1,020-byte Forth with several
arguments. The kernel's own shell can pass just one argument.

For the comparison boot, the [disk writer](../tinycc/one-boot-disk.py)
now puts the library and [the first job](../tinycc/jobs/build-kaem.fth)
in one file, `/boot/start.fth`. That file name is the only argument
the shell needs to pass to Forth. The kernel assembles just the seed,
then runs it to build kaem.

These changes cut the number of bytes the kernel assembles from
1,652 to 854, a saving of 798 bytes (48.3%). The boot sector still
occupies 512 bytes. It decodes the 4,096-byte second stage, which
includes the built-in assembler. Counting both kernel stages, the
total falls from 6,260 bytes to 5,462. Only the boot sector arrives
assembled. The Forth and C sources are additional inputs.

On the host, the 229-byte AMD64 `hex0-seed` assembles the boot sector
and a reference copy of the Forth. The [boot check](../tests/seed/boot-check.sh)
compares that copy with the executable assembled inside the guest.

## How it was written

The original i386 seed was written directly in hex0 from its
specification. The [project history](../HISTORY.md) describes how
it came into use. A temporary script recalculated offsets, links
and displacements as the seed shrank. The annotated hex0 remains
the sole source, and `hex0-seed` can assemble it on its own.

## How to read the file

Start with the comments at the top of the file. They give the memory
map, explain which registers have fixed roles and show the layout
of a dictionary header. You can then read each routine on its own.

Each pair of hex digits represents one byte. Either `;` or `#`
starts a comment that runs to the end of the line. Each line of
bytes encodes one ELF field, one dictionary header field or one
instruction. The first comment identifies the field or spells out
the instruction. A second comment explains the code.

You can check the instructions against the bytes.
[`asm-check.py`](../tests/seed/asm-check.py) takes the instructions
from the comments and assembles them with GNU `as` and, if installed,
`llvm-mc`. Each assembler must reproduce the bytes in the file.

## Checking it

On x86-64 Linux with the submodules initialized, run these checks
from the repository root.

    seed/build.sh
    sha256sum -c tests/pins/seed.sha256
    python3 tests/seed/asm-check.py
    tests/seed/test.sh

The last command runs 83 cases. It also checks 2,490 arithmetic
results in each of two modes, interpreted and compiled.

On a kernel without IA32 support, use
`I386_RUNNER=qemu-i386 tests/seed/test.sh` for the last command.
With native i386 execution, you can also run
`tests/seed/test.sh --strace` to check the system calls in all 83 cases.

To check the seed alone on builder-hex0, install `qemu-system-x86_64`
and allow 4 GiB for the guest. These commands verify the pinned
archive before extraction and boot the guest under software emulation.

    archive=$(awk '{print $2}' tinycc/builder-hex0.SOURCES)
    python3 tools/fetch-archives.py "$archive" &&
        tar -xzf "$archive" -C build-out/tinycc-inputs &&
        QEMU_ACCEL=tcg tests/seed/boot-check.sh

With KVM available, omit `QEMU_ACCEL=tcg`. The guest assembles and
runs the seed. A Forth test prints the bytes of `/seed-forth` in hex
so the host can compare them with its own copy.

An earlier seed for x86-64 (930 bytes, `seed/000-seed.hex0`) is at tag
`experiments-2026-11-21`.
