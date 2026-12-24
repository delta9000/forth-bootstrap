# The shared Forth library

The [library](010-lib.fth) starts with 21 words and eight-byte cells. Try its first definition by hand.

```forth
: cell[]  swap 8 * + ;
```

With the stack top on the right, `3 192` becomes `192 3` after
`swap`, then `192 24` after `8 *`. The sum, 216, is the address of
cell 3 in an array starting at 192. The [assembler and the compiler](../boot/README.md#follow-one-word)
both call this word.

Names are case-sensitive. The commas in `if,`, `else,` and `then,`
are part of the names. Division with `/` is unsigned. The interpreter
looks up words before trying numbers, so `[lit] 65` forces an unsigned
decimal literal even if a word is named `65`.

A definition can call itself by name. To call the previous `over`,
save its execution token with `' over constant seed-over` before
redefining it, then use `seed-over execute` inside the new word.

## When does the library load?

The [sector](../boot/sector.s) starts with eleven words. Forth text
supplies the rest, then the library loads once from memory. Each job
returns to the saved dictionary and opens its input files through
[`resume`](../boot/resume.fth).

An included file can leave a definition for its caller to finish.
At the [end of all input](CONTRACT.md#62-the-key-replacement), the
library reports an unfinished definition with `missing ;` on stdout
and exits 2.

## When does the compiler load?

The job reads [`layers.fth`](layers.fth). Its first file,
[`020-cc-arena.fth`](020-cc-arena.fth), gives some library words
faster implementations, supplies the compiler's allocator and defines
`cc-die` for reporting errors. The remaining files define the
[C compiler](../cc/README.md).

See [the contract](CONTRACT.md) for the machine code and calling
convention. Run `./test.sh` to check the exercises,
[library test](test-010-lib.fth) and first compiler layers in QEMU.
The [appendix](../APPENDIX.md) covers the standalone Linux seed.
