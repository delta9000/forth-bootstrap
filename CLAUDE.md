# CLAUDE.md

Briefing for Claude Code sessions on forth-bootstrap.

## What this is

The default boot starts a Forth dictionary in the BIOS sector, loads
the library once and resumes the resident Forth for each job. Forth
assembles the kernel and builds kaem, the tools and the first TinyCC
from C. TinyCC builds its successors. See `README.md` for the commands,
`boot/README.md` for the disk layout and dictionary checks, and
`APPENDIX.md` for the earlier builder-hex0 comparison.

Everything else the repository once held (an x86-64 seed and back end,
the kernels K0 and K1, the GCC chain, the M2-Planet subset) is at tag
`experiments-2026-11-21`, branch `experiments/all-routes`.  A comparison
with those files belongs in a sentence that names the tag.

## Oracles

Run `./check-all.sh` before committing. It checks the disk and export
formats, instruction bytes, the boot sequence and the exercises, then
boots through TinyCC and checks all 32 files. Run `./test.sh` for the
exercises, library and early compiler layers alone. Both use QEMU.

`./check-all.sh --hex0` runs the fifteen numbered comparison steps in
`tests/builder-hex0/check-all.sh`. Step 11 runs only with
`CHECK_STANDIN=1`. The GCC stand-in can produce two versions of
`tcc-boot0`.

- `boot/pins.sha256` checks the sector, kernel and resident dictionary
  at export time. The dictionary snapshot also records the job count.
- `tests/pins/tinycc.sha256`: the first tcc (`92d11438…`), kaem, the
  tools and what the boot builds first.  A refactor of `cc/`, `forth/` or
  `tinycc/` leaves every hash as it is; a hash that moves is a changed
  compiler, and the commit that means it updates the line and says why.
- The standalone Linux seed: the bytes of `seed/000-seed.hex0` are frozen (`seed-forth`
  is `2f8da5ad…`).  Its comments change only to keep a path or a
  reference true; `seed/build.sh` strips them, so the image cannot move.
- The gates: `tests/cc/gates/run-gates.sh`, 130 cases.  A die gate pins
  an error code and a line; a refusal is removed only with its gate and a
  reason.
- The junction and the comparison boot (steps 10 and 15): live-bootstrap's
  published `tcc-boot1`, `tcc` and libraries, byte for byte.

After renaming anything a script writes under `build-out/`, run the
checks from a `build-out/` that holds only the three archives in
`tinycc/SOURCES`, so nothing passes on a stale file.

## Invariants

- The literate book is a separate project (forth-bootstrap-book) whose
  `file=` blocks quote boot sources, `forth/*.fth` and `cc/*.fth`
  byte for byte, and whose checks run against a checkout of this
  repository.  A change to those files, or to their paths, means a
  matching change there; say which files changed when you report.
- Every byte of machine code written by hand carries its instruction as
  a comment, and an assembler check compares the two:
  `boot/asm_check.py`, `tests/seed/asm-check.py`, `tests/forth/asm-check.py`,
  `tests/cc/asm-check.py`.  Change bytes and comment together.
- The compiler's input is fixed (tcc, Mes libc, M2libc, kaem, the tools,
  all pinned), so it is as small as that input allows: prefer deleting to
  adding, and add a refusal only for input the route can meet.
  `cc/README.md` lists the invalid programs it accepts.
- The boot reads repository sources at their own paths under `/` except
  for `/boot/start.fth`. It holds the first job alone on the direct boot.
  The comparison boot prepends the library and a newline.
  A file a seed run reads has to be on the disk
  (`tinycc/one-boot-disk.py`), and the run may make only the system
  calls builder-hex0 answers (`tests/tinycc/seed-check.sh` checks the
  calls on the host).
- The code is read by auditors: conventional, readable Forth; names say
  what a word does on i386 (`cc/090-cc-emit.fth`'s header has the
  register-pair convention).
- AI use is disclosed plainly, once: the README and PR descriptions say
  that most of the code was written with AI models under the owner's
  direction, and HISTORY.md records how.  Commits and files carry no
  Co-Authored-By trailers, session links or "generated with" lines.

## Style

Prose in the docs and commit messages is plain and specific: say what a
thing does and what was measured, with the numbers.  Name files by their
repository paths.  One logical change per commit, and the message says
why.
