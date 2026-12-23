# The host contract: Forth-laid machine code on the i386 seed

`seed/SPEC.md` specifies the seed. This document specifies everything
between that seed and the C compiler's output: the machine code that the
Forth library and the compiler lay down *for the Forth system itself to
execute*, the system calls they make, how they get memory and input,
which files carry that code, and the boot that runs it all on
builder-hex0.

It was written before any of those files. The seed, the host files,
kaem, the boot and the checks all exist now, and the text says what they
do. When it was written an x86-64 seed, library and compiler stood
beside these files, and each file here began as a counterpart of one of
those; they are at tag `experiments-2026-11-21`, and this document
mentions them only where they explain a choice.

Conventions are `seed/SPEC.md`'s: MUST and FREE, 8-byte cells, a file
with a word's name for a dependent, `B2:<line>` for builder-hex0's stage
2, `P§n` for `tests/builder-hex0/README.md`, **[measured]** and
**[designed]**. "SPEC n" is a section of `seed/SPEC.md`.

## 1. Two axes: the host and the target

Machine code is written in two places in this repository, for two
different programs.

- **The target**: what the C compiler emits. `cc/090-cc-emit.fth`,
  `cc/117-cc-native-program.fth` and `cc/119-cc-runtime.fth` hold the
  i386 encoders (ILP32, ELF32, `int 0x80`). Their bytes go to the output
  file through `cc-emit-byte` and `x{ }` and are executed by the
  compiled C program. `tests/cc/asm-check.py` checks them.
- **The host**: the processor the Forth system itself runs on. Host code
  goes into the dictionary through `c,` and `c{ }` and is executed
  during the compile. `tests/forth/asm-check.py` checks it.

Both are i386. They are still independent: the two use different
registers for different things (the host's top of stack is edx:eax and
its stack pointer esi; the compiled program's value is edx:eax and its
stack is esp), and a change to one leaves the other's bytes alone.

This document is about the host axis only.

## 2. The machine model for host code

Forced by SPEC 4 and 5; restated here as the rules for anyone writing a
host code word.

| register | role |
|---|---|
| edx:eax | top of the data stack: eax the low half, edx the high half |
| esi | data-stack pointer; `[esi]`, `[esi+4]` the second item; a push subtracts 8 |
| esp | return stack, 8-byte cells |
| ebx, ecx, edi, ebp | scratch: free inside a word, undefined across any call |

- **Cells.** 8 bytes, low half at the lower address, in memory and on
  both stacks. Addresses, lengths and descriptors have a zero high half.
  A word that takes an address uses the low half.
- **Calling.** `push 0` then `call` (7 bytes: `6A 00 E8 rel32`); return
  with `ret 4` (`C2 04 00`). A word may also be left by a jump to another
  word's first byte.
- **Inline `>r`, `r>`, `r@`.** `>r` pushes the high half, then the low
  half, so the cell's low half is at `[esp]`.
- **System calls.** Host code makes none itself. Every call goes through
  the seed's `syscall6`, which restores esi and sign-extends the result
  (SPEC 7.5). This keeps the two builder-hex0 rules in one place: nothing
  below esp, and nothing assumed preserved across `int 0x80` (SPEC 4.1).
- **Multiply and divide.** Host code lays no `mul`, `imul` or `div`. `*`
  and `/` stay compiled calls to the seed's words, which carry the 64-bit
  semantics (SPEC 7.1).
- **Flags.** The direction flag stays clear. No word relies on flags
  across a call.
- **String instructions** use esi, so a word that wants one saves and
  restores esi. None of the sites below needs one.

Why TOS is edx:eax: it is the pair the processor itself uses for 64-bit
products, dividends and sign extension, so the seed's `*`, `/` and
`syscall6` need no moves, and `xchg` with eax has the one encoding both
assemblers agree on (SPEC 12, rule 7). Why esi and not ebp: `[esi]`
needs no displacement byte. A routine can use a temporary base for
the sysvars, leaving all four scratch registers free at word boundaries.

## 3. Which files carry the host

| file | what it holds for the host |
|---|---|
| `forth/010-lib.fth` | the library: the system-call words, the code-laying words (`ret,`, `push-imm64,`, `call,`), `native!`, `brk-alloc` (section 5) and the input words (section 6) |
| `forth/020-cc-arena.fth` | the library's primitives again as machine code, and inline forms of them for later definitions (section 4.2); the hash-table `find`; the compiler's arena |
| `forth/layers.fth` | the load list: `include` lines for `forth/020-cc-arena.fth` and then `cc/030-cc-io.fth` to `cc/119-cc-runtime.fth` in numeric order. The library is not in it: the seed has read it already (section 6) |
| `cc/030-cc-io.fth` | no machine code; `cc-workspace-map` gets memory from `brk-alloc`, and `cc-input-file`, `cc-load-file` and `cc-load-files` read the C sources by name (section 6.4) |
| `cc/040-cc-prep.fth` | no machine code; it opens, reads and closes each `#include`d file itself (`cc-prep-try-open`, `cc-read-all`, `close`) |

The two files of machine code are quoted byte for byte by the book.

Nothing above `forth/020-cc-arena.fth` lays host machine code.
`cc-nzero` in `cc/115-cc-native.fth`, which zeroes 64, 80 or 232 bytes
at a time (its three callers), is a loop of `c!` in Forth.

### 3.1 How the two files came to be

Both began as copies of the x86-64 library and arena file with a known
set of lines changed, and a check held each difference to a committed
`.diff` until the x86-64 files left the branch. That check and its pins
are at tag `experiments-2026-11-21`. What holds the files now is section
9: the assembler check on every byte line, the vectors, and the pinned
bytes of everything the compiler builds.

## 4. Every host machine-code site

The complete list of bytes that the Forth host executes and that some
Forth file lays down above the seed. The encodings were assembled with
GNU as 2.47 and llvm-mc 23.1.5, which agree on all of them
**[measured]**; `tests/forth/asm-check.py` repeats that on the files' 94
byte lines.

In `forth/020-cc-arena.fth` the sequences that are laid from more than
one place are words of their own, named with a trailing comma
(`push-tos,`, `pop-tos,`, `pop-sub,`, `pop-xor,`, `0=,`, `sign-ebx,`,
`sign-edx,`, `not,`, `-,`, `1+,`, `1-,`, `over,`, `drop-2,`, `and,`,
`or,`, `pop-rsub,`); where a primitive has a code word and an inline
form, both call the same word. Such a word lays two to five
instructions and has up to four callers in the file. Single
instructions and pairs still recur written out (`add esi, 8`;
`sbb eax, eax` with `mov edx, eax`), and `push-imm64,` in
`forth/010-lib.fth` writes `push-tos,`'s bytes in decimal, before `c{`
exists.

Building blocks used below:

| name | bytes | instruction |
|---|---|---|
| `push-tos,` | `83 EE 08` `89 06` `89 56 04` | `sub esi, 8`; `mov [esi], eax`; `mov [esi+4], edx` |
| `pop-tos,` | `8B 06` `8B 56 04` `83 C6 08` | `mov eax, [esi]`; `mov edx, [esi+4]`; `add esi, 8` |
| `pop-sub,` | `8B 0E` `8B 5E 04` `29 C1` `19 D3` `83 C6 08` | ebx:ecx = second - TOS, second dropped: `mov ecx, [esi]`; `mov ebx, [esi+4]`; `sub ecx, eax`; `sbb ebx, edx`; `add esi, 8` |
| `pop-xor,` | `33 06` `33 56 04` `83 C6 08` | TOS = second xor TOS, second dropped: `xor eax, [esi]`; `xor edx, [esi+4]`; `add esi, 8` |
| `0=,` | `09 D0` `83 F8 01` `19 C0` `89 C2` | all ones if edx:eax = 0: `or eax, edx`; `cmp eax, 1`; `sbb eax, eax`; `mov edx, eax` |
| `sign-ebx,` | `C1 FB 1F` `89 D8` `89 DA` | TOS = ebx's sign bit, 64 times: `sar ebx, 31`; `mov eax, ebx`; `mov edx, ebx` |
| `sign-edx,` | `C1 FA 1F` `89 D0` | TOS = its own sign bit, 64 times: `sar edx, 31`; `mov eax, edx` |
| `not,` | `F7 D0` `F7 D2` | `not eax`; `not edx` |
| `drop-2,` | `8B 46 08` `8B 56 0C` `83 C6 10` | the third item becomes TOS: `mov eax, [esi+8]`; `mov edx, [esi+12]`; `add esi, 16` |

### 4.1 `forth/010-lib.fth`

The library is Forth text built on the seed's words. These are its
definitions that depend on the machine:

| word | what | on this host |
|---|---|---|
| the comment on `syscall6` | the argument registers and the call numbers | ebx, ecx, edx, esi, edi, ebp; 1, 3, 4, 5, 6, 45 |
| `write` | | `0 0 0 4 syscall6` |
| `die` | | `0 0 0 0 0 1 syscall6` |
| `open`, `read`, `close` | | numbers 5, 3, 6 |
| `brk` | | `0 0 0 0 0 45 syscall6` |
| `ret,` | a return | `C2 04 00` |
| `push-imm64,` | 18 bytes that push a literal | `push-tos,`'s bytes, then `B8 imm32` (`mov eax,` the low half) and `BA imm32` (`mov edx,` the high half) |
| `push-body,` | the push and a return | 21 bytes |
| `call,` | a call | `6A 00 E8 rel32`, rel32 from the address after the 7 bytes |
| `exit,` | | `ret,` |
| `create` | the data area's address | `here 21 +` |
| `defer-code-size` | | 35 = 18 + 7 + 7 + 3 |
| `native!` | a jump over a word's first 5 bytes | `E9 rel32`. Every library word it redirects is at least 10 bytes long (a call and a return). The seed's `key` and `find` occupy 26 and 50 bytes before the next header. |

Before `c{ }` exists the library lays these bytes with decimal `N c,`;
each such line carries the hex and the instruction as its comment, and
the assembler check reads them.

Definitions whose text depends on the machine without naming a byte, and
why they hold:

- `latest`, `here-addr`, `,`: the sysvars are 8-byte cells at fixed
  offsets (SPEC 3.3).
- `execute`, `r@`, `branch`, `0branch`: return addresses are cells (SPEC
  5.2 traces all four).
- the control-flow words `if,` to `again,`, and `until,`: the cell
  after a branch call is laid by `,` and read by `@`, 8 bytes.
- LATEST points to the newest header's tag byte (SPEC 6.1). `immediate`
  sets bit 0 of that byte, preserving the other bits. `found-immediate?`
  tests bit 0 of the tag that LAST_FOUND points to.
- `,4`: `256 /` on a 64-bit cell, with the seed's unsigned `/`.
- `compile-literal`, `hex-lay`: built on `push-imm64,` and `call,`.

HERE starts at `state` + 4096, above the data stack and the sysvar page
(SPEC 3.1), and no word moves it over them.

The last section of the file has the words of section 5 (`brk`,
`brk-alloc`) and section 6 (`arg`, `included`, `include`, `file-key`,
`include-job`).

### 4.2 `forth/020-cc-arena.fth`

| word | what | bytes |
|---|---|---|
| `code:` | a header only; `c,` lays the body. Each code word below ends with `code-start @ native!`, which redirects the library's definition of the same name: `-`, `0<`, `<`, `=`, `1+`, `1-`, `and`, `or`, `digit?`, `alpha-lower?`, `alpha-upper?`. `over` is the exception (below the table) | |
| `-` | | `pop-sub,`, `89 C8` `89 DA` (`mov eax, ecx`; `mov edx, ebx`) |
| `0<` | | `sign-edx,` |
| `<` | the sign of a - b | `pop-sub,`, `sign-ebx,` |
| `=` | | `pop-xor,`, `0=,` |
| `1+` | | `83 C0 01` `83 D2 00` (`add eax, 1`; `adc edx, 0`) |
| `1-` | | `83 E8 01` `83 DA 00` (`sub eax, 1`; `sbb edx, 0`) |
| `rel32!` | stores a displacement with `,4` | Forth |
| `flag-test,` | pop the flag and test it | `09 D0` `8B 06` `8B 56 04` `8D 76 08` (`or eax, edx`; `mov eax, [esi]`; `mov edx, [esi+4]`; `lea esi, [esi+8]`). The `lea` is there in place of `pop-tos,`'s `add` so that the zero flag from `or` reaches the jump |
| `jz-fwd,` `jmp-fwd,` `jz-back,` `jmp-back,` | | `0F 84 rel32`, `E9 rel32` |
| `if,` … `again,` | | Forth, on the four above |
| `dup`, `drop` inline | | `push-tos,`; `pop-tos,` |
| `swap` inline | | `87 06` `87 56 04` (`xchg eax, [esi]`; `xchg edx, [esi+4]`) |
| `over` inline, and as a code word | | `push-tos,`, `8B 46 08` `8B 56 0C` (`mov eax, [esi+8]`; `mov edx, [esi+12]`) |
| `@` inline | | `8B 50 04` `8B 00` (`mov edx, [eax+4]`; `mov eax, [eax]`): the high half first, because the second load overwrites the address |
| `c@` inline | | `0F B6 00` `31 D2` (`movzx eax, byte [eax]`; `xor edx, edx`) |
| `!` inline | | `8B 0E` `89 08` `8B 4E 04` `89 48 04` (`mov ecx, [esi]`; `mov [eax], ecx`; `mov ecx, [esi+4]`; `mov [eax+4], ecx`), then `drop-2,` |
| `c!` inline | | `8B 0E` `88 08` (`mov ecx, [esi]`; `mov [eax], cl`), then `drop-2,` |
| `+` inline | | `03 06` `13 56 04` `83 C6 08` (`add eax, [esi]`; `adc edx, [esi+4]`; `add esi, 8`) |
| `-`, `1+`, `1-` inline | | as their code words |
| `jmp-xt,` | a jump to an xt | `E9 rel32` |
| `>r` inline | | `52` `50` (`push edx`; `push eax`), `pop-tos,` |
| `r>` inline | | `push-tos,`, `58` `5A` (`pop eax`; `pop edx`) |
| `r@` inline | | `push-tos,`, `8B 04 24` `8B 54 24 04` (`mov eax, [esp]`; `mov edx, [esp+4]`) |
| `>r`, `r>`, `r@` interpreted | must add no call frame of their own | a jump (`jmp-xt,`) to the earlier word: the seed's `>r` and `r>` (SPEC 5.2, the fifth case) and the library's `r@`, which the file calls `seed-r@` |
| `*` and `/` | | none: both stay calls to the seed (section 2) |
| `0=` inline | | `0=,` |
| `and`, `or`, `nand` | code words for `and` and `or`, inline forms of all three | `23 06` `23 56 04` `83 C6 08`; `0B 06` `0B 56 04` `83 C6 08`; for `nand` the `and` bytes and `not,` |
| `in-range,` for `digit?`, `alpha-lower?`, `alpha-upper?` | an unsigned compare of the whole cell | `83 E8 low` `83 DA 00` `83 F8 count` `83 DA 00` `19 C0` `89 C2`: `sub eax, low`; `sbb edx, 0`; `cmp eax, count`; `sbb edx, 0`; `sbb eax, eax`; `mov edx, eax`; then `ret,`. The second `sbb` leaves carry set exactly when the 64-bit difference is below count |
| `alpha?`, `space?`, `true`, `<>`, `>`, `<=`, `>=`, `nip`, `rot`, `2dup`, `2drop`, `+!`, `-!`, `bytes-eq` | the library's text compiled again with the inline forms, and the old word redirected with `native!` | Forth |
| `=` inline | | `pop-xor,`, `0=,` |
| `<>` inline | | `pop-xor,`, then `09 D0` `F7 D8` `19 C0` `89 C2` (`or eax, edx`; `neg eax`; `sbb eax, eax`; `mov edx, eax`) |
| `<` inline | | `pop-sub,`, `sign-ebx,` |
| `>=` inline | | `<`, then `not,` |
| `>` inline | the sign of b - a | `pop-rsub,`: `2B 06` `1B 56 04` `83 C6 08` (`sub eax, [esi]`; `sbb edx, [esi+4]`; `add esi, 8`), then `sign-edx,` |
| `<=` inline | | `>`, then `not,` |
| `0<` inline | | `sign-edx,` |
| `constant`, `create` (and `variable`, on `create`) | the push, a call to `push-or-compile`, a return | 28 bytes = 18 + 7 + 3; `here 28 +` |
| the hash table of `fh-find` | 2 MiB | `2097152 brk-alloc` (section 5) |
| `cc-arena-map` | the arena | `brk-alloc`; dies 10 if the result is 0 |

Comparisons keep the meaning the library's own definitions have: `<` is
the sign bit of the wrapped 64-bit difference, and so on
(`forth/010-lib.fth`, `<`).

`native!` is applied 28 times in all: to `key` in `forth/010-lib.fth`,
and in this file to the eleven code words named in the first row, to
the fourteen recompiled words, to `find`, and once for `over`. By the
time `over` is redirected the file has defined its own immediate
`over`, which `'` would find, so the redirect names the library's word
through `seed-over`, the constant taken before that definition. After
the file is loaded every target's first byte is `E9` **[measured]**.

`cc-alloc` returns the old bump pointer. For the bounded requests the
compiler makes, it advances by `8 * ((n + 7) / 8)` bytes with integer
division, or dies with code 10 if that would exceed the arena limit.
This preserves the base address modulo eight. A dictionary buffer can
begin at any byte. `cc/test-020-cc-arena.fth` checks the stride for a
nine-byte request and an eight-byte request.

The hash table uses 4,096 eight-byte buckets. Each 16-byte node holds
two cells, a link and a header address. `fh-index` walks the dictionary
with `fh-prev`, then calls `fh-insert` on new headers oldest first.
Bits 1–7 of the tag give the distance in bytes back to the previous
header. If the distance is zero, `fh-prev` reads the four-byte pointer
before the tag with `ptr@`. Every word defined by `:` uses this form,
as does `dup`, whose pointer is zero.

The name length is at header offset 1 and the name starts at offset 2.
On a match, `fh-find` stores the tag address in LAST_FOUND through
`latest 16 +` and returns the xt just past the name.
`' find ' fh-find native!` redirects the seed's `find` to `fh-find`.
The rest of the file (the lexer's state block, `cc-die`, `cc-check-cap`,
`cc-alloc`) is Forth as well.

There is no buffered `key`: input is section 6's, in Forth.

### 4.3 The other files

| site | what |
|---|---|
| `cc/030-cc-io.fth`, `cc-workspace-map` | memory for the preprocessor's workspaces, from `brk-alloc`; dies when the answer is 0 or less. Its one caller is in `cc/040-cc-prep.fth` |
| `cc/030-cc-io.fth`, `cc-input-file`, `cc-load-file`, `cc-load-files` | the C source read by name (section 6.4): descriptor 0 has no end on builder-hex0 |
| `cc/040-cc-prep.fth`, `cc-prep-try-open` | `open` of an `#include`d file, read with `cc-read-all` and closed |
| `cc/115-cc-native.fth`, `cc-nzero` | Forth, a loop of `c!` |
| `tinycc/tcc-compile.fth`, `tinycc/tool-compile.fth` | no machine code. They call `cc-arena-map` with 8,388,608, `cc-load-files`, and `open`, `write`, `close` with flags 577 and mode 384 or 493 (`O_WRONLY`, `O_CREAT`, `O_TRUNC` as i386 Linux numbers them) |

A search of the 34 `.fth` files outside `boot/` and `vendor/` for `c{`, `code:`,
`native!`, runs of `N c,` and `syscall6` finds host code in
`forth/010-lib.fth` and `forth/020-cc-arena.fth` and in no other file
the default boot loads **[measured]**.
`c,` lays data in `forth/020-cc-arena.fth` (the text of `cc-die`'s
message), `cc/050-cc-lex.fth` (the keyword table), `tinycc/jobs/tool.fth`
and `tinycc/jobs/build-kaem.fth` (the NUL after a path), and three test
files. `cc/030-cc-io.fth` names `c{` and
`code:` in comments only. `tests/seed/boot.fth`, which is seed-level
Forth and not on the route, calls `syscall6` itself for `write`, `brk`,
`open` and `read`.

## 5. System calls and memory

### 5.1 The calls the host makes

| word | effect | number |
|---|---|---|
| `die` | ( status -- ) | 1, `exit` |
| `read` | ( fd buf count -- n ) | 3 |
| `write` | ( fd buf count -- n ) | 4 |
| `open` | ( path flags mode -- fd ) | 5 |
| `close` | ( fd -- err ) | 6 |
| `brk` | ( addr -- break ) | 45 |

No other call is made by Forth: no `mmap` (builder-hex0 answers 0, which
a caller would take for an address, P§1), no `lseek`, no `fork`, no `execve`. All six are implemented by
builder-hex0 (P§1 names five of them among the implemented calls;
`exit` is read, B2:1855).

What survives a `syscall6`: edx:eax is the result, esi and esp are as
the stack effect says, and nothing else (SPEC 7.5). Failure is a
negative cell on both kernels and MUST be tested with `0<`, never by
comparing with an errno: builder-hex0 answers -1 where Linux answers -2
(P§5).

File rules the host keeps on builder-hex0 (P§5):

- a path is at most 255 bytes, the limit of an argument (P§4;
  `tinycc/one-boot-disk.py` refuses a longer name);
- the output file is created and written after every input has been
  read, and nothing else is created until it is closed: only the newest
  file can grow without overwriting its neighbour. The drivers already
  write the output in one loop at the end;
- every C file is closed when it has been read, and every included
  Forth file when it ends. The Forth files still being read at exit
  stay open. A compile normally leaves three open (library, job and
  driver). The first boot job shares a file with the library, so it
  leaves two open. A process has 448 descriptor slots and
  the kernel does not check the bound (B2:98, 1077-1085). A first-tcc
  compile makes 980 `open` calls **[measured]** (section 9) and has at
  most 4 files open at once (the highest descriptor it is given is 6).

### 5.2 `brk-alloc` ( bytes -- addr | 0 )

The only way the host gets memory outside the image.

1. `0 brk` gives the current break, cur.
2. new = cur + bytes rounded up to a multiple of 4096. If new is above
   0x28000000, or the addition wrapped, answer 0.
3. `new brk`. If the result is not new, answer 0. (Linux answers the old
   break when it refuses.)
4. Answer cur.

Properties:

- The break only rises. A request below the current break never returns
  on builder-hex0 and wipes every file (P§2). There is no word that
  frees.
- The memory is zero: builder-hex0 zeroes from the old break to the new
  (B2:1435-1441), and Linux hands out fresh pages.
- It cannot overlap the dictionary: the seed has raised the break to the
  image's end, 0x0A048000, before any Forth runs (SPEC 3.2).
- The cap keeps it out of 0x30000000 and above, where builder-hex0 keeps
  this process's argument strings and the saved parents, kaem among
  them; the break has no bound of its own (P§2). The need is 14 MiB:
  a compile makes three requests **[measured]** (the traces of section
  9), of 2,097,152 bytes for the hash table (`forth/020-cc-arena.fth`),
  8,388,608 for the arena (`cc-arena-map` in the drivers) and 4,194,304
  for the preprocessor's flag bytes, one for each byte of its scratch
  area and of the source buffer (`cc/040-cc-prep.fth`:
  `cc-pp-scratch-cap` plus `cc-src-cap`).
- On Linux the break of a 32-bit program is below 2^31, so the
  sign-extended result of `brk` is the address.

## 6. Input

The seed opens the file named by its first argument. INPUT holds the
descriptor `key` reads and ARGV points to the kernel's argument pointers
(SPEC 3.3). The library builds the rest. On the host a compile starts with

    seed-forth forth/010-lib.fth JOB [ARG ...]

The library opens JOB and leaves the arguments after it for the job
(section 6.5). The seed needs just two stores at entry and a `key` that
fetches its descriptor from memory. In the default boot the library and the
first job share one file, `/boot/start.fth` (section 7.2).

### 6.1 The words

| word | effect | behaviour |
|---|---|---|
| `ptr@` | ( a -- addr ) | Read a cell and mask it to its low 32 bits. All eight bytes must be readable, even though only four hold the pointer. |
| `arg` | ( i -- zaddr \| 0 ) | Read the i-th argument pointer with `ptr@` at the address in ARGV plus 4·i. The slot at argc holds zero. |
| `included` | ( zaddr -- ) | open the NUL-terminated path read-only. A negative descriptor is fatal: the path, `?` and a newline on descriptor 1, exit 2. Otherwise push the current INPUT on the include stack and make the new descriptor INPUT |
| `include` | ( "name" -- ) | read a token, put a NUL after it in the token buffer (which has two spare bytes, SPEC 3.3), `included` |

The include stack holds 16 descriptors; a 17th is fatal in the same way.

### 6.2 The `key` replacement

`key` is redirected, with `native!`, to `file-key`, a word written in
Forth:

- read one byte from INPUT with `read`; if there is one, answer it;
- at the end of a file with an empty include stack, answer 0: this is
  the end of input, and the interpreter exits 0 as before;
- at the end of an included file: close it, pop the previous descriptor
  into INPUT, and answer 10, a line feed.

The line feed makes the end of an included file act as whitespace and as
the end of a line. Without it a last token with no newline after it
would join the includer's next token, and a `\` comment on the last line
would swallow the includer's next line.

Because the seed's `token` fetches every byte through `key`'s xt (SPEC
7.7), and its `key` neither reads ahead nor remembers the end of a file
(SPEC 7.2), the switch is seamless: `include` returns to the
interpreter, whose next token comes from the new file, and when that
file ends the rest of the includer's line follows.

The library redirects `key` once per job. It defines `native!` itself
so the redirection can happen before `forth/020-cc-arena.fth` loads.

Reading is one `read` per byte. At commit `712024a` a first-tcc run read 360,296 bytes of
Forth in 360,312 calls **[measured]** (section 9): about 23 ms on
builder-hex0, computed from 242 cycles a call (P§7). On Linux the whole
run takes 0.74 s, 0.06 s of it system time. No buffer is kept.

### 6.3 The library's last line

The library ends with `start-files`. With ARGV zero it keeps reading
from memory (section 7). With an argument vector it redirects `key`
and calls `include-job`. If `2 arg` is nonzero, `included` opens the
file it names. When that file ends, reading resumes in the first file.
On the host this is the end of `forth/010-lib.fth`. In either boot
the next text is the start of `tinycc/jobs/build-kaem.fth`.

### 6.4 C source by name

`cc/030-cc-io.fth` has:

- `cc-input-file` ( zaddr -- ): append a path to a list of at most 8; a
  ninth dies with 20;
- `cc-load-file` ( zaddr -- ): open the path (die 20 if that fails), read
  it to its end with `cc-read-all` into `cc-in-buf` directly after the
  bytes already there (die 20 when the buffer fills), and close it;
- `cc-load-files` ( -- ): `cc-src-init`, then `cc-load-file` for each
  listed path in order; `cc-in-len` is the total.

The compiler then sees the listed files one after another with nothing
between them, as one translation unit. Quoted `#include` lines resolve
beside the path given to `cc-prep-source-name`.

### 6.5 Jobs named on the command line

Both jobs load `forth/layers.fth` and take the output path from
argument 3. The host and the boot use the same drivers.

    … tinycc/jobs/tcc-first.fth OUT SOURCE INCLUDE INCLUDE-LINUX

This job defines `tcc-output` and gives SOURCE to `cc-prep-source-name` and
the two include paths to `cc-prep-add-include`, each with its length.
It lists SOURCE as the one input file and loads `tinycc/tcc-compile.fth`.

    … tinycc/jobs/tool.fth OUT SOURCE [SOURCE ...]

This job defines `tool-output` and gives the last SOURCE (`tool-source`)
and its length to `cc-prep-source-name`. It lists `tinycc/m2libc-native.c`
followed by each SOURCE and loads `tinycc/tool-compile.fth`. On the host
the kaem build passes four SOURCE arguments, the shim and kaem's three
files (section 7.4). M2-Planet also compiles the three files as one unit
(`vendor/stage0-posix/x86/mescc-tools-mini-kaem.kaem:254-273`).

**[measured]** The runs recorded in `d8e8fee` kept the first tcc's
pinned bytes with its sources copied to another directory and named by
absolute paths. `sha256sum` also kept its pinned bytes with an absolute
source path of 85 bytes. Step 15 checks path independence in the boot
(section 7.3).

## 7. The boot

`tinycc/one-boot-disk.py` writes the disk. On the default boot only
builder-hex0's stage 1 comes preassembled. The kernel's built-in `hex0`
assembles the 854-byte seed. The seed builds kaem, which runs the rest
of the build.
`tests/tinycc/one-boot-check.sh` boots the disk and compares all 32
exports (section 9).

This section follows the default boot. On the [direct Forth
boot](../boot/README.md), `--forth` selects a different startup.

- Sector 0 starts a dictionary. Sectors 1 through 256 carry Forth
  source and padding. The library's `interpret` takes over while
  INPUT still points into this text. With ARGV zero, `start-files`
  leaves the memory reader in place.
- The shell reads records from sector 257. The disk omits the hex0
  command and its input file. Executing file 4 (`/seed-forth`) jumps
  to the resident `enter` with the usual argument stack. The kernel
  supplies fresh job memory. `resume` removes old code redirects, resets the
  literal compiler, restores the saved dictionary head, and sets
  HERE to `0x0805A000`. It opens argument 1, redirects `too-long` to
  the library's `unknown` and increments `runs`.
  With ARGV set, `start-files` redirects `key` to `file-key` and
  includes argument 2 when present.
- The library stays resident. `/boot/start.fth` holds just the kaem
  job. The same 31 build products are checked. Reading file 4 gives
  a separate snapshot of the dictionary from `0x30000` up to the
  saved end. Its final cell is the saved header address. The host
  checks its digest and follows its links to verify `runs` equals 15.

### 7.1 The disk

The default disk starts with builder-hex0's stage 1, its stage-2 hex0
source and zeros up to sector 175. On both disks the shell reads
`src N PATH` records followed by startup commands (B2:2621-2653).
Each record header ends with a newline followed by exactly N data
bytes. The generated `one-boot.list` lists the three kinds of entry
in disk order.

| Boot | First sector of records | Directories (`d`) | Files (`f`) | Total `src` records | Commands (`x`) |
|---|---:|---:|---:|---:|---:|
| Direct Forth (`--forth`) | 257 | 34 | 73 | 107 | 2 |
| Default | 175 | 35 | 74 | 109 | 3 |

The writer emits `src 0 DIR` for each directory, parents before children.
`open` with `O_CREAT` fails when the parent has no entry (P§5). The
boot A probe in P§5 tested a relative `open` with `O_CREAT`. The boot
itself exercises read-only `open` on relative paths from `/`. The
writer copies these files at their repository paths under `/`.

- `seed/000-seed.hex0` (default only), `forth/layers.fth` and the files it lists,
  the two drivers and the two jobs of section 6.5.
- The 37 vendor files named by `repository_files` in the disk writer.
  From `vendor/stage0-posix/` it takes 22 files of M2libc and nine of
  `mescc-tools-extra/` (the seven stock tools, `ungz.c` and `untar.c`).
  From `vendor/mescc-tools/` it takes three C files and two headers
  in `Kaem/` and just `M2libc/bootstrappable.h`. The corresponding
  `bootstrappable.c` comes from stage0-posix.
- `tinycc/m2libc-native.c`, `tinycc/m2libc-kaem.c`, `tinycc/direct-input.c`,
  `tinycc/mes-libc.c`, `tinycc/mes-libc-native.c` and the four files of
  `tinycc/tools/` that patch `ungz.c` and `untar.c`.
- `tinycc/hex0-export.c`, which the first tcc compiles.

The writer adds the three archives of `tinycc/SOURCES` and their
checksum file under `/external/`, then the two files it generates,
`/boot/start.fth` and `/kaem.run`. The default boot uses all three
commands below. The direct boot uses the last two. A zero byte ends
either input stream.

    hex0 /seed/000-seed.hex0 /seed-forth
    /seed-forth /boot/start.fth
    /x86/bin/kaem --verbose

On the default boot the first letter selects a built-in command
(`s` for `src`, `h` for `hex0`, `f` for `flush`, B2:2626-2644), so program paths start with
`/`. After the `h`, `hex0` skips four characters, reads the source name
up to a space and the output name up to a newline (B2:2245-2283), and
creates the output (B2:2295). For a program the shell takes everything
after the first space up to the newline as one argument (B2:2439-2457).
It goes on to the next command without checking the exit status
(B2:2651-2653). Both programs MUST exist when the shell starts them.
An `execve` of a missing file stops the machine (P§4).

### 7.2 `/boot/start.fth` builds kaem

The default disk carries one copy of the library. The writer joins
`forth/010-lib.fth`, a newline and `tinycc/jobs/build-kaem.fth` to make
`/boot/start.fth`. On the shell's one-argument invocation, `argc` is 2
and `2 arg` reads the terminating zero (P§4). The library's `include-job`
therefore opens nothing. The interpreter reads straight on into the
appended job.

The job loads `forth/layers.fth` and defines `tool-output` as the address
of the string `/x86/bin/kaem`. It lists the same five C inputs in the
same order as the host (section 7.4). The two shims come first, then
`variable.c`, `kaem_globals.c` and `kaem.c` in `vendor/mescc-tools/Kaem/`.
The last path sets the directory for quoted includes. The usual
`tinycc/tool-compile.fth` driver writes the executable and exits.

In the next 14 seed runs kaem passes `/boot/start.fth` followed by a
job and its arguments (section 6.5). Now `2 arg` names the job, so
`include-job` opens it. Both drivers call `bye` when done. If a job
reaches end of file and returns, the appended text starts by defining
and running `boot-only`. This guard sees the nonzero `2 arg` and calls
`bye` before the kaem build can run again.

### 7.3 `/kaem.run`, run by kaem

The shell starts kaem in `/` with its one argument, `--verbose`.
kaem defaults to strict mode and opens `kaem.run` in that directory
(`vendor/mescc-tools/Kaem/kaem.c:1338-1341`). Its own commands can
pass several arguments, each at most 255 bytes (P§4).

**Every seed run MUST precede kaem's first `cd`.** On builder-hex0
the root has no entry. Both `chdir("/")` and `chdir("..")` fail, so a
process that leaves `/` cannot return (P§5). A program inherits the
directory of the one that starts it (B2:1698-1707). Forth resolves
paths like `include forth/layers.fth` from `/`. The disk writer checks
the order when it generates `/kaem.run`.

1. The script follows `tinycc/build-tools.sh`'s order, with one seed
   run of `tool.fth` per compile. It builds `catm`, `sha256sum`, `mkdir`,
   `cp`, `chmod`, `rm` and `match` in `/x86/bin/` and stock `ungz` and
   `untar` in `/boot/`. After the three archive checks, the stock pair
   unpacks live-bootstrap's archive in `/`. The seed builds
   `simple-patch` from the archive. This tool applies the patches in
   `tinycc/tools/` to copies of `ungz.c` and `untar.c`. The seed builds
   the patched pair. After they unpack the archive again, the seed
   builds `checksum-transcriber` from it.
2. The stock `untar` reads only a 100-byte name, so it leaves the
   archive's 200 long-named entries in `/` under their last components
   (`tinycc/README.md`, "Source preparation"). The disk writer checks
   that none of them has the name of a directory in `/`. The second
   unpacking puts them where they belong. builder-hex0 keeps the newer
   file of a name.
3. The first tcc's sources are prepared **in `/`**. `untar` unpacks into
   the working directory and has no option for another
   (`vendor/stage0-posix/mescc-tools-extra/untar.c:391-427`), and
   `tinycc/build-first-tcc.sh` changes directory for it, which the boot
   cannot. So tcc's and Mes's archives are unpacked to
   `/tcc-0.9.26-1147-gee75a10c` and `/mes-0.28`, and `direct-input.c`,
   `mes-libc.c` and `mes-libc-native.c` are written beside them, because
   their quoted includes are relative to their own directory
   (`tinycc/direct-input.c`). The other commands are those of
   `tinycc/build-first-tcc.sh` with `/` for the source directory and
   the two tar files in `/tmp`, and without its two `rm` and its
   `chmod`.
4. One seed run of `tcc-first.fth`, with `/usr/bin/tcc-mes`,
   `/direct-input.c`, `/mes-0.28/include` and
   `/mes-0.28/include/linux/x86` as its arguments, writes the first tcc.
   Five `cp` commands then put the step's own files from the unpacked
   archive where `pass1.kaem` reads them.
5. Now kaem can change directory. It runs live-bootstrap's unpacking
   and header install from `steps/mes-0.28/pass1.kaem`, then
   `steps/tcc-0.9.26/pass1.kaem` from "# Vars" to "# Checksums".
   The writer omits the two MesCC commands and the `cp` and `chmod`
   that install their tcc-mes. It adds six `cp` commands before
   "# Install" to save tcc-mes's outputs under `/first`, and one
   command for tcc-mes to compile `hex0-export`.
6. `hex0-export /dev/hda` writes the 32 files in `export.list`. These
   are `/seed-forth`, `/x86/bin/kaem`, the eleven tools, the stock
   `ungz` and `untar`, the ten paths in live-bootstrap's checksum list,
   the six copies under `/first` and `/usr/bin/hex0-export`.

The host reads back the export stream from sector 0 with
`tinycc/hex0-records.py` in strict mode. It requires one nonempty
record per path in `export.list`, in order, followed immediately by `end\n`.
Bytes beyond that marker may remain from the input disk. Eight files
must match live-bootstrap's published hashes and 23 must match
`tests/pins/tinycc.sha256`. For `/seed-forth` the default boot and
the host assembly must both match `tests/pins/seed.sha256`. The
direct boot checks `resident.bin` in `boot/pins.sha256` and the
job count in the snapshot (section 7).

The shell starts the first seed run directly. Later seed runs take
three process slots including the shell and kaem. builder-hex0 has
16 slots (B2:83). The seed needs 32 MiB of image and 14 MiB of break,
well inside the 670 MB process area. The kernel saves kaem in the area
above 0x30000000 while its child runs.

### 7.4 kaem, compiled by the Forth compiler

`vendor/mescc-tools/Kaem` is compiled like a tool, against M2libc, with
`tinycc/m2libc-native.c` in place of M2libc's assembly. That file
lacks three calls kaem makes (`vendor/mescc-tools/Kaem/kaem.c:1070,
1097, 1106`), which M2libc defines in assembly
(`vendor/stage0-posix/M2libc/x86/linux/unistd.c:55-86`). They are in a
second file, `tinycc/m2libc-kaem.c`, which goes between
`tinycc/m2libc-native.c` and kaem's three files and is listed for
no other program:

- `fork` (2). builder-hex0 answers 0 in the child and 1 in the parent
  (P§3); kaem tests only for -1 and 0.
- `execve` (11), guarded: it calls `access` (33) first and answers -1
  without calling `execve` when the file is missing, because `execve` of
  a missing file stops the machine (P§4). kaem's own search only tests
  names without a leading `/` or `.`
  (`vendor/mescc-tools/Kaem/kaem.c:110-114,161`).
- `waitpid` (7). builder-hex0 stores the exit code shifted left by 8,
  unmasked, and answers 0 (P§3); kaem reads bits 8 to 15 and the low 7
  bits (`kaem.c:890-891`). That is what Linux gives for every code: Linux
  keeps the low 8 bits of an exit code, so 300 is 44 on both, and 256 is
  0 on both. No guard is added; a program that exits with a multiple of
  256 to report failure reports success under any kaem on Linux too.

**[measured]** `tinycc/build-tools.sh` builds it as
`build-out/tinycc/kaem`, 99,008 bytes, pinned as `tinycc/kaem`.

- On Linux through IA32 (`tests/tinycc/kaem-check.sh`): the
  eighteen scripts of `vendor/mescc-tools/Kaem/test.sh` give outputs
  with the sha256 sums of `test/test.answers`; a command that exits 1 stops a script with
  "Subprocess error 1"; a command that is not there is refused by
  `access`, and no `execve` is made for it.
- On builder-hex0 (`tests/tinycc/kaem-boot-check.sh`, two boots):
  kaem under kaem, four processes deep, runs four commands that exit 0,
  stops on a status of 1, and reports the probe's exit of 300 as
  "Subprocess error 44", which is bits 8 to 15 of the unmasked
  `300 << 8`. With `/no-such-program` in its script the machine stays
  up, kaem's child exits, and the shell runs its next command: the first
  point below, observed.

Two things follow on builder-hex0:

- When the guard refuses, kaem's child calls `_exit` (`kaem.c:1101`)
  without having run `execve`. builder-hex0 returns control to its shell
  and never resumes kaem (P§3). The second test boot exercises this
  with kaem started directly by the shell, as in section 7.1. In the
  one boot a refusal before export would leave the shell at the zero
  byte. It would print "Build finished" and the check would find no
  export.
- `fork` saves kaem's memory up to its break (P§3). The entry stub of
  every compiled program already raises the break over the bss
  (`cc/117-cc-native-program.fth`, `cc-native-entry`), and M2libc's `malloc` takes its memory
  from `brk`, so the whole of kaem is below the break.

**The pins.** The eleven tools are compiled without the second file, so
the eleven `tinycc/bin/` lines of `tests/pins/tinycc.sha256` do not
depend on it. kaem has a pin of its own. The first tcc's pin and
everything after it do not depend on either file: the first tcc is
compiled with Mes's libc.

## 8. What is not required

- Buffered input: one `read` per byte is enough (section 6.2).
- Inline `*` and `/`, or any speed-up that is not in section 4.
- Particular dictionary addresses, sizes or a particular HERE. In the
  run recorded in `d8e8fee`, the first tcc kept its hash with an extra
  word defined after the library and 12,347 extra bytes allotted after
  `cc/030-cc-io.fth` in a scratch copy of `forth/layers.fth` **[measured]**.
- A general `mmap` replacement: three requests, all served by
  `brk-alloc`.
- Freeing memory, closing the top-level file, or reclaiming the include
  stack.
- `fork`, `execve`, `lseek` or any call beyond section 5.1 in Forth.
- The names of the words, apart from those other files call
  (`cc-arena-map`, `cc-workspace-map`, `cc-input-file`, `cc-load-files`,
  `native!`, `code:`, `brk-alloc`, `arg`, `include`).

Not free, although they look like shortcuts:

- `0<` as the failure test for every call (section 5.1);
- the cap and the rise-only rule in `brk-alloc` (section 5.2);
- the line feed at the end of an included file (section 6.2);
- closing each included file and each `#include`d one (section 5.1);
- `lea`, not `add`, in `flag-test,` (section 4.2);
- the guard before `execve` in the shim (section 7.4);
- every seed run before kaem's first `cd` (section 7.3).

## 9. Acceptance

`./check-all.sh` runs these as the steps given. Those that need the seed
build it first (`seed/build.sh` writes `./seed-forth`) or take the
program `SEED_FORTH` names.

| check | script, step | what it proves |
|---|---|---|
| the library's own cases and the first compiler layers' | `./test.sh`, 04 | `forth/test-010-lib.fth` and the `cc/test-NNN-*.fth` files exit 0 as the seed's jobs |
| every byte line carries its instruction as a comment, and GNU as and llvm-mc in 32-bit mode write the same bytes | `tests/forth/asm-check.py`, 05 | section 4's bytes are the instructions they claim |
| vectors for the primitives on cells whose high halves matter; `tests/reference.py` computes 150 of the 153 expected values again in Python (not the three under control flow) | `tests/forth/high-halves-check.sh`, 05 | no primitive of 020 drops a carry, a borrow or a half |
| `forth/test-010-lib.fth` again; `include`, the end of an included file and `brk-alloc`'s refusals | `tests/tinycc/seed-check.sh`, 09, with `tests/forth/host-words-check.sh` | the library's own words, before the compiler is involved |
| `./seed-forth forth/010-lib.fth tinycc/jobs/tcc-first.fth …` gives `build-out/tinycc/tcc-first` (`92d11438…`, 975,624 bytes), and `tool.fth` gives kaem, the stock `ungz` and `untar` and the eleven tools, all as pinned in `tests/pins/tinycc.sha256` | the same script (`tinycc/build-tools.sh`, `tinycc/build-first-tcc.sh`) | fifteen programs whose bytes differ if any primitive, comparison, literal, branch or call differs in a way the compiler's work reaches |
| the same fifteen runs under `strace` | the same script, with `tests/tinycc/seed-syscall-check.py` | only `brk`, `open`, `read`, `write`, `close` and `exit`; the break never lowered and never above the cap; no `read` of descriptor 0; every opened file closed except the Forth files still being read at exit; the output opened last, after which the run only writes and closes it |
| from the first tcc, live-bootstrap's `pass1.kaem` reaches its published `tcc` | `tests/tinycc/syscall-check.sh`, 10 | the pinned first tcc is a working compiler; this is what stands behind its pin |
| kaem runs `vendor/mescc-tools/Kaem/test.sh`'s scripts on Linux, and starts programs and reads their statuses on builder-hex0 | `tests/tinycc/kaem-check.sh`, 12; `tests/tinycc/kaem-boot-check.sh`, 13 | section 7.4 |
| the boot of section 7 | `tests/tinycc/one-boot-check.sh`, 15 | the whole of it on builder-hex0: the built-in `hex0` assembles the seed, the seed builds kaem, the tools and the first tcc, and the boot reaches live-bootstrap's published `tcc`, `libc.a` and the other files. The exported `/seed-forth`, kaem, tools and `/usr/bin/tcc-mes` equal the host's |

Step 11, `tests/tinycc/standin-check.sh`, compares the first tcc with a
gcc `-m32` build of the same C. It is about the target, not the host,
and runs only with `CHECK_STANDIN=1`.

The compiler output pins were first produced by the x86-64 host of
tag `experiments-2026-11-21` compiling the same sources; this host
reproduced them, and since that host left the branch they are fixed
values with step 10 behind them.

**Earlier boot measurements.** At `591b2df` the seed had eight-byte
links (1,191 bytes, `b5f70ffb…`). `tests/tinycc/seed-check.sh` passed
on Linux, and all 33 exports of that boot compared equal **[measured]**.
The built-in `hex0` assembled both the seed, matching the host's
hex0-seed output, and kaem-optional-seed, matching stage0-posix's
published `545f8953…`. The latter started the seed with the program's
name and seven arguments. Subsequent seed runs under kaem were four
processes deep. The compiled programs matched their Linux builds and
the boot reached live-bootstrap's published `tcc-boot1`, `tcc` and
libraries.

The timing recorded in `0441809` also belongs to that earlier route.
Four runs of the check reached every pinned and published hash and
each reported 25 s in whole seconds from starting QEMU to its exit
with KVM and `-smp 1` on a Ryzen 7 9700X **[measured]**.

**[measured]** at commit `712024a`, on Linux 7.3.4 through its
IA32 support, on a Ryzen 7 9700X:

- `tests/tinycc/seed-check.sh` keeps its fifteen traces in
  `build-out/tinycc/seed-check/`, and
  `tests/tinycc/seed-syscall-check.py` prints the totals: 15 runs,
  5,416,010 calls, of which 5,412,354 are reads, 1,787 opens, 1,734
  closes, 105 `brk`, 15 writes and 15 exits. Of the reads, 5,409,398
  have a count of 1 (the Forth text, and one read of 0 bytes at the end
  of each Forth file that ends) and 2,956 read C files.
- The first-tcc run alone: 362,226 reads (360,312 with a count of 1,
  which bring in 360,296 bytes of Forth; 1,914 of C files), 980 opens
  (two of them of headers that are not there), 975 closes, 7 `brk`
  (the seed's one and two for each request of section 5.2), 1 write of
  975,624 bytes and 1 exit. Without `strace` it takes 0.74 s (three
  runs).
- HERE at the end of the first-tcc compile is 143,864,735 (0x0893339F):
  8.85 MiB above the initial HERE, with 23.08 MiB of the image's 31.93
  MiB above the initial HERE left. No check prints HERE; this was read
  from a scratch copy of `tinycc/tcc-compile.fth` whose last line writes
  the HERE cell to descriptor 1 after the output is closed, run with the
  arguments `tinycc/build-first-tcc.sh` gives, and it wrote the pinned
  `92d11438…`.

The same measurements on the tree as it was before the seed existed
(13 runs, 7.4 million calls, HERE 9.00 MiB above the initial HERE) are in
`forth/i386/CONTRACT.md` at tag `experiments-2026-11-21`.

What no check above exercises:

- `c@` on an address whose cell has a nonzero high half. The inline form
  clears edx after the load; every address has a zero high half
  (section 2), so no valid operand shows whether it does.
- the first `sbb edx, 0` of `in-range,`. It makes the subtraction a
  64-bit one, as the table in 4.2 says, but the answer is the same
  without it: when the low halves borrow, the low half of the difference
  is at least 2^32 - 97, never below the count, and the second `sbb`
  alone decides the rest. No vector can tell the two apart.
- the `execve` guard's refusal inside the one boot. Its script names
  no missing program. `tests/tinycc/kaem-boot-check.sh` exercises the
  refusal separately. The shell's own launches of `/seed-forth` and
  `/x86/bin/kaem` have no guard. If either file is missing, the machine
  stops (P§4) and the check times out.
- a dictionary that outgrows the 32 MiB image. Nothing checks HERE
  against the image's end; the measurement above left 23.08 MiB.
- `forth/test-010-lib.fth` ends by exiting with its verdict, so a run
  that stops early at a broken primitive, which the interpreter takes
  for the end of input, also exits 0. The vectors print a last line for
  this reason; that file does not.

## 10. Decisions

- **The three process calls** are in a file listed only for kaem,
  `tinycc/m2libc-kaem.c`, so the eleven tools are compiled without them.
- **The jobs supply the input and output paths.** The two jobs of
  section 6.5 take them from the command line. The first boot job
  (section 7.2) supplies them in Forth. Both routes use the same
  drivers and the same seed calling convention.
- **`native!` is in the library.** Section 6.2 needs it before
  `forth/020-cc-arena.fth` loads. It is the only place where the
  library, not 020, patches a seed word.
- **The image size.** 32 MiB is one field of the seed and one constant
  of its checker. The measured need is 8.85 MiB above the initial HERE
  (section 9).
- **The book** is a separate project and not part of this contract.
