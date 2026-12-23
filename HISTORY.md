# History

forth-bootstrap is route D of [seed-forth](https://github.com/delta9000/seed-forth),
taken from commit 0dd2b88 (branch qemu-final, PR #18).  seed-forth grew a
1,772-byte hex0 Forth and a C compiler in Forth, then several routes from
them, all built by Ben Sandbrook with AI models (see
[below](#how-seed-forth-was-built-models-and-strategies)).  Route D is the one that reaches
Linux with no other compiler at all: seed-cc, plumbing tools built by it,
GCC 4.0.4 to a stage 2 = 3 = 4 fixed point, the late tools, gcc64's climb
to GCC 10.5.0, and Linux 7.2.8 under K1.  seed-forth recorded its full run
under K1 on 2026-10-07 (78 minutes, `JOBS=2 K1_MEM=24G`): stage D at its
fixed point (54 files, 0 differ) and a 1,278,976-byte bzImage, sha256
`881e96ad05da8e18...`, identical to the TinyCC route's.  This
repository's own run (2026-10-08, `results/k1-2026-10-08/` at tag
`experiments-2026-11-21`) reproduced it:
the same bzImage, the same 31 gcc64 pins, the same stage D report and the
same hashes for all 159 late-tool programs.  K1 differs from seed-forth's
(`7621950c...`) by the `cld` its exception entry now starts with; seed-cc
and seed-ar differ because they name this repository's paths.  Everything
else stayed in seed-forth with its results:

- **The TinyCC route.**  seed Forth compiles TinyCC 0.9.27 directly
  (an 870,752-byte intermediate compiler), and tcc-boot2 = tcc-boot3
  (305,496 bytes, sha256 `514bc4d3...`, the same as through pnut); under K0 and K1 the "ladder" goes on to GCC 10.5.0 and
  Linux, which passed under QEMU/KVM on 2026-10-07 (about 1h15m, with the
  DF fix of seed-forth 7c1c422).
- **pnut** (`vendor/pnut`, `tests/pnut/`): seed Forth builds pnut
  unmodified for i386 and amd64 and pnut self-hosts.
- **gcc64 on to GCC 15.2.0**: stages 0-5 (TinyCC, musl, binutils, gcc-A by
  tcc) and 11-12 (GCC 15.2.0's own three-stage bootstrap, stage2 = stage3;
  about 1.5 hours), with artifact pins in seed-forth's `gcc64/HASHES`.
- **bootstrap.sh and handoff.sh**: hex0-seed to a self-hosted M2-Planet
  (v2 = v3) in about 30 seconds, and stage0-posix's own amd64 and x86
  recipes fed by the Forth route, reproducing all 19 `amd64.answers` and
  all 19 `x86.answers` binaries.
- The Python stage drivers for the GCC chain (`gcc-direct/*.py`), which
  the shell stages here (`chain/gcc-direct/*.sh`, "the bash port of
  ...py") replaced, and seed-forth's design notes (`DIRECT-GCC.md`,
  `REPRODUCIBLE.md`, `HOST-TOOLS.md`).

seed-forth's literate book, which teaches the seed, the Forth and the C
compiler chapter by chapter, is not in this repository either: it is a
separate project, forth-bootstrap-book, rewritten in four parts.
Its `file=` blocks quote this repository's `seed/`, `forth/` and `cc/`
sources byte for byte, and its checks run against a checkout of this
repository.

The rest of the repository describes only itself; seed-forth's scripts,
tests and earlier runs are mentioned here and nowhere else.

## How seed-forth was built: models and strategies

*Formerly `AI_STRATEGIES.md` in seed-forth and in this repository, kept as written apart from notes marking what stayed in seed-forth: it describes how seed-forth was built, so its file names (`bootstrap.sh`, `verify.sh`, `REPRODUCIBLE.md`, the book and its tools) are seed-forth's.*

Notes on how the hex0 → seed-forth → Forth C compiler → M2-Planet self-host chain got built, and which AI tools mattered.

Written by Claude Sonnet 4.6 from chat transcripts, git history, and log files. Ben Sandbrook guided the reconstruction and corrected what the model got wrong. Everything below is the AI's account of what the human actually did.

### Models that left commits

| Model | Harness | Where it showed up |
|-------|---------|--------------------|
| Claude Opus 4.7 (1M ctx) | Claude Code | Most of the C compiler, gate progression, M2-Planet self-host |
| Claude Sonnet 4.6 | Claude Code | Seed primitives, earlier phases |
| Gemini 3 Pro | Gemini CLI | Struct descriptor plumbing, handed off mid-session |
| DeepSeek 4 Pro / Flash | OpenCode | Autonomous C compiler patches |
| Qwen 3.6 35B-A3B | Custom swarm | Tournament judge, MoA aggregation |
| Gemma 4 31B-it | Custom swarm | Bulk parallel workers on local vLLM |
| MiniMax 2.7 | Ralph | The 4-iteration assembly loop for phases 1–7 |
| Kimi K2.6 | Various | Exploration |
| GPT-5.5 | Codex CLI | Exploration |

Harnesses, briefly:

- **Claude Code** did the load-bearing work: every gate, the bootstrap chain, the verification runs.
- **Ralph** ran four autonomous iterations on the assembly phases, carrying `.ralph-progress.md` forward across runs.
- **OpenCode, Codex CLI, Gemini CLI** were used for cross-model passes that Claude then reviewed.
- **The swarm** was a custom Python harness around 20 Gemma workers in isolated worktrees, with a Qwen judge running tournaments and MoA on top.
- **harness-cpp** existed but didn't ship anything for this project.

### The thing that actually settled it

In seed-forth, the chain was verified end-to-end by a script (`bootstrap.sh`, which stayed there) that rebuilds the compiler with itself and checks that the output stops changing:

1. seed-forth compiles the M2-Planet monolith → v1, an ELF compiler binary.
2. v1 and a GCC-built reference both self-compile M2-Planet; their .M1 outputs must be byte-identical. Two different compilers, same output on the same input.
3. M1 + hex2 assemble v1's output into v2 — no GCC in v2's provenance.
4. v2 self-compiles M2-Planet. Assemble that into v3.
5. v3 self-compiles M2-Planet; its output must equal v2's. Fixed-point closure.
6. Every M2-Planet test source produces byte-identical assembly from v1 versus the GCC reference.

If any byte drifts, the script fails. seed-forth's `REPRODUCIBLE.md` froze the checksums on the day it closed.  In this repository, Stage A (`tests/cc/stage-a-check.sh`) is step 2's comparison; the v2/v3 self-host steps are not here.

"It compiles" doesn't mean much for a bootstrap. The signals that count are parity (your compiler agrees with the reference on the same input) and fixed-point closure (your compiler agrees with itself across rebuilds). Both are byte-level. Neither can be faked by a model writing plausible-looking code.

### Gates as the unit of work

The gate discipline wasn't the model's idea. After a few false starts on the C subset, Ben asked for "a plan for the C subset capable of compiling m2planet — gated so you can build incrementally." That framing held for the rest of the project.

The C compiler was built one feature at a time, each behind a passing test. No gate opened until the previous one's test was green.

```
G0   int main() { return N; }                                     [G0.c]
G1   locals, arithmetic, precedence                               [G1.c]
G2   if/else, comparisons                                         [G2.c]
G3   user functions, SysV ABI calls                               [G3.c]
G4   library calls through <stdio.h> (putchar)                    [G4.c]
G5   while/for                                                    [G5.c]
G6   do/while with break and continue; goto                       [G6a.c, G6b.c]
G7   pointers, address-of                                         [G7.c]
G8   arrays                                                       [G8.c]
G9   struct member access, . and ->                               [G9a.c, G9b.c]
G10  enum, typedef, sizeof                                        [G10a.c..G10c.c]
G11  ++/--, shifts, bitwise and logical operators                 [G11.c]
G12  function pointers                                            [G12.c]
G13  switch/case/default with fall-through                        [G13.c]
G14  #define, quoted #include, static/const locals, globals       [G14a.c..G14d.c]
M1a  built-in libc constants (NULL, EOF, EXIT_*, std{in,out,err}) [M1a.c]
M1b  forward decls, globals, cross-function calls                 [M1b.c]
M1   M2-Planet's own cc.c entry point: angle-bracket includes,    [M1.c]
     struct token_list*, FILE* I/O, calloc, recursive_output
```

G = compiler gate. M = milestone toward the M2-Planet self-host. The
fixtures live in `tests/cc/gates/`, and `tests/cc/gates/run-gates.sh`
compiles and runs each with seed-forth's expected exit status.  M1.c is
kept but not run: it calls functions defined in the rest of M2-Planet, so
it is no standalone program, and it targets an older M2-Planet than
`vendor/M2-Planet`.  The byte-identical self-host itself has no
per-feature `.c` fixture — it is verified end-to-end by
`tests/cc/stage-a-check.sh`.

The swarm executor enforced this at the harness layer: every agent worked in its own git worktree, with `stage-a-check.sh` (a 5-second parity check against the GCC reference) gating each commit. Outputs that passed got merged; everything else was discarded silently. The Claude Code sessions worked on the main checkout and ran the same check on demand — same oracle, no automatic enforcement.

### Phase specs as memory

Each phase of the Forth base (1–7) got a markdown spec written up before any assembly. A new agent could read the spec and start producing useful work without the previous session's context.

This was tooling, not magic. LLMs forget. Putting intent in a file the next agent reads is the boring version of persistent memory, and it just works.

### What was tried and is harder to grade

**Parallel agent swarms.** Twenty Gemma 4 workers on local vLLM, each in its own worktree. Good for bulk "write more Forth" work that was already fully specified. The first swarm returned almost instantly and Ben caught it: "are the agents actually exploring at all?" They weren't — most were dying on a 2-minute timeout before producing anything useful. Fix was "switch to streaming mode and timeout only if they don't give you anything for more than 5 minutes, sometimes these things like to think." The pattern recurred: the swarm needed someone watching it to confirm it was actually doing work, not just returning.

**Tournament + MoA.** When the swarm produced 20 candidates, a Qwen judge ran round-robin to pick a winner, sometimes followed by Mixture-of-Agents synthesis (20 Gemma → 4 Qwen → 1 Gemma). Cleaner than reading 20 candidates by hand. Whether it produced commits that wouldn't have happened otherwise — probably some, hard to say which.

**Multi-model handoffs.** Sessions passed between models when one got stuck. Gemini started the struct descriptor work and Claude Opus finished it. DeepSeek ran autonomous passes that Claude reviewed. Different models, different blind spots — switching was usually a practical unsticking move rather than a planned strategy.

**Semantic workspace indexing.** `index_workspace.py`, `semantic_search.py`, `forth_outline.py`. Useful so agents didn't have to read every file. Not a strategy, just infrastructure.

(The per-phase markdown specs, the Ralph progress file, and the indexing scripts mentioned in this document lived in the working tree during development and aren't checked into this repo — they belong to the build process, not the artifact.)

### What it cost

The swarm/tournament/MoA stack took real effort to build and run. Looking back, it's not clear how much the chain actually needed it. The frontier-model work on Claude Opus was where the hard semantic problems got solved — ELF layout, fixup chains, byte-identical divergence — and the swarms handled bulk that was already well-specified, which turned out to be a smaller fraction of the work than expected.

### Later: a review-and-redesign pass

After the chain closed, one long Claude Code session on the web (a cloud container, with parallel sub-agents) reviewed and reworked the repo. It ran as a sequence of passes, each committed on its own branch and gated by `./check-all.sh`:

1. **Review.** Five reviewers each read a slice of the book against the source and ran the Try-it blocks. About 75 verified problems came back; the worst were overclaims about what Stage A proves, Try-it commands that redirected into stray files, and an error-code appendix that was mostly wrong. Prose drifts where no oracle checks it; the code blocks, which tangle verifies, were all correct.
2. **Book passes.** Fix facts; strip AI-writing tells (mascots, templated openings, hype words); smooth the seams left by splitting long listings; then make it compelling: a demo on the first page, chapters that open on a problem, and a running C example (`tri.c`) followed through every compiler stage with observed output.
3. **Design review for grokability,** then four code phases (seed, library, compiler front half, back half). The seed shrank from 2,040 to 1,772 bytes, lost its JMP stubs, skips comments itself (so `sed` left the trust chain) and fails loudly. The compiler gained bounds checks, one code per error, line numbers, and table-driven dispatch. Every phase after the seed kept `cc-out-v1` byte-identical.
4. **Bootstrapper usability.** `bootstrap.sh` (GCC-free build), `verify.sh`, `tests/cc/stage0-check.sh` (diverse double-compiling against stage0-posix, which also found that the documented cause of `STAGE0_COMPAT` was wrong), and `handoff.sh`, which reproduces stage0-posix's AMD64 and x86 binaries (19/19 answers each).

What made this pass work is the same thing that made the original work: every claim got an oracle. Prose numbers went into `tools/check-numbers.py`, Try-its into `tools/check-tryit.py`, links into `tools/check-links.py`, provenance claims into scripts. Where a sub-agent's report said something surprising, the coordinating session re-ran the check before believing it. The failures it caught were mostly the same kind the original gates caught: plausible text that nothing had checked.

### What it comes down to

Frontier model capability set the ceiling on what was possible. Gate tests and byte-identical fixed-point set the floor on what shipped.

The verification regime is the part worth stealing. The point isn't "have tests" — every project has tests. It's that byte-identical fixed-point is an oracle the agent cannot game. That converts AI output from a trust problem into a verification problem, and you don't need to trust the model if you can check the answer.

The swarms were fine. The handoffs were practical. The gates plus the bootstrap script are what made it real.

## Path mapping from seed-forth

This table describes the layout at tag `experiments-2026-11-21`; `main`
now holds only `seed/`, `forth/`, `cc/`, `tinycc/`, `tests/`,
`tools/` and `vendor/` (see "One route on main" at the end).

forth-bootstrap started as a copy of the files route D reads in seed-forth
0dd2b88, kept at their old paths (the first commit), and was then laid out
by part.  Every path below is relative to the repository root; `NNN` is a
three-digit layer number, kept in the file names.

| seed-forth (0dd2b88) | forth-bootstrap |
|---|---|
| `000-seed.hex0`, `build.sh` | `seed/` |
| `010-lib.fth`, `130-asm.fth`, `test-010-lib.fth` | `forth/` |
| `NNN-cc-*.fth`, `141-archive.fth`, `test-0N0-cc-*.fth` | `cc/` |
| `tools/compiler-layers.sh` | `cc/compiler-layers.sh` |
| `tools/seed-cc.c`, `seed-ar.c`, `seed-tool.h`, `seed-cc-start.fth`, `seed-cc-boot/` | `cc/driver/` |
| `runtime/gcc-seed/` | `chain/runtime/gcc-seed/` |
| `plumbing/` | `chain/plumbing/` |
| `gcc-direct/` (shell stages and patches; the Python drivers stayed behind) | `chain/gcc-direct/` |
| `ladder/` (stage10-direct, 11, 12, finish and their helpers) | `chain/ladder/` |
| `gcc64/` (bridge and stages 6-10) | `chain/gcc64/` |
| `patches/gcc64/`, `patches/ladder/` | `chain/patches/gcc64/`, `chain/patches/late/` |
| `tools/plumbing-root.sh` | `chain/plumbing-root.sh` |
| `k0/` | `kernel/k0/` |
| `k1/` | `kernel/k1/` |
| `tools/amd64-runner.c`, `amd64-syscalls.fth`, `obj-asm.fth`, `k1-direct-start.fth`, `k1-direct.recipe`, `k1-direct-boot.recipe` | `kernel/tools/` |
| `book/`, `book.toml`, `tools/tangle.sh`, `tangle.awk`, `check-numbers.py`, `check-tryit.py`, `check-links.py`, `gen-index.py` | forth-bootstrap-book, a separate project |
| `tests/cc/`, `tests/gcc/`, `tests/gcc64/` | `tests/` (in part; the G and M gate fixtures are in `tests/cc/gates/`; `cc/040-cc-prep.fth` searches `tests/cc/` for quoted includes) |
| `vendor/` | unchanged |
| `k1/chain-inputs.sha256` and the archive pins in `ladder/stage12.sh` | `MANIFEST.sha256` |
| `k1/k1.S` | removed; `kernel/k1/k1-asm.fth` carries the instructions as comments |
| `patches/ladder/diffutils-3.10/01-tcc-paren-init.diff` | `chain/patches/late/diffutils-3.10/01-unparenthesize-ifdef-formats.diff` |

The guest sees the same layout: K1's root is the repository root, so
`/chain/ladder/stage12.sh` is `chain/ladder/stage12.sh`.

The compiler layers' own text did not change, so the book's `file=` blocks
still quote them byte for byte; the paths that did change are the ones
scripts open.  seed-cc and seed-ar name their inputs (cc/, forth/, the runtime's
directory), so those two programs differ from seed-forth's.  The objects
they compile and the K1 they build do not.

## One route on main (2026-11-21)

After route D, this repository grew a second way to a first C compiler:
TinyCC with Mes libc compiled by the Forth compiler, joined to
live-bootstrap's `tcc-0.9.26` step.  It was built in stages, each kept
beside the last: an x86-64 first tcc replayed on the host, a hand-off from
K0 to builder-hex0 in two boots, an i386 back end loaded over the x86-64
one, an i386 seed with its own library, and finally one boot of
builder-hex0 from a disk of sources.  By then the compiler had three
modes (the M2-Planet subset, native, and the System V object target), two
back ends and two seeds, and every change had to hold the pins of all of
them.

On 2026-11-21 everything was verified together once more (tag
`experiments-2026-11-21`, branch `experiments/all-routes`, commit a0e49f3)
and `main` was reduced to the last of those routes, the i386 one boot:

- the host builds moved from the x86-64 seed to the i386 seed, with the
  same pinned bytes;
- the compiler's gate fixtures, which had only ever run through the
  M2-Planet subset, were run through native mode: 113 of 134 carried
  over, and one of them found a crash (a struct member with no name);
- K0, K1, the hand-off, the GCC chain, seed-cc, Stage A, the x86-64
  TinyCC scripts and the x86-64 seed were deleted, one area per commit;
- in the compiler, the M2-Planet subset's arms, the mode switches, the
  preprocessor's source-location code and the files of the object target
  were deleted, the hooks that only another target bound became plain
  words, and the i386 files were folded into the layers they had been
  loaded over.

The pins of the route did not move at any commit: the first tcc is
`92d11438...` before and after.  The paths in the [mapping above](#path-mapping-from-seed-forth) that name
`kernel/`, `chain/`, `cc/driver/`, `forth/130-asm.fth` and
`MANIFEST.sha256` are the experiments tag's.

## Earlier size comparisons

The [measurements at `591b2df`](https://github.com/delta9000/forth-bootstrap/blob/591b2df0c7bcbda0d128a7258ebce200e7e4be73/README.md)
compared the builder-hex0 Forth route with the route through
stage0-posix, M2-Planet, Mes and MesCC. They counted source lines
exclusive to each route on the way to the same TinyCC.

| Route at that revision | Lines read only by that route |
|---|---:|
| Forth | 8,264 |
| MesCC | 42,057 |

The Forth total included 6,752 lines from this project and 1,512
from Mes libc, kaem and M2libc. Both counts excluded comments,
blank lines and shared inputs. These figures predate the direct
Forth boot. The [seed history](seed/README.md#what-the-kernel-assembles)
tracks a different quantity, the bytes that builder-hex0 decodes
into programs after the kernel.
