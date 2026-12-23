# One Forth from the boot sector to TinyCC

The BIOS loads [512 bytes](sector.s). Those bytes know eleven Forth
words. From there, **one dictionary** grows to include a library, an
assembler and a C compiler. The assembler builds a kernel. When the
kernel needs to run Forth, it calls back into that dictionary.

Try it on x86 Linux with Python 3, GNU binutils and QEMU with SeaBIOS.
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

At no point does the guest assemble, load or run the 854-byte ELF
used by the [default boot](../seed/README.md).

## How the dictionary grows

Read the files in [disk order](build.py). The BIOS sector reads
256 more sectors into RAM, switches to 32-bit protected mode and
begins interpreting the text there. Forth uses 64-bit cells from
its first word. The top cell lives in EDX:EAX. A call pushes a
zero and a 32-bit return address, so a return address fits in a
cell too. Every ordinary word returns with `ret 4`.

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

A job gets fresh stacks and working memory. This matters because
[the compiler](../forth/020-cc-arena.fth) speeds up library words by
writing jumps to faster versions in that memory. Calling such a word
after the kernel cleared its target would jump into zeros.

So `resume` first undoes the jumps in reverse order and restores
the literal compiler. It resets the dictionary head to the last
resident definition. The assembler's private words disappear from
lookup. New definitions begin at `0x0805A000` and link back to the
resident words. The job gets its input through the same `key`, now
redirected to a file. Each compiler job loads the C compiler again.
The library was loaded once.

The exported bytes of `/seed-forth` show the dictionary at the end
of the last job. They can still contain jumps into that job. They
are a snapshot for inspection and depend on the rest of guest RAM.

## Check the boot

```sh
python3 boot/test.py
```

- GNU `as` and, when installed, `llvm-mc` assemble the sector independently.
  [The instruction check](asm_check.py) also assembles the comments
  beside the 296 explicit machine-code bytes in the three files that
  extend the sector. The source spells those bytes as numbers. Count
  them when assessing how much low-level code you have to read.
- QEMU runs [a short example](twice.fth) using the sector alone.
  The test reads 42 from VGA memory. It also checks name lookup,
  64-bit arithmetic and a name that crosses a disk sector.
- [A separate model](model.py) checks the assembler's two passes and
  short jumps. Before the processor changes the descriptor table,
  the test compares all 3,597 kernel bytes and all 66 gate bytes
  in guest RAM with the model. The model supplies no bytes to the disk.
- Hardware breakpoints catch `cell[]` during assembly and in both
  demo jobs. Each time the test follows its last call back to `+`
  in the boot sector and checks the return address on the stack.
  The test also injects one failed disk read and one
  failed write and checks every byte of the disk after the retries.

The build writes `sector.bin`, `prefix.bin`, `twice.img` and `demo.img`
in `build-out/boot/`. Only the first two sectors of `twice.img` carry
code or text. Keep the padding for the BIOS reads. To supply your own
copy of the pinned sector, use `python3 boot/build.py --sector FILE --run`.

## Reach TinyCC

Add Git, Bash, coreutils and curl. Fetch the source submodules and
three pinned archives. No host Forth or hex0 is required.

```sh
git submodule update --init vendor/stage0-posix vendor/mescc-tools
git -C vendor/stage0-posix submodule update --init M2libc mescc-tools-extra
git -C vendor/mescc-tools submodule update --init M2libc
python3 tools/fetch-archives.py $(awk '{print $2}' tinycc/SOURCES)
QEMU_ACCEL=tcg tests/tinycc/one-boot-check.sh --forth
```

The host reads live-bootstrap's archive to prepare a script and
obtain the published checksums. The kernel's shell runs two commands.

```text
/seed-forth /boot/start.fth
/x86/bin/kaem --verbose
```

The first job builds kaem. Kaem calls Forth fourteen more times to
build eleven installed tools, two early unpacking tools and the first
TinyCC. TinyCC then builds its successors. The guest compiles
[hex0-export](../tinycc/hex0-export.c), a file copier, and uses it
to export the results over the front of its disposable disk.

[The check](../tests/tinycc/one-boot-check.sh) compares 32 files.
Eight, including `tcc-boot1` and the final `tcc`, must match
live-bootstrap. Another 23 must match the same local pins used by
the default boot. The remaining file is `/seed-forth`. The direct
boot checks its [snapshot digest](pins.sha256) and [follows its
links](snapshot.py) to verify that `runs` holds 15. The files and
logs are in `build-out/boot/tinycc/`.

To watch the calls yourself, run `python3 boot/trace.py` with those
same sources. It finds `cell[]` by name on a short boot, then boots a
fresh TinyCC disk under QEMU. It checks the caller, counter, address
and bytes at the first call during assembly and in each job. It stops
inside the TinyCC job. Use the full check above for the final outputs.

## Machine assumptions

This path targets QEMU with a PC BIOS, extended disk reads and fast
A20. The sector assumes the BIOS preserves DS:SI, CX and DL on a
successful read. The boot text occupies 109,215 bytes of a 128 KiB
window at `0x40000`. The dictionary grows from `0x30000` toward it.
The data stack grows down from `0x08059000`.

Use trusted, well-formed input. Names are case sensitive. Tokens
must occupy 1 to 255 bytes. The sector reads unsigned decimal modulo
2⁶⁴ and treats bytes up to space as delimiters. A leading backslash
skips through a required newline. End the source with whitespace and
zero padding. The sector checks neither stack bounds nor the space
between code and input. Malformed input can halt or corrupt the guest.

The kernel adapts Richard Masters' [builder-hex0 stage 2](https://github.com/ironmeld/builder-hex0/blob/a2781242d19e6be891b453d8fa827137ab5db31a/builder-hex0-x86-stage2.hex0)
under its [MIT license](LICENSE-kernel). It retains the shell and
system calls and replaces the hex0 startup with the resident Forth
entry point. Its disk handlers preserve the sector count on retries.
