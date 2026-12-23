# Boot straight into Forth

The BIOS loads [512 bytes](sector.s) and starts a 16-bit Forth.
Its first input is the word `clear`. The next few lines teach it
`and`, `negate`, `1+` and `1-`. By the time it reaches the kernel
source, it knows how to encode x86 instructions.

The only executable supplied to the guest is the sector. The kernel
and the familiar 854-byte i386 Forth arrive as **Forth source**.
The sector builds both in RAM. Neither the host nor the guest runs
hex0 on this route.

## Watch it print 42

From the repository root, use Python 3, GNU binutils for x86 and
`qemu-system-x86_64` with SeaBIOS. Allow 4 GiB for the guest. No
submodules or downloads are needed for this example.

```sh
python3 boot/build.py --run
```

The kernel runs one command, `/seed-forth /answer.fth`. It echoes
the program name and argument on separate lines.

```text
/seed-forth
/answer.fth
42
Build finished.
```

Which Forth added 21 to 21? [The program](answer.fth) defines
`: twice dup + ;` and runs `21 twice`. The **i386 Forth** reads decimal
numbers and gets 42. The sector reads hexadecimal numbers. With
the same definition, it would leave `42` **in hex**, or 66 in decimal.

The script writes `build-out/boot/sector.bin`, `prefix.bin` and
`demo.img`. Use `--sector PATH` to supply a copy of the pinned sector
and skip the assembler and linker. The script boots a temporary copy.
On the raw console, the kernel also reports `ERROR: no hda writes!`
after finishing. The demo prints to the screen and leaves the disk alone.

### Can the sector do the addition on its own?

Yes. Put [twice.fth](twice.fth) immediately after the same sector.
Now the whole disk fits in **1 KiB**. It has no kernel or ELF.
The sector reads `15` in hex, doubles it, then prints the two
decimal digits. The program returns to the halt loop at `7CB0`.
Press Ctrl+A, then X to leave QEMU.

```sh
cat build-out/boot/sector.bin boot/twice.fth > build-out/boot/twice.img
truncate -s 1024 build-out/boot/twice.img
qemu-system-x86_64 -accel tcg -nic none -m 32M -nographic -drive file=build-out/boot/twice.img,format=raw
```

Change `15 twice` to `16 twice` and rebuild those two sectors.
Predict the output before booting again.

## Follow one instruction

Find `eax ebx mov,` in [kernel.fth](kernel.fth). It copies EBX into
EAX. The three words run from left to right. All numbers below are hex.

| Word | Stack after it runs | Bytes written |
|---|---|---|
| `eax` | `C0` | |
| `ebx` | `C0 C3` | |
| `mov,` | empty | `89 D8` |

Read the definitions in [x86.fth](x86.fth).

```forth
: reg-no 7 and ;
: modrm, reg-no 8 * + c, ;
: mov, 89 c, modrm, ;
```

`mov,` writes the opcode `89`. Then `reg-no` extracts the low three
bits of `C3`, giving 3. Multiply by 8 and add `C0` to get `D8`.
That byte names both registers. The final `c,` writes it and advances
the cursor by one.

What if an instruction jumps to a label we haven't read yet?
[assemble.fth](assemble.fth) gives each label a cell in RAM. The
first pass records addresses. [handoff.fth](handoff.fth) then rereads
the disk from sector 1. The first word, `clear`, forgets compiled
words but keeps the label cells. On this second pass every address
is available. The size of each instruction stays fixed. At the end,
`7E00 go` restores the boot drive number and jumps to the kernel.

## Account for every byte

| In the initial disk image | Contents |
|---|---|
| Sector 0 | 512 bytes including the disk packet, state and `55 AA` signature |
| From sector 1 | 76,527 bytes of source, in [build order](build.py), followed by zero padding |
| From sector 175 | Files and commands for the kernel, in a 64 MiB disk image |

The source consists of [the emitter](assemble.fth), [x86 words](x86.fth),
[ELF words](elf-words.fth), [the kernel](kernel.fth), [the seed](elf.fth)
and [the handoff](handoff.fth). Concatenate the six files without separators.

| RAM, inclusive | Purpose |
|---|---|
| `0600–07FF` | One input sector |
| Below `7000` and `7800` | Data and return stacks, respectively |
| `7C00–7DFF` | Boot Forth |
| `7E00–8BEF` | Kernel, 3,568 bytes |
| `8BF0–8F45` | i386 Forth, 854 bytes including ELF headers |
| `9000–97FF` | Labels and assembler state |
| `9800` upward | Dictionary and temporary token |

The kernel registers the adjacent ELF as file 4, `/seed-forth`.
The demo supplies one command. The full build supplies two.

```text
/seed-forth /boot/start.fth
/x86/bin/kaem --verbose
```

The [disk writer](../tinycc/one-boot-disk.py) joins the Forth library
and the first compiler job to make the guest's `/boot/start.fth`.

Both boot routes begin with 512 preassembled bytes. Counting that
sector, the kernel it builds and the ELF gives **4,934 bytes** here,
down from 5,462 with builder-hex0. The 528-byte saving is in the
kernel. This measure excludes source text, temporary dictionary code,
firmware and host tools.

## Check the handoff

```sh
python3 boot/test.py
```

[The model](model.py) implements the small Forth independently. It
checks stack use, initialized reads, the output bounds and every
short jump. It requires both passes to write the entire image and to
agree on all 257 label addresses. Its output is checked against
[pinned digests](pins.sha256). The disk writer copies only the sector
and the text into the prefix.

[The test](test.py) assembles the sector a second time with `llvm-mc`
when available. It exercises word lookup, stack operations, malformed
input and boundary cases in QEMU. A breakpoint at the first kernel
instruction lets it compare all 4,422 bytes of guest RAM with the model
before the kernel runs. Finally it injects a failed read and a failed
write and checks the entire disk after both retries.

The sector assumes trusted input and an x86 PC BIOS with extended disk
reads. Names are case sensitive. A token has at most 63 bytes, followed
by whitespace. Numbers use `0–9` and `A–F` and must fit in one 16-bit
cell. A lone `\` starts a comment through the next newline. An unknown
word, oversized token or number, exhausted dictionary, zero input byte
or failed sector read prints `?` and halts. The sector does not protect
the stacks, memory stores or jump targets. Run these images in QEMU.

## Reach TinyCC

Start with the same tools plus Git, Bash, coreutils and curl.
Fetch only the source submodules and three pinned archives.

```sh
git submodule update --init vendor/stage0-posix vendor/mescc-tools
git -C vendor/stage0-posix submodule update --init M2libc mescc-tools-extra
git -C vendor/mescc-tools submodule update --init M2libc
python3 tools/fetch-archives.py $(awk '{print $2}' tinycc/SOURCES)
QEMU_ACCEL=tcg tests/tinycc/one-boot-check.sh --forth
```

The host reads the pinned live-bootstrap archive to prepare the job
and obtain the published checksums. The guest builds kaem, eleven
tools and the first TinyCC. The [same checks](../tests/tinycc/one-boot-check.sh)
apply to all 32 exports. Eight files, including `tcc-boot1` and the final
`tcc`, must match live-bootstrap. The other 24, including the first
two compilers, must match this repository's pins. The program named
`hex0-export` is a [file copier](../tinycc/hex0-export.c) compiled from C
in the guest. It writes the results over the front of the guest disk.

The logs, record list and hashes are under `build-out/boot/tinycc/`.
Run the check without `--forth` for the [original route](../tinycc/README.md)
and its additional prerequisites. Compare the two `export.sha256` files.

## Kernel provenance

The kernel adapts Richard Masters' [builder-hex0 stage 2](https://github.com/ironmeld/builder-hex0/blob/a2781242d19e6be891b453d8fa827137ab5db31a/builder-hex0-x86-stage2.hex0)
under its [MIT license](LICENSE-kernel). It drops standalone boot support
and the built-in hex0 assembler, registers the ELF directly and retains
the sector-175 input stream. The BIOS error handlers use near calls,
identify reads and writes and preserve the remaining sector count on
retry. Writes request no extra BIOS flags.
