# From Forth to TinyCC

Our Forth compiler builds janneke's TinyCC fork
`tcc-0.9.26-1147-gee75a10c` and GNU Mes 0.28's C library into one
static i386 executable. In live-bootstrap's build, MesCC makes the
first compiler, `tcc-mes`. We put ours in its place and follow
live-bootstrap's commands to build the rest.

The default boot starts with builder-hex0's 512-byte stage 1.
Stage 2 and the Forth seed are hex0 text.

The [direct Forth boot](../boot/README.md#reach-tinycc) runs the same
compiler jobs. Run `./check-all.sh --forth` to start
a dictionary that stays in RAM across all fifteen jobs. The shell
reads from sector 257. The library is already loaded, so
`/boot/start.fth` contains just the kaem job. Both boots check the same
31 build products. The remaining export, `/seed-forth`, is a dictionary
snapshot here and the 854-byte ELF on the default boot described below.

Other routes this repository used to hold (an x86-64 seed, the kernels K0
and K1, the hand-off from K0 to builder-hex0, the GCC chain) are at tag
`experiments-2026-11-21`; the top-level README says how to get them.

## The first tcc

`tinycc/build-first-tcc.sh` writes `build-out/tinycc/tcc-first`,
975,624 bytes, sha256
`92d1143823045f9324c2d4b34c64dfc11bc994c958b92bfbd80a99de371e4d2d`.  The
pin is in `tests/pins/tinycc.sha256`.  The boot builds the same bytes as
`/usr/bin/tcc-mes`.

One run of the seed compiles it:

    seed-forth forth/010-lib.fth tinycc/jobs/tcc-first.fth \
        OUT SOURCE INCLUDE INCLUDE-LINUX

The job (`jobs/tcc-first.fth`) loads the compiler
(`forth/layers.fth`), takes its four paths from the command line and
loads the driver, `tcc-compile.fth`.  The compiler writes a complete
static ELF directly: no object files, assembler or linker.  The compiled
program has ILP32 types, float and double as 8-byte bit patterns with no
arithmetic, and a private calling convention with every argument in an
8-byte stack slot (`cc/README.md`).

The source it compiles:
- the fork from live-bootstrap's tarball, with what `pass1.kaem` does to it
  before MesCC runs: two `tcctools.c` simple-patches and an empty
  `config.h`;
- no patch of ours;
- Mes 0.28's libc in the same translation unit: `mes-libc.c` includes the
  files live-bootstrap's `pass1.kaem` compiles into tcc-mes's `libc.a`
  (its `unified-libc.c` list), in that order, without seven.  Four are
  inline assembly (`syscall.c`, `_exit.c`, `_write.c`, `setjmp.c`); two
  are the double conversions under `strtod`, `atof` and printf's `%f`
  (`mes/abtod.c`, `mes/dtoab.c`), and `math/ceil.c` is double arithmetic
  that nothing calls.  As `steps/mes-0.28` does on x86, `include/arch/`
  gets copies of `include/linux/x86`'s three headers, and
  `include/mes/config.h` is empty.  `__SIZEOF_LONG_LONG__` stays
  undefined, as MesCC leaves it, so Mes's `struct stat` is the old i386
  one the kernel fills;
- `mes-libc-native.c`, ours, first in the unit: the system-call layer
  (`__sys_call*`, `_sys_call*` with Mes's errno handling, `_exit`,
  `_write`) on `__native_syscall`, the one primitive
  `cc/119-cc-runtime.fth` emits; a `setjmp` that returns 0 and a `longjmp`
  that exits 125 (tcc only longjmps after printing an error); `abtod` and
  `dtoab` that exit 125 rather than return wrong bits; and crt1's work, a
  `main` that sets `environ` and stdio as `__init_io` does before calling
  the program's, renamed.  It replaces Mes's `jmp_buf`, an array of one
  struct, which the compiler cannot pass as an argument, and Mes's
  `stdarg.h`, because every argument is in an 8-byte slot while a pointer
  is 4 bytes.  It passes to the kernel only the calls builder-hex0 has
  (exit, fork, read, write, open, close, waitpid, execve, chdir, lseek,
  access, mkdir, brk, getcwd); any other gets builder-hex0's answer, 0,
  without a system call.  tcc makes three such calls: `unlink` before it
  writes an output file, and `stat` and `unlink` in Mes's `remove`, after
  `tcc -ar` has copied its temporary file.  So on Linux, as on
  builder-hex0, the first tcc leaves `libc.a.tmp`, `libtcc1.a.tmp` and
  `libgetopt.a.tmp` behind;
- tcc-mes's defines for x86 (`direct-input.c`), so the compiler looks
  for headers and libraries where tcc-mes does;
- the entry stub the compiler emits (`cc/117-cc-native-program.fth`)
  raises the break to the end of the bss if it is below it, and zeroes
  1 MiB of stack below esp.  The junction passes with `ulimit -s 48`, so
  the first tcc uses under 48 KiB of stack.

## Source preparation

`tinycc/build-tools.sh` (run by `build-first-tcc.sh`) builds the
programs that check, unpack and patch the sources, and kaem, with no host
compiler.  The seed compiles each as it compiles the first tcc, against
stage0-posix's M2libc (`vendor/stage0-posix/M2libc`, in the repository),
with the job `jobs/tool.fth` and the driver `tool-compile.fth`:

| program | source |
|---|---|
| `sha256sum` `catm` `mkdir` `cp` `chmod` `rm` `match` | stage0-posix `mescc-tools-extra`, unchanged |
| `ungz` | `mescc-tools-extra`, with `tools/ungz-unsigned-bytes` |
| `untar` | `mescc-tools-extra`, with `tools/untar-ustar-prefix` |
| `simple-patch` | live-bootstrap `steps/simple-patch-1.0/src`, unchanged |
| `checksum-transcriber` | live-bootstrap `steps/checksum-transcriber-1.0/src`, unchanged |
| `kaem` | `vendor/mescc-tools/Kaem`, its three files, unchanged |

They are in `build-out/tinycc/bin/` and `build-out/tinycc/kaem`
(99,008 bytes), and their sha256 are pinned in `tests/pins/tinycc.sha256`.
The script also builds `build-out/tinycc/bin-boot/`, `ungz` and
`untar` from the sources as published, which are used once.

M2libc is compiled in its own M2 mode, as M2-Mesoplanet builds these
tools for stage0-posix: `__M2__` makes its headers include its `.c`
files, so each tool is one translation unit.  `m2libc-native.c`,
ours, goes ahead of the tool's source and stands in for what M2-Planet
and M2libc's M1 assembly provide:
- `x86/linux/unistd.c`, `fcntl.c` and `sys/stat.c`: it defines their
  include guards, their constants, and in C the thirteen system calls the
  tools reach, each on `__native_syscall`, plus `getcwd` and `_exit`;
- `libc-full.M1`'s `_start` and `exit`: a `main` that sets `_envp` and
  calls `__init_malloc` and `__init_io` before the tool's `main` (renamed),
  and an `exit` that flushes through `__kill_io`;
- M2-Planet's built-in types (`SCM`, `FUNCTION`, the fixed-width
  integers), and `va_list` for eight-byte stack slots in place of the
  `__va_*` builtins M2libc's `stdarg.h` names;
- `stdlib.c` and `string.c` both define `memset`, which M2-Planet accepts
  and this compiler does not (error 211); `stdlib.c`'s, called only by its
  `calloc`, is renamed.

kaem starts each command with `fork`, `execve` and `waitpid`;
`m2libc-kaem.c` has those three, with an `execve` that asks `access`
first, and goes ahead of kaem's files only.  kaem reads exit statuses on
builder-hex0 as on Linux: builder-hex0 stores the code unmasked and kaem
takes bits 8 to 15, which are the low 8 bits Linux keeps (300 is 44 on
both, 256 is 0 on both).

The driver writes each program with mode 0755, so nothing needs `chmod`
before `chmod` is built.

The two changes of ours are simple-patch before/after pairs:
- `ungz-unsigned-bytes`: `stored()` reads a stored block's length bytes as
  plain `char` and compares them with `~len & 0xff`.  Where plain `char`
  is signed, a byte of 0x80 or more fails ("puff() failed with return
  code -2").  `bits()` already masks with `0xFF`; the patch masks these
  four reads the same way.  The three archives of this route have no such
  block (stock ungz gives the same tars).
- `untar-ustar-prefix`: untar reads only the 100-byte name field.  GitHub's
  archive of live-bootstrap stores 200 long paths as ustar prefix plus
  name, among them `steps/tcc-0.9.26/simple-patches/*`.  Stock untar writes
  those to the bare name in the current directory, and tcc-0.9.27's files
  of the same names then overwrite them.  The patch joins prefix and name.

simple-patch is in the live-bootstrap archive, so stock ungz and untar
unpack that archive first; its `simple-patch.c` path fits the name field.
The patched tools then unpack it again into `build-out/tinycc/lb/`.

Host and guest build the same programs in the same order. In the boot
`build-kaem.fth` names the files for kaem. The rest of the commands
are in `/kaem.run`. Host
programs left in the two build scripts: bash runs them; `rm -rf` and
`mkdir -p` clear and make build-out directories; `wc`, `sha256sum`, `sed`
and `cut` print the size and compare the programs with their pins.  None
of them reads or writes a source file.  `tools/fetch-archives.py`
(python3) downloads the archives.

## The junction, on the host

`tests/tinycc/junction-check.sh` sets up a bwrap root laid out as
live-bootstrap's.  It runs their kaem text: the mes-0.28 header install,
then `steps/tcc-0.9.26/pass1.kaem` with the two MesCC commands replaced by
copying the first tcc to `tcc-mes` (`tinycc/lb-replay.sh`).  It then
compares the result with their `tcc-0.9.26.x86.checksums`:

| file | live-bootstrap (MesCC) | this route |
|---|---|---|
| `/usr/bin/tcc-mes` | `2b15c85f…` | `92d11438…` (pinned) |
| `/usr/bin/tcc-boot0` | `ea464b2f…` | `c1696e57…` (pinned) |
| `/usr/bin/tcc-boot1` | `d9116def…` | same |
| `/usr/bin/tcc` | `b9dce87d…` | same |
| `/usr/lib/mes/libc.a` | `a6172e52…` | same |
| `/usr/lib/mes/libgetopt.a` | `12c07ae1…` | same |
| `/usr/lib/mes/crt1.o` | `76d280e0…` | same |
| `/usr/lib/mes/crti.o` | `09d4f982…` | same |
| `/usr/lib/mes/crtn.o` | `461ca149…` | same |
| `/usr/lib/mes/tcc/libtcc1.a` | `136f97c3…` | same |

The first two rows have separate pins. The following eight compare
against live-bootstrap's published checksums. The replay holds flags,
working directories and paths fixed. Agreement on those files leaves
the correctness of the shared sources and the compiler's behaviour on
other inputs open.

**Limits of the host replay**
- Every program runs on the host's Linux kernel through its 32-bit
  support.  The one boot below runs them on builder-hex0.
- Host bash stands in for kaem.  The other commands of the kaem text are
  the programs live-bootstrap uses, built by the seed against M2libc
  (above); two of them carry a patch of ours.
- MesCC itself was not run.  Its column above is live-bootstrap's
  published file.

`tests/tinycc/junction-check.sh FIRST_TCC` runs the same replay from
another first compiler.  It expects that compiler to be configured like
tcc-mes: a first tcc built with the boot stages' full feature set
(`HAVE_FLOAT`, `HAVE_BITFIELD`, `HAVE_LONG_LONG`) gives tcc-boot1
`b9dce87d…` already, so the boot1 line does not match although `tcc` and
the libraries do.

The checks around it (`./check-all.sh` steps 08 to 12):
- `tests/tinycc/syscall-check.sh`: under `strace -f`, the first tcc
  and the tools make only builder-hex0's calls (rm's `unlink`, chmod's
  `chmod` and untar's `symlink` apart), never lower the break, never
  write past the end of a file and only grow the newest file.
- `tests/tinycc/standin-check.sh`: gcc `-m32` compiles the same unit
  with Mes's own i386 assembly files; every file the two first compilers
  write in the replay (the crt files, `unified-libc.o`, `libc.a`,
  `libtcc1`, getopt and tcc-boot0) has the same bytes.  The stand-in is
  not deterministic (see "What does not reproduce"), so `check-all.sh`
  runs this step only with `CHECK_STANDIN=1`.
- `tests/tinycc/seed-check.sh`: the two build scripts with every
  seed run under strace: only `brk`, `open`, `read`, `write`, `close` and
  `exit`, and the pinned bytes.
- `tests/tinycc/kaem-check.sh`: kaem's own eighteen test scripts on
  Linux; a status of 1 stops a script; a missing command is refused by
  `access` with no `execve`.
- `tests/cc/run-corpus.sh`: small C programs compiled by the Forth
  compiler and by gcc `-m32` print the same lines.  They cover what the
  pins cannot see: the high halves of `long long` values.
- `tests/cc/gates/run-gates.sh`: programs that must compile and exit with
  a given status, and programs the compiler must refuse with a given
  error code and line.

## Two ways to boot

By default `tests/tinycc/one-boot-check.sh` (`./check-all.sh` step 15) goes
from the Forth seed to live-bootstrap's tcc-0.9.26 on builder-hex0 in
one QEMU boot. The host assembles the 512-byte stage 1.
Stage 1 assembles the kernel, which in turn assembles the seed.
With `--forth`, the first sector runs Forth directly. See
[the boot contract](../forth/CONTRACT.md) for how both routes
start the same jobs.

Set `QEMU_ACCEL=tcg` for software emulation. This allows up to an hour
for the guest, compared with ten minutes under KVM. For the default boot,
`I386_RUNNER=qemu-i386` runs the i386 programs that prepare the disk
on hosts without native IA32 support. Both settings leave the disk
format, guest commands and digest comparisons unchanged.

**The disk.** The default disk begins with builder-hex0's stage 1,
its stage-2 hex0 source and zeros up to sector 175. From there
the shell reads 109 `src` records (35 directories and 74 files), then
three commands. With `--forth`, 107 records (34 directories and 73
files) begin at sector 257, followed by two commands. The direct boot
omits `/seed`, `/seed/000-seed.hex0` and the command that assembles it.

The [disk writer](one-boot-disk.py) names each vendor input explicitly.
Only 37 C sources and headers are copied from `vendor/`, so a local
build there adds nothing to the disk. The generated `one-boot.list`
lists every directory, file and startup command in order. On the
default boot the files include

- `seed/000-seed.hex0`, the only program the kernel assembles
- `/boot/start.fth`, the library followed by `tinycc/jobs/build-kaem.fth`
- The other Forth sources, including the load list, compiler layers,
  drivers and jobs for the tools and TinyCC
- M2libc, kaem, the tool sources and patches, the system call layers,
  `direct-input.c`, `mes-libc.c`, `mes-libc-native.c` and `hex0-export.c`
- The three archives in `tinycc/SOURCES` and their checksums under
  `/external`
- `/kaem.run`, the script for the rest of the build

The default boot runs all three commands. The direct boot runs the last two.

    hex0 /seed/000-seed.hex0 /seed-forth
    /seed-forth /boot/start.fth
    /x86/bin/kaem --verbose

**The boot**

1. On the default boot the built-in `hex0` assembles the seed.
   The shell can pass Forth only one argument, so the disk writer
   joins the library and the first job with a newline. On the direct
   boot the library is already in memory. Both run the same first
   job. It uses the same C sources and `tinycc/tool-compile.fth`
   driver as `tinycc/build-tools.sh` on the host.
2. The shell starts the resulting `/x86/bin/kaem` in `/`. It reads
   `kaem.run` in strict mode by default. Now commands can have more
   arguments. On subsequent calls to Forth the library reads the job named
   by argument 2. If it returns, `boot-only` exits before the first job
   could run again.
3. **Build the tools.** `/kaem.run` sets variables from `steps/env`
   and `seed.kaem`. All fourteen remaining Forth jobs run before the
   first `cd`. Their paths are relative to `/` and the kernel cannot
   change back to it. Forth builds seven tools and the original
   `ungz` and `untar` from sources on disk. After `sha256sum -c`
   checks the three archives, that pair unpacks live-bootstrap.
   Forth builds `simple-patch` from the archive. With it we patch
   the two unpackers, rebuild them and unpack live-bootstrap again.
   The last tool Forth builds is `checksum-transcriber`.
4. **Build the first TinyCC.** The tools prepare the sources in `/`
   using the commands from [the host build](build-first-tcc.sh).
   The last Forth job writes `/usr/bin/tcc-mes`.
5. **Let TinyCC take over.** The [disk writer](one-boot-disk.py)
   takes the unpacking and header installation commands from
   `steps/mes-0.28/pass1.kaem`. It takes `# Vars` through the line
   before `# Checksums` from `steps/tcc-0.9.26/pass1.kaem`, skipping
   the two MesCC commands and the installation of their `tcc-mes`.
   TinyCC's `-g` records the working directory, so we need the same
   paths as live-bootstrap. The kernel cannot rename a directory.
   The script unpacks Mes and TinyCC again at those paths.
6. **Save the results.** Just before `# Install`, we save six files
   made by `tcc-mes` in `/first`. Later stages overwrite the originals.
   We also use `tcc-mes -static` to build `hex0-export`. After
   `tcc-boot0`, `tcc-boot1` and `tcc-boot2` finish their work,
   `hex0-export` writes the 32 files below to `/dev/hda`.

**Checking the result.** The host checks the console for the startup
commands, a tool build under kaem and four successful archive checks
(the three inputs, then TinyCC again). The shell can print
`Build finished.` even after a failed command.

The guest writes its exports over the front of the disk. Starting at
sector 0, `tinycc/hex0-records.py` with `--strict export.list` requires
exactly one nonempty record per listed path, in order, followed by
`end\n`. Old disk bytes may remain after that marker. The host checks
eight hashes against live-bootstrap and 23 against `tests/pins/tinycc.sha256`.
Only `/seed-forth` differs between boots. The table shows the default
boot. With `--forth`, that file must match the `resident.bin` pin
in `boot/pins.sha256`. The host also follows the dictionary links to
check that `runs` holds 15.

| file | expected | the boot |
|---|---|---|
| `/seed-forth` | `2f8da5ad…` (`tests/pins/seed.sha256`, also checked on the host assembly) | same |
| `/x86/bin/kaem` | `d87baff1…` (pinned: the seed's build on Linux) | same |
| `/x86/bin/` the eleven tools, `/boot/ungz`, `/boot/untar` | pinned: the seed's builds on Linux | same |
| `/usr/bin/tcc-mes` | `92d11438…` (pinned; MesCC's is `2b15c85f…`) | same |
| `/usr/bin/tcc-boot0` | `c1696e57…` (pinned; MesCC's is `ea464b2f…`) | same |
| `/usr/bin/tcc-boot1` | `d9116def…` (live-bootstrap) | same |
| `/usr/bin/tcc` | `b9dce87d…` (live-bootstrap) | same |
| `/usr/lib/mes/libc.a` | `a6172e52…` (live-bootstrap) | same |
| `/usr/lib/mes/libgetopt.a`, `crt1.o`, `crti.o`, `crtn.o`, `tcc/libtcc1.a` | live-bootstrap's | same |
| `/first/libc.a` | `84d12efe…` (pinned, `tinycc/first`) | same |
| `/first/crt1.o`, `crti.o`, `crtn.o`, `libtcc1.a`, `libgetopt.a` | pinned, `tinycc/first` | same |
| `/usr/bin/hex0-export` | `498dea62…` (pinned, `tinycc/first`) | same |

**What matches.** Both boots produce the same 31 build products.
For fifteen of them, we can also compare the Forth compiler's
output on Linux. The default boot gives us one more comparison.
The kernel's `hex0` and the host's `hex0-seed` assemble identical
copies of the seed.

**What the host still does.** On both routes the host checks the three
archives against `tinycc/SOURCES`, prepares `/kaem.run` with Python,
writes the disk, runs QEMU and checks the results. On the default route
the tools built by `tinycc/build-tools.sh` unpack live-bootstrap and
builder-hex0. The host runs hex0-seed for stage 1 and the reference seed.
With `--forth`, GNU `as` and `ld` build the pinned Forth sector. Python
reads the scripts and published checksums directly from live-bootstrap's
archive. This route needs neither a host seed nor the builder-hex0 archive.
The Forth text after the sector includes explicit instruction bytes
for the words that extend it and an adapted kernel written in Forth.

**What it does not show.**
- No program in the boot has more than 0x20000 bytes of bss (the first
  tcc has 80,592), so builder-hex0 starts each with its break above the
  bss and the entry stub's brk is never made.  The seed's own break is
  raised by the seed.
- The shell proceeds after the seed exits, even if compilation failed.
  Trying to start a missing `/x86/bin/kaem` can stop the machine. The
  check times out in that case. Once kaem runs, its own guard handles
  missing programs (`tests/tinycc/kaem-boot-check.sh`).
- The host and its tools, the BIOS, the emulator and the source inputs
  remain trusted. Matching outputs cannot rule out a defect shared by
  both builds.

## The seed and the Forth under the compiler

Two documents specify what runs on builder-hex0 below the C compiler:

- `seed/SPEC.md`: the seed, an i386 Forth with 64-bit cells that
  builder-hex0's built-in `hex0` assembles in the boot.  It takes its
  Forth source by file name, because descriptor 0 there is the disk
  stream. The assembled seed is 854 bytes including its ELF headers.
  `tests/seed/asm-check.py` compares it with the output of GNU as and
  llvm-mc on its comments. The other checks are
  `tests/seed/test.sh` (the 83 cases of SPEC 13.1, and all of them
  again under strace), and `tests/seed/boot-check.sh` (builder-hex0
  assembles the source in a boot, the seed runs a Forth file there, and
  the binary it built equals the host's).
- `forth/CONTRACT.md`: what is laid down on top of it: the machine
  code the Forth library and `020-cc-arena.fth` lay for the Forth system
  itself (as opposed to `cc/090-cc-emit.fth`, which is the code of the
  compiled C program), `include`, allocation by `brk`, the boot's disk
  and scripts, and kaem built by the seed.

On the host each compile starts with `seed-forth forth/010-lib.fth JOB [ARG ...]`.

Checks: `tests/forth/asm-check.py` (the 94 byte lines of
`forth/` equal GNU as and llvm-mc on their comments),
`tests/forth/high-halves-check.sh` (153 cases on cells whose two
halves both matter, each primitive interpreted and compiled in place),
`tests/forth/host-words-check.sh` (`include` and `brk-alloc` where no
compile takes them), and `tests/tinycc/kaem-boot-check.sh` (on
builder-hex0, kaem under kaem runs commands that exit 0, stops on a
status of 1, reports an exit of 300 as 44, and a missing command leaves
the machine running).

## What does not reproduce

- tcc-boot0 is `c1696e57…`, as a gcc `-m32` build of the same first tcc
  gives (when it gives one answer; next item).  MesCC's tcc-mes gives
  `ea464b2f…`.
- The gcc `-m32` stand-in of `tests/tinycc/standin-check.sh` does
  not always make that tcc-boot0, so the check fails about one run in
  eight.  Compiling tcc-boot0 1,000 times in the replay's root, the
  stand-in made `c1696e57…` 869 times and `9cb082b3…`, 356 bytes longer,
  131 times; the i386 first tcc made `c1696e57…` 1,000 times.  The two
  files differ in `unary`, where the longer one computes three
  floating-point constant expressions at run time that the other has
  folded.  The outcome follows the stand-in's stack address: with
  `setarch -R` (stack at `0xffff…`) it made `9cb082b3…` 100 times of 100,
  with `setarch -R -3` (stack below `0xc0000000`) `c1696e57…` 100 times of
  100; the i386 first tcc made `c1696e57…` 200 times of 200 under
  `setarch -R`.  Not found: which value the stand-in reads before
  writing it.  A stack address of `0xfff00000` or more read as the high
  half of a double is not finite, which tcc's folder checks, and one
  eighth of an 8 MiB range of stack addresses lies there; that reading
  fits the numbers but was not traced.
- tcc-mes is a different program by design: tcc with Mes's libc compiled
  by the Forth compiler, not by MesCC.  A libc's float parsing could reach
  tcc-boot0 through float literals, but this tcc, like MesCC's tcc-mes, is
  built without `HAVE_FLOAT`, so `tccpp.c` compiles out its `strtod` and
  `strtold` calls; `strtof` (an `F` suffix) traps, and the replay runs to
  the end, so no trap is reached.

## Inputs

`tinycc/SOURCES` pins three archives under `build-out/tinycc-inputs/`.  It
has no comments, because the seed-built `sha256sum --check` reads it as it
is:
- `tcc-0.9.26.tar.gz`: janneke's `tcc-0.9.26-1147-gee75a10c`, with the
  name, URL and sha256 of live-bootstrap's `steps/tcc-0.9.26/sources`;
- `mes-0.28.tar.gz`: GNU Mes 0.28, as `steps/mes-0.28/sources` pins it.
  Its headers and libc source are the libc compiled into the first tcc,
  and what the junction compiles;
- live-bootstrap at `a49273cb`: the simple-patches, simple-patch and
  checksum-transcriber, and the kaem text and checksums of the junction.

The default boot also needs builder-hex0 at `a2781242`, live-bootstrap's
submodule commit. The host verifies that fourth archive with the
seed-built `sha256sum` and `tinycc/builder-hex0.SOURCES`. Its checksum
is separate because the guest checks every archive in `tinycc/SOURCES`
and the disk omits the builder-hex0 archive.

GitHub generates the live-bootstrap and builder-hex0 archives from the
commit and does not promise their bytes stay the same.  If one changes,
the commit in its name is the identity of the source: compare `git
archive` of that commit with the new archive's contents before moving its
pin.

`python3 tools/fetch-archives.py` downloads all four.
