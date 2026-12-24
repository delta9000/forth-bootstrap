# cc/

Each job loads the C compiler into Forth. With the library
already in memory, [the load list](../forth/layers.fth) starts
with `forth/020-cc-arena.fth`, then loads these files in numeric order.

| file | what |
|---|---|
| `030-cc-io.fth` | input, source and output buffers, the workspace allocator, the list of C files to read |
| `040-cc-prep.fth` | the preprocessor |
| `050-cc-lex.fth` | the lexer |
| `060-cc-types.fth` | types (ILP32) and struct descriptors |
| `070-cc-sym.fth` | the symbol table |
| `080-cc-elf.fth` | the ELF32 header of the output |
| `090-cc-emit.fth` | branches and fixups, the globals' two areas, the i386 instruction encoders |
| `100-cc-expr.fth` | expressions and constant expressions |
| `110-cc-decl.fth` | what declarations share, casts, `return`, the end of a program |
| `112-cc-stmt.fth` | statements |
| `115-cc-native.fth` | the declaration parser: specifiers, declarators, structs, locals |
| `117-cc-native-program.fth` | functions, the entry stub, the program |
| `118-cc-native-init.fth` | initializers |
| `119-cc-runtime.fth` | `__native_syscall`, the one kernel primitive a compiled program gets |

The compiler reads the C files a job names, preprocesses them, and writes
one static i386 ELF directly. The drivers in `tinycc/` (`tool-compile.fth`
and `tcc-compile.fth`) need no separate assembler or linker.

The compiler targets the pinned sources of tcc 0.9.26, Mes libc,
M2libc, kaem and stage0's tools. The refusal fixtures check particular
inputs, including 64-bit division (131), bitfields (58), a struct passed
by value (212) and an undeclared `__LINE__` (93). A failure through
`cc-die` prints `cc: line N: error C` on stderr and exits with status C.

Floating types carry eight bytes of bits. Floating-point arithmetic
is outside the compiler's contract and can pass without a diagnostic.
In `tests/cc/gates/die-100-float-arithmetic.c`, the dot in `1.5` reaches
`cc-parse-postfix-field` without a struct descriptor. That produces
error 100 before the expression `d + d` is reached.

The compiler represents an integer result in a pair of 32-bit
registers. A `long long` uses the same pair as an `int`. In memory
the sizes differ. A `long long` occupies eight bytes and an `int`
occupies four. The [instruction encoders](090-cc-emit.fth) take
their names from the registers they use. For example,
`cc-emit-mov-ebx:ecx-edx:eax` emits `mov ecx, eax` and `mov ebx, edx`.

## Invalid C the compiler accepts

The compiler omits some checks that a general C compiler would make.
For each of the thirteen examples below,
GCC with `-m32` rejected the input while the Forth compiler wrote
an executable without a diagnostic.

| program | what it is |
|---|---|
| `int f() { return 0; }  int main() { return f[0]; }` | a subscript on a function name |
| `int main() { int x; return x(1); }` | a call of an `int` variable |
| `int main() { return sizeof(struct nosuch); }` | `sizeof` of a struct tag never declared |
| `int x;  int main() { return sizeof(struct x); }` | `sizeof` of a struct tag that is only a variable's name |
| `int main() { struct nosuch x; return 0; }` | a local whose struct type is never declared |
| `int y;  int main() { struct y x; return 0; }` | a local whose struct tag is only a variable's name |
| `struct s { return a; };` | a member declaration that starts with a statement keyword |
| `struct s { 1 a; };` | a member declaration that starts with a number |
| `int f(1 x) { return 0; }` | a parameter whose type is a number |
| `int main() { return 0; } }` | a stray `}` at file scope |
| `typedef return T;` | `typedef` of a keyword that is not a type |
| `typedef 1 T;` | `typedef` of a number |
| `1;` | an expression statement at file scope |

An earlier parser for the M2-Planet subset rejected these programs.
See fixtures 91, 94, 104, 105, 146, 147, 150, 151, 182, 186, 193,
196 and 202 in `tests/cc/gates/` at tag `experiments-2026-11-21`.

## Checks

Run `./test.sh` to check the `test-0N0-*.fth` files here in QEMU.
The [Linux comparison](../APPENDIX.md) runs them with `./test.sh --hex0`.
`tests/cc/gates/run-gates.sh` compiles and runs the gate fixtures, and
expects each `die-N-*` fixture to be refused with code N on a given line;
`tests/cc/gates/check-coverage.sh` counts which error codes those cover.
`tests/cc/run-corpus.sh` compares run-time behaviour with gcc `-m32`,
and `tests/cc/asm-check.py` compares every encoder's bytes with GNU
as on its comment.

Earlier modes of this compiler (an x86-64 back end, an object-file target
with the System V ABI, a linker, an M2-Planet subset) are at tag
`experiments-2026-11-21`.
