# Appendix. Starting from builder-hex0

The [Forth sector](boot/README.md) starts the default build. This
appendix keeps an earlier starting point so you can compare the
results. The two boots run the same fifteen Forth jobs and check
the same 31 build products. Only the `/seed-forth` export differs.

| Step | Direct Forth boot | Comparison boot |
|---|---|---|
| Build the kernel | Forth assembles an [adapted kernel](boot/kernel.fth) | builder-hex0 assembles its second stage from hex0 text |
| Start Forth for a job | The kernel jumps back into the resident dictionary | The kernel runs an [854-byte executable](seed/README.md) it assembled from hex0 |
| Read `/boot/start.fth` | The library is already present, so the file holds just the kaem job | The file starts with the library, then the same job |
| Export `/seed-forth` | A snapshot of the resident dictionary | The 854-byte executable |

The comparison shell runs all three commands below. The direct boot
uses only the last two.

```text
hex0 /seed/000-seed.hex0 /seed-forth
/seed-forth /boot/start.fth
/x86/bin/kaem --verbose
```

The comparison disk begins with builder-hex0's stage 1, its stage-2
source and padding. Starting at sector 175, the shell reads 109
`src` records (35 directories and 74 files) and the three commands.
The extra directory and file are `/seed` and `/seed/000-seed.hex0`.
The guest assembles the latter into an ELF executable. Both that
export and a host assembly must match the [seed pin](tests/pins/seed.sha256).

The host runs `hex0-seed` to assemble the first sector and the reference
copy of the i386 Forth seed. That Forth builds the tools that unpack
the kernel and live-bootstrap sources on the host. The host checks
the extra [kernel archive](tinycc/builder-hex0.SOURCES) separately.
It never puts that archive on the disk.

## Run the comparison

Use x86-64 Linux with native i386 execution, Bash, coreutils, Python 3,
curl, GNU binutils, `strace`, `bwrap` and `gcc -m32`. The comparison boot
tests use `qemu-system-x86_64` with writable `/dev/kvm`. From the
repository root, run

```sh
git submodule update --init --recursive
python3 tools/fetch-archives.py --hex0
./check-all.sh --hex0
```

On a fully equipped host, expect `14 OK, 1 SKIP, 0 FAIL`. The
[script](tests/builder-hex0/check-all.sh) lists what each test needs. Check every
skip. Step 11 runs only with `CHECK_STANDIN=1`. It uses a GCC-built
reference that has produced two different versions of `tcc-boot0`.
Steps 10 and 15 check the Forth route's build against its local pin.

Without native i386 execution or KVM, you can still test the seed
and boot the comparison disk. After fetching the sources, install
QEMU user and system emulation and allow 4 GiB for the guest.

```sh
I386_RUNNER=qemu-i386 tests/seed/test.sh
I386_RUNNER=qemu-i386 QEMU_ACCEL=tcg tests/tinycc/one-boot-check.sh --hex0
```

The first setting runs i386 host programs under QEMU. The second
selects software emulation for the guest. Look for
`one-boot-check: OK, 32 files`. These two commands leave the syscall
traces and sandboxed host replay to the full suite.

The comparison boot writes to `build-out/tinycc/one-boot/`. The
[seed specification](seed/SPEC.md) covers the executable and its tests.
Read the [kernel measurements](tests/builder-hex0/README.md) for the
original system calls and their limits. The [host replay](tinycc/README.md#the-junction-on-the-host)
uses Linux to compare intermediate files and system calls.

## Linux checks

`./test.sh --hex0` runs the [library test](forth/test-010-lib.fth) and
the compiler layer tests with the i386 seed. Each invocation reads the
library before its job.

```sh
./seed-forth forth/010-lib.fth JOB [ARG ...]
```

The [contract](forth/CONTRACT.md#9-acceptance) maps the checks to their
numbered steps. They cover both halves of 64-bit cells, nested input
files, the system calls made during compilation, kaem's handling of
exit codes and a replay of live-bootstrap's build under Linux.
The [TinyCC guide](tinycc/README.md#what-does-not-reproduce) describes
the limits of the GCC comparison.

GitHub generates the kernel archive from commit `a2781242`. If its bytes
change, compare its contents with `git archive` of the pinned commit
before updating the digest.
