# forth-bootstrap

[One Forth dictionary](boot/README.md) takes us from the **512-byte
boot sector** to TinyCC. The BIOS loads eleven Forth words. Source
on disk adds a library and an x86 assembler. The assembler builds
a kernel that can run programs and call back into the same Forth.
A C compiler written in that Forth builds the command runner, two
unpacking tools, eleven installed tools and the first TinyCC.
TinyCC then builds its successors.
The last two compilers and six libraries and startup files match the
bytes published by [live-bootstrap](https://github.com/fosslinux/live-bootstrap).

For a short demonstration, use x86 Linux with Python 3, GNU binutils
and QEMU with SeaBIOS. Allow 4 GiB for the guest.

```sh
python3 boot/build.py --run
```

Watch the same program print 42, then 44. A counter in the dictionary
survives both calls. To follow the dictionary through all fifteen
jobs, [fetch the sources](boot/README.md#reach-tinycc) and run
`./check-all.sh --forth`. This path uses no hex0 and needs no prebuilt
Forth. The [disk writer](tinycc/one-boot-disk.py) names the 37 vendor
files it needs. The disk carries 73 files in all, starting at sector 257.

## The default boot for comparison

The default boot starts with builder-hex0's 512-byte sector.
It assembles the rest of the kernel from hex0 text. The kernel's
built-in `hex0` then assembles `seed/000-seed.hex0` into `/seed-forth`.
The shell needs just three commands.

```text
hex0 /seed/000-seed.hex0 /seed-forth
/seed-forth /boot/start.fth
/x86/bin/kaem --verbose
```

The second command creates the executable used by the third. The
[disk writer](tinycc/one-boot-disk.py) joins the Forth library and a
[short job](tinycc/jobs/build-kaem.fth) in `/boot/start.fth`. The job
loads the compiler and builds kaem from C.
Kaem reads `/kaem.run` and starts the seed again for each tool and
for TinyCC 0.9.26 (janneke's bootstrappable fork) with GNU Mes's C
library. Live-bootstrap's own step continues from that first TinyCC.

The first two compilers, `tcc-mes` and `tcc-boot0`, have this route's
own hashes. The other eight files in live-bootstrap's published
comparison match, including `tcc-boot1` and `/usr/bin/tcc` (`b9dce87d…`).
Live-bootstrap reaches them through M2-Planet and MesCC. This route
uses neither compiler.

```
builder-hex0 (live-bootstrap's kernel; its stage 1 is the one binary)
 └─ hex0  seed/000-seed.hex0       ->  /seed-forth          (854 bytes)
     └─ Forth library (forth/010-lib.fth, 020-cc-arena.fth)
         └─ C compiler in Forth (cc/030 to 119)
             ├─ kaem, sha256sum, ungz, untar, simple-patch, ... against M2libc
             └─ tcc 0.9.26 + Mes libc = /usr/bin/tcc-mes        (local pin)
                 └─ live-bootstrap's steps/tcc-0.9.26/pass1.kaem:
                    tcc-boot0          (local pin)
                    tcc-boot1, tcc     (live-bootstrap's published digests)
```

The [seed](seed/README.md#what-fits-in-one-kib) has 21 words and
64-bit cells. Its 854 bytes include the ELF headers. At `68d4fb5`
the kernel assembled a 1,020-byte Forth and a separate 632-byte
command runner. The smaller Forth starts directly, bringing the
programs the kernel assembles **from 1,652 bytes down to 854**.
The count excludes both kernel stages and the Forth and C sources.

Why it is built this way:

- What has to be trusted should be small enough to read.  To reach that
  tcc, the count at `591b2df` was 8,264 lines exclusive to this route,
  6,752 of its own (the seed, the Forth library, the compiler, the
  C shims under the two C libraries, the jobs and scripts) and 1,512
  of Mes libc, kaem and
  M2libc that MesCC's path does not compile.  What only the stage0-posix,
  M2-Planet, Mes and MesCC path to the same compiler reads is 42,057.
  Both counts leave out comments and blank lines, and the inputs the two
  routes share (tcc, the rest of Mes libc, M2libc, stage0's tool sources,
  kaem, builder-hex0).
- Agreement checks the bytes of particular outputs under fixed build
  conditions. The two paths share source, scripts and a target. They
  can agree on the same defect. See [the comparison](tinycc/README.md#the-junction-on-the-host)
  for the files and the limits of the evidence.
- Existing, small, published components are used where they exist:
  builder-hex0 as the kernel, Mes's and stage0's C libraries as sources,
  live-bootstrap's own step scripts.  Each one this route does not rewrite
  is code nobody has to review again for it.
- The seed, the Forth library and the compiler carry instruction comments
  beside their machine code. The `asm-check.py` checks in `tests/seed/`,
  `tests/forth/` and `tests/cc/` assemble those comments with GNU `as`.
  [The sector test](boot/test.py) also compares guest RAM with the
  output of a separate Forth model.

Most of this code was written with AI models under my direction;
HISTORY.md records how.  I am reviewing it chapter by chapter through the
book.

## What you trust

The table describes the default boot. With `--forth`, GNU `as` and
`ld` build the sector from [sector.s](boot/sector.s). Python reads
the pinned live-bootstrap archive to prepare the job. The 512 bytes
count the preassembled guest code. Three Forth files extending the
sector spell out [297 more instruction bytes](boot/README.md#check-the-boot).
The shared library and compiler contain further handwritten machine
code. The disk also carries the source for an [adapted kernel](boot/kernel.fth).
The BIOS, CPU, emulator and source inputs still matter. Both boots
check the same 31 build products. The remaining export, `/seed-forth`,
is the resident dictionary on the direct boot and the 854-byte ELF
on the default boot.

| What | Why it is there |
|---|---|
| builder-hex0's stage 1, 512 bytes, assembled from its hex0 source by `hex0-seed` on the host | the boot sector; it assembles builder-hex0's stage 2 from the hex0 text on the disk |
| builder-hex0's source, at live-bootstrap's pinned commit | the kernel everything runs on, and its built-in `hex0` |
| this repository's sources | the seed, the Forth, the C compiler, the C shims, the jobs and the build script |
| the archives in `tinycc/SOURCES` | tcc, Mes and live-bootstrap as released, sha256-pinned and checked again in the boot |
| `vendor/` sources (kaem, mescc-tools-extra, M2libc) | compiled in the boot; no binary from them is on the disk |
| QEMU, KVM and the CPU | run builder-hex0 |
| host `python3`, `bash`, `hex0-seed` | write the disk image, assemble stage 1, read the drive back and compare hashes.  They put no program but stage 1 on the disk |
| host `gcc -m32`, GNU `as`, `llvm-mc`, `strace`, `bwrap` | checks only: references to compare against and traces.  None of their output is used |

## The parts

Each directory has a README that says where to start.

| Directory | What is in it |
|---|---|
| [`boot/`](boot/README.md) | The Forth sector, its extensions, an assembler, the kernel, a model and guest checks |
| `seed/` | `000-seed.hex0`, the i386 Forth written directly as annotated hex0 for the default route; `SPEC.md`; `build.sh`, which assembles it on the host |
| `forth/` | `010-lib.fth`, the Forth library on the seed's 21 machine-code words; `020-cc-arena.fth`, the faster primitives and the compiler's arena; `layers.fth`, the compiler's load list; `CONTRACT.md`; `test-010-lib.fth`, the library's test |
| `cc/` | the C compiler in Forth, loaded in numeric order (`030-cc-io.fth` to `119-cc-runtime.fth`), and the tests of its first layers |
| `tinycc/` | what the seed is asked to build and how: the two build scripts, the jobs and drivers, the C shims, the boot's disk writer, the replay of live-bootstrap's step (`tinycc/README.md`) |
| `tests/` | `seed/`, `forth/`, `cc/` (gates, run-time corpus, encoder check), `tinycc/` (the junction on the host, the boots), `pins/`, `reference.py` (the seed's and the host primitives' expected values, computed again in Python), and `builder-hex0/`, a measurement of the kernel's behaviour that two boot checks borrow their disk writer from |
| `tools/` | `fetch-archives.py` |
| `vendor/` | stage0-posix and mescc-tools, as submodules |

The [literate book](https://github.com/delta9000/forth-bootstrap-book)
carries its own source pin. To check an edit to this tree, run
`FORTH_BOOTSTRAP=/absolute/path/to/forth-bootstrap ./check.sh` in the
matching book checkout. The published listings must reconstruct the
seed, library, load list, compiler layers and the jobs and drivers
used in the book byte for byte. See `seed/SPEC.md` and `forth/CONTRACT.md`
for the interfaces a replacement must preserve.

## Running it

For the direct Forth boot, follow [Reach TinyCC](boot/README.md#reach-tinycc).
It uses software emulation by default.

The default builder-hex0 suite uses x86-64 Linux with native i386 execution, Bash,
coreutils, Python 3, GNU `as` and `objcopy`, `strace`, `bwrap` and
`gcc -m32`. The boots default to `qemu-system-x86_64` with writable
`/dev/kvm`.

Start at the root of this checkout. If you came from the book, use its
`forth-bootstrap/` submodule so the chapters and the compiler have the
same revision.

```sh
git submodule update --init --recursive
python3 tools/fetch-archives.py    # four archives, 2.2 MB, sha256-pinned
./check-all.sh                     # fourteen checks, about two minutes
```

Without native i386 execution or KVM you can still check the seed and
replay the one boot. After the submodules and archives are in place,
install QEMU user and system emulation and allow 4 GiB for the guest.

```sh
I386_RUNNER=qemu-i386 tests/seed/test.sh
I386_RUNNER=qemu-i386 QEMU_ACCEL=tcg tests/tinycc/one-boot-check.sh
```

The first setting runs the i386 host programs under QEMU. The second
selects software emulation for the guest. Both are optional. These two
checks leave the native syscall traces and sandboxed host replay to
the full suite.

`check-all.sh`'s header lists the checks.  A fifteenth, step 11, runs
only when asked (`CHECK_STANDIN=1 ./check-all.sh`) and is otherwise
reported as SKIP: it compares the route's first tcc with a gcc `-m32`
build of the same program, and that gcc-built reference does not make the
same `tcc-boot0` on every run (about one in eight differs;
`tinycc/README.md`, "What does not reproduce").  The first tcc the seed
builds makes the pinned `tcc-boot0` every time, and steps 10 and 15 check
that.  The ones to start with:

```sh
seed/build.sh                       # seed-forth, 854 bytes
tinycc/build-first-tcc.sh           # the seed builds the tools and the first tcc on the host
tests/tinycc/junction-check.sh           # live-bootstrap's step from that tcc, in a sandbox
tests/tinycc/one-boot-check.sh      # the route: one boot of builder-hex0 from sources
```

A successful boot ends with the following check.

```
one-boot-check: 8 published digests, 23 local build pins, 1 route-specific Forth pin
one-boot-check: OK, 32 files; live-bootstrap's published tcc-0.9.26 reached on builder-hex0
  in one boot from sources with only stage 1 preassembled
```

## Reading order

- `seed/000-seed.hex0`: the seed's 21 machine-code words, one
  instruction per annotated line; `seed/SPEC.md` specifies it.
- `forth/010-lib.fth`, then `forth/020-cc-arena.fth`.
- `cc/` in load order (`forth/layers.fth`): I/O buffers,
  preprocessor, lexer, types, symbols, ELF header, code emission,
  expressions, declarations, statements, the typed declaration parser,
  functions and the program, initializers, the system-call primitive.
- `tinycc/README.md`, then `tinycc/one-boot-disk.py` for the order
  everything runs in.

## Experiments

This repository used to hold several routes at once, and the compiler had
a mode for each.  They are preserved at tag
`experiments-2026-11-21` (branch `experiments/all-routes`):

- an x86-64 seed (930 bytes) with its own library, and an x86-64 back end;
- K0 and K1, two small kernels that hosted the run under QEMU, and the
  hand-off from K0 to builder-hex0;
- the GCC route: seed-cc, an object-file target with the System V ABI, a
  linker and archiver, the chain from make and bash to the GCC 4.0.4
  fixed point, GCC 10.5.0 and a Linux kernel;
- the M2-Planet subset of the compiler and Stage A, which compared it
  with a gcc-built M2-Planet.

```sh
git checkout experiments-2026-11-21      # README.md there describes them
```

## History and credits

[HISTORY.md](HISTORY.md) tells how the project was built and where its
files came from.  [CREDITS.md](CREDITS.md) lists the upstream sources and
their licenses.  The repository's own files are under the MIT License.
