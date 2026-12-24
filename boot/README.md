# One Forth from the boot sector to TinyCC

The BIOS loads [512 bytes](sector.s). Those bytes know eleven Forth
words. Forth reads a library from disk and adds it to the dictionary.
Then an assembler written in Forth uses the library to build a kernel.
When the kernel calls back into Forth, the **same library** is still
there. Each compiler job starts from that library and loads the C
compiler afresh.

The 512 bytes count the executable code supplied on disk. The
BIOS, the machine running the build, the host tools and the input
sources also enter into [what you trust](../README.md#what-you-trust).

Try it on x86 Linux with Python 3.11+, GNU binutils and QEMU with SeaBIOS.
Run the commands from the repository root. Allow 4 GiB for the guest.

```sh
python3 boot/build.py --run
```

The kernel runs the same file twice. Will it print the same answer?

```forth
: twice dup + ;
create answers  21 twice ,  22 twice ,
runs @ 1- answers cell[] @
```

[The file](answer.fth) creates an array containing 42 and 44. The
variable `runs` lives in the dictionary the sector built. Forth adds
one to it each time the kernel calls back. The first call reads
element zero and prints **42**. The second reads element one and
prints **44**. Both calls create the array from scratch.

## Run one exercise

[lesson.py](lesson.py) makes a temporary disk, boots it with QEMU
system emulation and watches the guest through a private debugger
pipe. Each invocation starts over. Run trusted programs only. QEMU
has no network card and sees just the temporary disk.

| Command after `python3 boot/lesson.py` | What the guest does |
|---|---|
| `sector FILE` | Read the Forth text directly after the sector. |
| `primitives FILE` | Read [primitives.fth](primitives.fth) and [reader.fth](reader.fth) first. |
| `run FILE` | Assemble the kernel, then run a Forth job with the resident library. |
| `build FILE -o OUT` | Run a teaching compiler written in Forth. It reads `/input` and writes `/out`. Run the result in the same boot. |
| `cc FILE -o OUT [--run]` | [Load all compiler layers](lesson.fth) and compile a C file. Add `--run` to execute it in this boot. |
| `exec FILE` | Load an i386 executable on a fresh disk and run it. |

Use `-` for source on standard input with `sector`, `primitives`,
`run` or `cc`. With `build` standard input supplies the bytes of
`/input`. An interactive terminal gives an empty file. Use
`--include PATH` once per extra file. The guest sees each basename
under `/` for Forth or beside `/src/input.c` for C. The runner puts
the compiler layers named in the job on disk. Only Forth decides
which files to open.

The first two commands check the sector digest, stop at `hlt` and
read the data stack from the saved pointer below the scanner's
return address. The runner omits the dummy cell and prints the
unsigned values, top last. It also checks that scanning reached
the padding, the return stack balanced and compile mode ended.
The sector itself makes no such report.

For the other commands the runner also verifies the kernel digest
in RAM before starting it. It gets breakpoint addresses from the
labels the Forth assembler filled in. At `write` it copies the
bytes sent to file 1 or 2. At `exit` it reads the low byte of EBX.
These exercises run one process at a time. `run` returns the job's
status. A successful compiler job leaves `/out` in the guest's
file table. The runner copies that file to `OUT` and reports its
length. When asked to run the program, it prints `exit N` and
returns zero. The host never executes `OUT`.

## Follow one word

Here is the first definition in [the shared library](../forth/010-lib.fth).

```forth
: cell[]  swap 8 * + ;
```

Give it an index and a base address. It returns the address of the
indexed eight-byte cell. With 3 and 192 it gives 216.

1. **Before the kernel runs**, [the assembler](x86.fth) uses that
   calculation to pack a register number into an instruction.
   In `eax ebx mov,`, the destination contributes hexadecimal `C0`
   (192) and the source contributes 3. Putting 3 in bits 3 through 5
   gives `D8` (216). The resulting instruction is `89 D8`.
2. **After the kernel starts**, [the C compiler](../cc/040-cc-prep.fth)
   calls the same code to clear each bucket in its macro table.
   The index is now a bucket number and the base is the start of
   the table. [The symbol table](../cc/070-cc-sym.fth) uses it too.

## How the dictionary grows

Read the files in [disk order](build.py). The boot sector makes four
BIOS reads of 64 sectors each, switches to 32-bit protected mode and
interprets the text in RAM. Forth uses 64-bit cells from its first
word. The top cell lives in EDX:EAX. A call pushes a zero and a
32-bit return address, so a return address fits in a cell too.
Every ordinary word returns with `ret 4`.

| Read this | What changes |
|---|---|
| [sector.s](sector.s) | `:` and `;` compile definitions. The other words are `dup swap @ ! c! + nand drop state`. |
| [primitives.fth](primitives.fth) | `code:` makes a header. `c,` writes one byte of its body. This gives us multiplication, division, return-stack operations and a way to issue system calls. |
| [reader.fth](reader.fth) | `token` reads through `key`. The new `:` uses it to read a name. The dictionary links still lead back into the sector. |
| [010-lib.fth](../forth/010-lib.fth) | The sector compiles `cell[]` and eventually `interpret`. That word takes over the input loop. With no argument list yet, `key` keeps reading from RAM. |
| [resume.fth](resume.fth) | Save the newest header, the end of the resident words and the address of `enter`. |
| [assemble.fth](assemble.fth), [x86.fth](x86.fth) | Give the assembler its own `c,` and output cursor so that writing the kernel leaves the dictionary intact. |
| [passes.fth](passes.fth), [kernel.fth](kernel.fth), [handoff.fth](handoff.fth) | Read the kernel twice. The first pass records label addresses. The second writes the final jump distances. Only the input and output cursors rewind. |
| [gate.fth](gate.fth) | Return briefly to real mode for the kernel's BIOS setup. Jump to the kernel at `0x7E00`. |

The kernel reads commands and files from sector 257 onward. File
number 4, `/seed-forth`, has two uses. Executing it jumps to `enter`.
Reading it copies the resident bytes beginning at `0x30000`, including
the saved dictionary head in the last cell.

### What a new job inherits

A job gets fresh stacks and working memory. [The compiler](../forth/020-cc-arena.fth)
uses `native!` to make library words jump to faster versions in that
memory. The kernel clears it between jobs, leaving those jumps aimed
at zeros.

So `resume` calls `unpatch` first. For each five-byte jump, `native!`
logs the address and the original eight bytes. Restoring these in
reverse order works even if a job redirected the same word twice.
Keep the log intact, limit each job to 255 redirects and leave
`unpatch` and everything it calls unpatched. Even `1-` can point
into cleared memory, so `unpatch` uses the sector's `+` instead.

Next, `resume` restores the literal compiler and the last resident
header. The assembler's private words disappear from lookup. New
definitions start at `0x0805A000` and link back to the resident words.
The job reads files through the same `key`, now redirected to
`file-key`. Each compiler job reloads the C compiler. The library
stays in memory.

The kernel exports only the resident part of the dictionary as
`/seed-forth`. The snapshot includes the saved head and can still
contain jumps into the last job. That job's definitions live outside
the snapshot. You can inspect the bytes, but running them requires
the rest of the guest's memory.

## Check the boot

```sh
python3 boot/test.py
```

- GNU `as` and, when installed, `llvm-mc` assemble the sector independently.
  [The instruction check](asm_check.py) also assembles 152 instructions
  from comments in `primitives.fth`, `reader.fth` and `resume.fth`.
  It compares each line with the numbers in the source, 297 explicit
  machine-code bytes in all.
- QEMU runs [a short example](twice.fth) using the sector alone.
  The test reads 42 from VGA memory. A separate run checks all 28
  bytes of the first `twice` definition, both dictionary pointers
  and the answer on the stack. Other cases cover 64-bit arithmetic,
  name lookup, a 255-byte name spanning sectors and a 256-byte name
  that must halt the sector before it writes a header.
- [A separate model](model.py) checks the assembler's two passes and
  short jumps. Before the processor changes the descriptor table,
  the test compares all 3,597 kernel bytes and all 66 gate bytes
  in guest RAM with the model. The model supplies no bytes to the disk.
- Hardware breakpoints catch `cell[]` during assembly and in both
  demo jobs. Each time the test follows its last call back to `+`
  in the boot sector and checks the return address on the stack.
- Six jobs on one disk check what survives between calls. The first
  redirects `cell[]` twice and changes the literal compiler. The next
  checks that both changes were undone. A long name and a missing
  semicolon each stop one job. In each case the next job still runs.
- A separate test forces one failed kernel read and one failed write,
  then checks every disk byte after retry.

Run `python3 boot/build.py` to keep `sector.bin`, `prefix.bin`,
`twice.img` and `demo.img` in `build-out/boot/`. Only the first two
sectors of `twice.img` carry code or text. Keep the padding for the
BIOS reads. To supply your own copy of the pinned sector, use
`python3 boot/build.py --sector FILE --run`.

## Reach TinyCC

Add Git, Bash, coreutils and curl. Fetch the source submodules and
three pinned archives. There is no host Forth to install.

```sh
git submodule update --init vendor/stage0-posix vendor/mescc-tools
git -C vendor/stage0-posix submodule update --init M2libc mescc-tools-extra
git -C vendor/mescc-tools submodule update --init M2libc
python3 tools/fetch-archives.py
./check-all.sh
```

This checks prerequisites, tests the record reader and disk writer,
checks the library and compiler instructions, runs `python3 boot/test.py`
and runs `./test.sh` before booting through TinyCC. QEMU uses TCG
by default. For just the TinyCC boot and its output checks, run
`tests/tinycc/one-boot-check.sh`.

The host reads live-bootstrap's archive to prepare a script and
obtain the published checksums. Starting at sector 257, the
[disk writer](../tinycc/one-boot-disk.py) lists 34 directories and
73 files, including 37 from `vendor/`. Two shell commands follow.

```text
/seed-forth /boot/start.fth
/x86/bin/kaem --verbose
```

The first call reads `/boot/start.fth`, which contains just the
[kaem job](../tinycc/jobs/build-kaem.fth). The library already
lives in the dictionary. Kaem calls `/seed-forth` fourteen more
times with the same first argument. A second argument names the job to run first, so these
calls build eleven installed tools, two early unpacking tools and
the first TinyCC without rebuilding kaem.

TinyCC then builds its successors. The guest compiles
[hex0-export](../tinycc/hex0-export.c), a file copier, and uses it
to export the results over the front of its disposable disk.

[The check](../tests/tinycc/one-boot-check.sh) verifies the startup
commands and four archive checks in the console log. It requires all
32 nonempty exports in order, followed by `end` and a newline.
Eight, including `tcc-boot1` and the final `tcc`, must match
live-bootstrap. Another 23 must match the [local pins](../tests/pins/tinycc.sha256).
For the remaining file, `/seed-forth`, the host checks the
[snapshot digest](pins.sha256) and [follows its links](snapshot.py) to verify that `runs` holds 15. The files and
logs are in `build-out/boot/tinycc/`.

Want to use the compiler you just built? Run `python3 tests/tinycc/answer.py` on your own successful build.
It checks the final compiler, startup files and libraries against the
published digests. In a fresh boot [this Forth job](../tests/tinycc/answer.fth)
passes the compiler its arguments with `execve`. TinyCC links a C
version of `21 twice` with the exported startup code and libraries.
The kernel runs the result. Expect exit status 42.

To watch the calls, run `python3 boot/trace.py` with those same
sources. The debugger finds `cell[]` by name on a short boot. Then
it boots a fresh TinyCC disk and sets a breakpoint at that address.

It checks each job's argument count and argument strings. It samples
the first call to `cell[]` during assembly and the first in each of the
15 jobs. At those 16 calls it checks the counter `runs`, which goes
from 0 to 15. In the kaem job it follows one extra call. Bucket zero
returns the base unchanged, so bucket one lets us see the address
advance by eight.

For each sampled call the debugger checks the caller, the 41 bytes
of `cell[]`, the sector's `+`, the operands and both stacks. It follows
the return to verify `base + 8 * index` modulo 2⁶⁴.

The last stop is the call to `write` from
[`tcc-write-output`](../tinycc/tcc-compile.fth). The debugger reads
the buffer address and byte count from the Forth stack. It hashes
the first TinyCC right there in RAM, before the kernel writes it.
The digest must match the local `tinycc/tcc-first` pin. Use the full
check above to follow the later builds and verify the exported files.

## Machine assumptions

This path targets QEMU with a PC BIOS, extended disk reads and fast
A20. The sector saves the 16-bit general registers around each read.
The BIOS must preserve DS. The boot text occupies 110,029 bytes of
a 128 KiB window at `0x40000`. To count it after an edit, run
`python3 -c "from boot.build import source; print(len(source()))"`.
The dictionary grows from `0x30000`
toward it. The data stack grows down from `0x08059000`.

Use trusted, well-formed input. Balance both stacks and keep growing
definitions clear of unread text. The sector checks neither bound.
Names are case sensitive. The sector reads unsigned decimal modulo
2⁶⁴ and treats bytes up to space as delimiters. A leading backslash
skips through a required newline. End the source with whitespace and
zero padding.

Tokens must occupy 1 to 255 bytes. Before the kernel starts, byte
256 halts the boot. For file input, `resume` redirects `too-long` to
`unknown`, which prints the first 256 bytes followed by `?` and exits
the job with status 2.

The kernel adapts Richard Masters' [builder-hex0 stage 2](https://github.com/ironmeld/builder-hex0/blob/a2781242d19e6be891b453d8fa827137ab5db31a/builder-hex0-x86-stage2.hex0)
under its [MIT license](LICENSE-kernel). It retains the shell and
system calls and replaces the hex0 startup with the resident Forth
entry point. Its disk handlers preserve the sector count on retries.
