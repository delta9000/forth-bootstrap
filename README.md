# forth-bootstrap

How far can a 512-byte Forth boot sector take you? On an emulated
PC in QEMU, it takes us to **TinyCC 0.9.26**.

The BIOS loads [a sector with eleven Forth words](boot/sector.s).
Its interpreter reads Forth text from disk and compiles a library
and an x86 assembler. The assembler builds a kernel. When the kernel
calls back into Forth, the library is still in memory.

Each Forth job loads the same [C compiler](cc/README.md) written in
Forth. It handles the subset of C needed to build the command runner,
the tools that prepare the sources and the first TinyCC. TinyCC then
builds its successors.

[Follow one word](boot/README.md#follow-one-word) from the assembler
into the compiler, or start with the [book](https://github.com/delta9000/forth-bootstrap-book/tree/optimize/seed).

## Try the boot

From the repository root on x86 Linux, use Python 3.11+, GNU binutils
and QEMU with SeaBIOS. Allow 4 GiB for the guest.

```sh
python3 boot/build.py --run
```

The kernel runs [the same program](boot/answer.fth) twice. It prints
**42**, then **44**. Each call builds a fresh array. A counter in the
resident dictionary survives the first call and selects the next entry.

## Run an exercise

Start with the sector alone. Define `twice`, use it and look for
42 on the stack. Then use `run` to try a file with the library loaded.
This time the kernel runs the file once, so it prints **42**.

```sh
printf ': twice dup + ; 21 twice\n' | python3 boot/lesson.py sector -
python3 boot/lesson.py run boot/answer.fth
```

Try the C compiler next. Forth compiles the source in the guest.
The runner saves the 226-byte executable and the guest runs it.
Look for `exit 42`.

```sh
work=$(mktemp -d)
printf 'int main(void) { return 42; }\n' > "$work/answer.c"
python3 boot/lesson.py cc "$work/answer.c" -o "$work/answer" --run
```

Run `./test.sh` to check the exercises, the library and the first
compiler layers under QEMU. See [how the runner observes the guest](boot/README.md#run-one-exercise)
to check what each command measures.

## Build TinyCC

Add Git, Bash, coreutils and curl. Fetch the source files and three
[pinned archives](tinycc/SOURCES), then run the checks.

```sh
git submodule update --init vendor/stage0-posix vendor/mescc-tools
git -C vendor/stage0-posix submodule update --init M2libc mescc-tools-extra
git -C vendor/mescc-tools submodule update --init M2libc
python3 tools/fetch-archives.py
./check-all.sh
```

The [check script](check-all.sh) tests the disk format, machine code
and boot sequence before running the whole build in QEMU. It uses
software emulation by default. To check for missing prerequisites
without starting the build, run `tests/tinycc/one-boot-check.sh --probe`.

Expect `resident Forth: 15 jobs` and `one-boot-check: OK, 32 files`.
The [logs and exports](boot/README.md#reach-tinycc) go to
`build-out/boot/tinycc/`. Two optional checks let you inspect them.

- Run `python3 tests/tinycc/answer.py` on your own build. In a fresh
  QEMU guest the exported TinyCC compiles a C version of `21 twice`.
  The guest runs the program and it exits with status 42.
- Run `python3 boot/trace.py` to boot again under a debugger. Follow
  the sector's `+` through the assembler and all fifteen jobs. At the
  last stop, inspect the first TinyCC in RAM before Forth writes it.

## What runs in the guest

Once Forth has assembled the kernel, the kernel reads two startup
commands from disk. Executing `/seed-forth` calls back into the
dictionary the sector started.

```text
/seed-forth /boot/start.fth
/x86/bin/kaem --verbose
```

The [first job](tinycc/jobs/build-kaem.fth) builds kaem from C.
Kaem reads `/kaem.run` and starts fourteen more Forth jobs. Two
build early unpacking tools. Eleven build the installed tools.
The last builds `tcc-mes` from janneke's TinyCC fork and GNU Mes's
C library. From there the build follows commands from
[live-bootstrap](https://github.com/fosslinux/live-bootstrap/tree/a49273cbb5c381b851198bc1e53c294702f4f7c9/steps/tcc-0.9.26).

## What matches

The [boot check](tests/tinycc/one-boot-check.sh) compares each of
the 32 exported files with an expected SHA-256 digest.

| Files | Reference |
|---|---|
| `tcc-boot1`, the final `tcc` and six installed libraries and startup files | Eight digests published by live-bootstrap |
| The first two compilers, `tcc-mes` and `tcc-boot0`, plus 21 other build products | [23 local pins](tests/pins/tinycc.sha256) |
| `/seed-forth` | The [resident dictionary pin](boot/pins.sha256) and a check that its counter holds 15 |

The first two compilers differ from live-bootstrap's. Agreement on
compilers begins at `tcc-boot1`. We use the published hashes
without rerunning MesCC. The builds share sources, commands and an
i386 target. Matching digests can coexist with a shared bug.
See [the comparison](tinycc/README.md#the-junction-on-the-host)
for the individual files and [the limits on reproduction](tinycc/README.md#what-does-not-reproduce).

## What you trust

**512 bytes** counts the guest code supplied in executable form on
the direct boot disk. Three Forth files extending the sector spell
out [297 more instruction bytes](boot/README.md#check-the-boot).
The library and compiler contain further handwritten machine code.

The build depends on the CPU, BIOS, QEMU, the host that prepares and
checks the disk, and the sources they process. Use trusted inputs.
The sector assumes well-formed Forth and [enough memory for both
stacks and the dictionary](boot/README.md#machine-assumptions).

GNU `as` and `ld` build the sector. Bash and Python prepare the disk
and check the exports. Python reads the live-bootstrap archive to
prepare the job and obtain the published digests. The [disk writer](tinycc/one-boot-disk.py)
names 37 vendor files from the two submodules. The guest checks the
three source archives again with its own `sha256sum`.

## Reading order

1. Start at [the sector](boot/README.md#how-the-dictionary-grows)
   and see how the dictionary grows.
2. Read [the shared library](forth/010-lib.fth) and its
   [contract](forth/CONTRACT.md).
3. Follow [the load list](forth/layers.fth) from the compiler's
   memory allocator through the [C compiler](cc/README.md).
4. Read [how the jobs fit together](tinycc/README.md), then see
   [what goes on the disk](tinycc/one-boot-disk.py).

The book pins a source commit. To check an edit against the book,
run `FORTH_BOOTSTRAP=/absolute/path/to/forth-bootstrap ./check.sh`
in the matching book checkout. The listings reconstruct the sector,
library, compiler layers and selected jobs byte for byte.

## Appendix

[Starting from builder-hex0](APPENDIX.md) covers the earlier boot
and the standalone Forth for Linux. Use it to compare outputs.

## Experiments

The [experiments tag](https://github.com/delta9000/forth-bootstrap/tree/experiments-2026-11-21)
preserves the x86-64 seed, K0 and K1 kernels, the M2-Planet comparison
and the route through GCC to Linux. The current build ends at TinyCC.

## History and credits

Most of this code was written with AI models under my direction.
[HISTORY.md](HISTORY.md) records how. I am reviewing it chapter by
chapter through the book. The [earlier size comparisons](HISTORY.md#earlier-size-comparisons)
cover the builder-hex0 route. [CREDITS.md](CREDITS.md) lists the upstream
sources and their licenses. The repository's own files are under the
[MIT License](LICENSE).
