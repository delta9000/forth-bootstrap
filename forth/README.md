# The shared Forth library

Both boots give [the library](010-lib.fth) the same 21 starting words
and eight-byte cells. Try its first definition by hand.

```forth
: cell[]  swap 8 * + ;
```

With the stack top on the right, `3 192` becomes `192 3` after
`swap`, then `192 24` after `8 *`. The sum, 216, is the address of
cell 3 in an array starting at 192. The [assembler and the compiler](../boot/README.md#follow-one-word)
both call this word.

## When does the library load?

- **Linux and the default boot.** Each invocation of the
  [854-byte seed](../seed/README.md) reads the library. On Linux
  the command is `./seed-forth forth/010-lib.fth JOB [ARG ...]`.
  In the default boot the library and the first job share one file.
- **Direct Forth boot.** The [sector](../boot/sector.s) starts with
  eleven words. Forth text supplies the rest, then the library loads
  once from memory. Each job returns to the saved dictionary and opens
  its input files through [`resume`](../boot/resume.fth).

## When does the compiler load?

The job reads [`layers.fth`](layers.fth). Its first file,
[`020-cc-arena.fth`](020-cc-arena.fth), gives some library words
faster implementations, supplies the compiler's allocator and defines
`cc-die` for reporting errors. The remaining files define the
[C compiler](../cc/README.md).

[The contract](CONTRACT.md) covers both boots. On the host, `./test.sh`
runs [the library test](test-010-lib.fth). The [Forth checks](../tests/forth/)
also cover machine code and operations on both halves of a cell.
