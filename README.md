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

## Try the direct boot

From the repository root on x86 Linux, use Python 3, GNU binutils
and QEMU with SeaBIOS. Allow 4 GiB for the guest.

```sh
python3 boot/build.py --run
```

The kernel runs [the same program](boot/answer.fth) twice. It prints
**42**, then **44**. Each call builds a fresh array. A counter in the
resident dictionary survives the first call and selects the next entry.

To build TinyCC, follow [Reach TinyCC](boot/README.md#reach-tinycc).
Its final command uses software emulation by default.

```sh
./check-all.sh --forth
```

Expect `resident Forth: 15 jobs` and `one-boot-check: OK, 32 files`.
Two optional checks let you inspect the result.

- With QEMU user emulation, run `python3 tests/tinycc/answer.py` on
  your own build. The guest's TinyCC compiles a C version of `21 twice`.
  The program exits with status 42.
- Run `python3 boot/trace.py` to boot again under a debugger. Follow
  the sector's `+` through the assembler and all fifteen jobs. At the
  last stop, inspect the first TinyCC in RAM before Forth writes it.

## The default boot for comparison

Running `./check-all.sh` without arguments selects the older
builder-hex0 route. Both boots start with one 512-byte sector.
They differ in how the kernel and the Forth library get into memory.

| Step | Direct Forth boot | Default boot |
|---|---|---|
| Build the kernel | Forth assembles an [adapted kernel](boot/kernel.fth) | builder-hex0 assembles its second stage from hex0 text |
| Start Forth for a job | The kernel jumps back into the resident dictionary | The kernel runs an [854-byte executable](seed/README.md) it assembled from hex0 |
| Read `/boot/start.fth` | The library is already present, so the file holds just the kaem job | The file starts with the library, then the same job |
| Export `/seed-forth` | A snapshot of the resident dictionary | The 854-byte executable |

The default shell runs all three commands below. The direct boot
uses only the last two.

```text
hex0 /seed/000-seed.hex0 /seed-forth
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
| The first two compilers, `tcc-mes` and `tcc-boot0`, plus 21 other build products | The same [23 local pins](tests/pins/tinycc.sha256) for both boots |
| `/seed-forth` | A separate pin for each boot |

The first two compilers differ from live-bootstrap's. Agreement on
compilers begins at `tcc-boot1`. Neither boot reruns MesCC. Both
use shared sources, build commands and an i386 target. Matching
digests can coexist with a shared bug. See [the comparison](tinycc/README.md#the-junction-on-the-host)
for the individual files and [the limits on reproduction](tinycc/README.md#what-does-not-reproduce).

## What you trust

**512 bytes** counts the guest code supplied in executable form on
the direct boot disk. Three Forth files extending the sector spell
out [297 more instruction bytes](boot/README.md#check-the-boot).
The library and compiler contain further handwritten machine code.

Both boots depend on the CPU, BIOS, QEMU, the host that prepares and
checks the disk, and the sources they process. Use trusted inputs.
The sector assumes well-formed Forth and [enough memory for both
stacks and the dictionary](boot/README.md#machine-assumptions).

- **Direct boot.** GNU `as` and `ld` build the sector. Python reads
  the pinned live-bootstrap archive to prepare the job and obtain
  the published digests. This path needs no hex0 or prebuilt Forth.
- **Default boot.** On the host, `hex0-seed` assembles builder-hex0's
  first stage and a copy of the i386 Forth seed. The host runs that
  Forth to build tools that unpack sources, including the kernel and
  the live-bootstrap scripts and checksums.
- **Both boots.** Bash and Python prepare the disk and check the
  exports. The [disk writer](tinycc/one-boot-disk.py) names 37 vendor
  files from the two submodules. The guest checks the three
  [source archives](tinycc/SOURCES) again with its own `sha256sum`.

## Reading order

1. Start at [the sector](boot/README.md#how-the-dictionary-grows)
   or [the Linux seed](seed/SPEC.md). Both provide the calling
   convention used by the library.
2. Read [the shared library](forth/010-lib.fth) and its
   [contract](forth/CONTRACT.md).
3. Follow [the load list](forth/layers.fth) from the compiler's
   memory allocator through the [C compiler](cc/README.md).
4. Read [how the jobs fit together](tinycc/README.md), then see
   [what goes on the disk](tinycc/one-boot-disk.py).

The book pins a source commit. To check an edit against the book,
run `FORTH_BOOTSTRAP=/absolute/path/to/forth-bootstrap ./check.sh`
in the matching book checkout. The listings reconstruct the sector,
seed, library, compiler layers and selected jobs byte for byte.

## Running it

For the direct boot, follow [Reach TinyCC](boot/README.md#reach-tinycc).
The commands below exercise the **default builder-hex0 route**.

Use x86-64 Linux with native i386 execution, Bash, coreutils, Python 3,
curl, GNU binutils, `strace`, `bwrap` and `gcc -m32`. The default boot
tests use `qemu-system-x86_64` with writable `/dev/kvm`. From the
repository root, run

```sh
git submodule update --init --recursive
python3 tools/fetch-archives.py
./check-all.sh
```

On a fully equipped host, expect `14 OK, 1 SKIP, 0 FAIL`. The
[script](check-all.sh) lists what each test needs. Check every
skip. Step 11 runs only with `CHECK_STANDIN=1`. It uses a GCC-built
reference that has produced two different versions of `tcc-boot0`.
Steps 10 and 15 check the Forth route's build against its local pin.

Without native i386 execution or KVM, you can still test the seed
and boot the comparison disk. After fetching the sources, install
QEMU user and system emulation and allow 4 GiB for the guest.

```sh
I386_RUNNER=qemu-i386 tests/seed/test.sh
I386_RUNNER=qemu-i386 QEMU_ACCEL=tcg tests/tinycc/one-boot-check.sh
```

The first setting runs i386 host programs under QEMU. The second
selects software emulation for the guest. Look for
`one-boot-check: OK, 32 files`. These two commands leave the syscall
traces and sandboxed host replay to the full suite.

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
