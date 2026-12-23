\ Static ELF32 executable for i386. The first pass supplies all the
\ addresses read on the second pass, including the file size below.
7F c, 'E' 'L' 'F'
1 c, 1 c, 1 c, 0 c,             \ ELF32, little-endian, current, System V
0 f-size, 0 f-size,             \ ABI version and padding
2 w, 3 w, 1 f-size,            \ executable, i386, current version
f-start f-addr d,
f-program f-offset f-size,
0 f-size, 0 f-size,            \ no sections or flags
f-program f-offset w,           \ ELF header size
f-start @ f-program @ - w,      \ program header size
1 w, 0 w, 0 w, 0 w,           \ one segment, no section table

f-program label
1 f-size, 0 f-size,            \ PT_LOAD, file offset zero
f-base d, f-base d,
f-end f-offset f-size,
0 200 d,                       \ 32 MiB in memory
7 f-size, 1000 f-size,         \ RWX, page alignment

\ Raise the break to the image limit and open argv[1].
f-start label
ebx ebx xor,                  \ brk(0) returns the current break
2D push8#,
eax pop,
eax push,
80 int,
ebx f-limit mov32#,
eax ebx cmp,
eax pop,
f-raised jae,
80 int,
f-raised label
ecx pop,
28 f-var [32] esp mov!32,     \ esp now points at the argv[0] slot
ecx push,                     \ put the argument block back
ecx dec,
f-no-file jle,
ebx [esp] 8 +off mov@-esp+,
ecx ecx xor,
5 push8#,
eax pop,
cdq,
80 int,
eax eax test,
f-no-file js,
esi f-state mov32#,           \ the data stack is empty
[esi] 8 +off f-colon-tag f-addr movd!+#, \ LATEST
[esi] 20 +off eax mov!+,      \ INPUT = the descriptor key reads
[esi] 10 +off f-arena movd!+#, \ initial HERE

\ Execute immediate words, compile ordinary words or parse a number.
f-interpret label
0 push8#,
f-token call32,
eax eax test,
f-eof jz,
[esi] push@,
eax push,
0 push8#,
f-find call32,
ecx pop,
edi pop,
ebx f-state mov32#,           \ reload the sysvar base after find
eax eax test,                 \ find leaves 0:xt or 0:0 on top
f-number jz,
edi [ebx] 18 +off mov@+,      \ LAST_FOUND, the matched header
[edi] 1 testb@#,              \ IMMEDIATE is bit 0 of its tag
f-execute jnz,
[ebx] edx cmp,                \ STATE against the xt's zero high half
f-compile jnz,
f-execute label
ebx xchg-eax,
lodsd,
edx xchg-eax,
lodsd,
edx xchg-eax,
0 push8#,
ebx call*,
f-interpret jmp8,
f-no-file label
eax eax xor,
eax inc,                      \ status 1 for a missing or unreadable file
f-eof label
ebx xchg-eax,
f-bye label
1 push8#,
eax pop,
80 int,

\ A compiled word starts with push 0. Literals share the call below.
f-compile label
edi [ebx] 10 +off mov@+,      \ HERE
edx xchg-eax,
al 6A mov8#,
stosw,
edx xchg-eax,
f-emit label
[edi] E8 movb!#,              \ call rel32
edi inc,
eax edi sub,
eax 4 sub8#,
stosd,
ecx ecx test,
f-advance jnz,
al B8 mov8#,                  \ mov eax, imm32
stosb,
eax pop,
stosd,
al BA mov8#,                  \ mov edx, imm32
stosb,
edx xchg-eax,
stosd,
f-advance label
[ebx] 10 +off edi mov!+,      \ HERE follows the call or literal
lodsd,
edx xchg-eax,
lodsd,
edx xchg-eax,
f-again label
f-interpret jmp8,

\ For each digit, multiply the two halves by ten and add the digit.
f-number label
ebx push,
edi push,
ecx push,
f-digit label
ebx [edi] movzx-b,
edi inc,
ebx 30 sub8#,
ebx 9 cmp8#,
f-unknown ja,
ebp edx A imul8#,             \ high half * 10
A push8#,
edx pop,
edx mul,
eax ebx add,
edx ebp adc,                  \ both products and carry in the high half
f-digit loop,
edi pop,                      \ forget u
edi pop,
ebx pop,
[ebx] ecx cmp,
f-again jz,                   \ leave the number on the stack when interpreting
edi [ebx] 10 +off mov@+,      \ HERE
eax push,
eax f-dpush f-addr mov32#,    \ dpush
f-emit jmp8,
f-unknown label
ecx pop,
edi pop,

\ Append a question mark and a line feed, print the token, exit with 2.
f-fatal label
o-size, [edi] ecx index1 A3F movw!-sib#, \ 3F = "?", 0A = newline
edx [ecx] 2 +off lea+,
ecx edi mov,
1 push8#,
ebx pop,
4 push8#,
eax pop,
80 int,
2 push8#,
ebx pop,
f-bye jmp8,

\ Push edx:eax on the data stack without changing either register.
f-dpush label
esi 8 sub8#,
[esi] eax mov!,
[esi] 4 +off edx mov!+,
ret,

\ Full link of zero before dup. Its tag also has distance zero.
0 0 d, pc f-prev !

f-word 'd' 'u' 'p' f-code    \ ( a -- a a )
f-dpush call32,
f-drop-ret jmp8,

f-word '!' f-code            \ ( v addr -- )  store the cell v at addr
edi xchg-eax,
movsd,
movsd,
f-drop jmp8,

f-word 'c' '!' f-code        \ ( b addr -- )  store the lowest byte of b at addr
edi xchg-eax,
lodsd,
stosb,
lodsd,
f-drop jmp8,

f-word 's' 'w' 'a' 'p' f-code \ ( a b -- b a )
eax [esi] xchg,
edx [esi] 4 +off xchg+,
f-drop-ret jmp8,

f-word '>' 'r' f-code        \ ( n -- ; R: -- n )  move n to the return stack
ebx pop,
ecx pop,
edx push,
eax push,
ecx push,
ebx push,
f-drop jmp8,

f-word 'r' '>' f-code        \ ( -- n ; R: n -- )  take n back from the return stack
f-dpush call32,
ebx pop,
ecx pop,
eax pop,
edx pop,
ecx push,
ebx push,
f-drop-ret jmp8,

f-word '@' f-code            \ ( addr -- v )  the cell at addr
edx [eax] 4 +off mov@+,
eax [eax] mov@,
f-drop-ret jmp8,

f-word 'd' 'r' 'o' 'p' f-code \ ( a -- )
f-drop label
lodsd,
edx xchg-eax,
lodsd,
edx xchg-eax,
f-drop-ret label
4 ret#,

f-word '+' f-code            \ ( a b -- a+b )  modulo 2^64
[esi] eax add,
[esi] 4 +off edx adc!+,
f-drop jmp8,

f-word '*' f-code            \ ( a b -- a*b )  the low 64 bits of the product
ecx xchg-eax,
lodsd,
ebx xchg-eax,
lodsd,
eax ecx imul,
edx ebx imul,
eax edx add,
ecx xchg-eax,
ebx mul,
edx ecx add,
f-drop-ret jmp8,

f-word '/' f-code            \ ( a b -- q )  unsigned 64-bit a / b, truncated
ebx ebx xor,
edi edi xor,
40 push8#,
ecx pop,

\ Shift one dividend bit into the remainder, then try subtracting.
f-div-step label
[esi] shl1,
[esi] 4 +off rcl1!+,
ebx ebx adc,
edi edi adc,
ebx eax sub,
edi edx sbb,
f-fits jae,
ebx eax add,
edi edx adc,
f-keep jmp8,
f-fits label
[esi] inc!,                   \ set the vacant bit to one
f-keep label
f-div-step loop,
f-drop jmp8,

f-word 'n' 'a' 'n' 'd' f-code \ ( a b -- ~(a&b) )
[esi] eax and,
[esi] 4 +off edx and!+,
[esi] not,
[esi] 4 +off not!+,
f-drop jmp8,

f-word '0' '=' f-code        \ ( n -- f )  all 64 bits set if n is 0, else 0
eax edx or,
eax 1 cmp8#,
eax eax sbb,
f-extend jmp8,

f-word 'c' '@' f-code        \ ( addr -- b )  the byte at addr, zero-extended
eax [eax] movzx-b,            \ reads one byte only
f-extend label
cdq,
4 ret#,

f-word 'k' 'e' 'y' f-code    \ ( -- c )  the next byte of the input or 0 at its end
f-key label
f-dpush call32,
esi push,
3 push8#,
eax pop,
cdq,
edx push,
ecx esp mov,
ebx 20 f-var [32] mov@32,     \ descriptor
edx inc,
80 int,
eax pop,
esi pop,
f-extend jmp8,

f-word 't' 'o' 'k' 'e' 'n' f-code \ ( -- c-addr u )  read the next token into TIB
f-token label
f-dpush call32,
ecx ecx xor,

\ Read a byte. A count of FFFFFFFF marks a comment.
f-read label
eax 30 f-var mov32#,
cdq,
ecx push,
0 push8#,
f-key call32,
ecx pop,
edi [esi] mov@,
ecx ecx test,
f-comment js,
eax eax test,
f-token-end jz,
20 cmp-al#,
f-store-char ja,
f-token-next jecxz,
f-token-end label
f-token-ret loop,
[edi] 5C cmpb#,
f-token-ret jnz,
ecx dec,                      \ zero becomes the comment marker, -1
f-comment label
eax eax test,
f-restart jz,
A cmp-al#,
f-token-next jnz,
f-restart label
ecx inc,                      \ -1 becomes zero
f-token-next label
lodsd,
lodsd,
f-read jmp8,
f-token-ret label
ecx inc,
ecx xchg-eax,
f-sys-ret jmp8,
f-store-char label
[edi] ecx index1 al movb!-sib,
ecx inc,
ch ch testb,                  \ first nonzero at 256
f-token-next jz,
f-fatal jmp32,

f-word 'f' 'i' 'n' 'd' f-code \ ( c-addr u -- xt | 0 )  look a name up
f-find label
ebx xchg-eax,
lodsd,
ebp xchg-eax,
lodsd,
esi push,
eax C f-var mov32#,

\ A zero distance in the tag selects the full link before the header.
f-find-next label
ecx [eax] movzx-b,
ecx shr1,
f-back jnz,
eax [eax] 4 negate +off mov@+,
f-back label
eax ecx sub,
f-done jz,                    \ return zero at the end of the chain
ecx [eax] 1 +off movzx-b+,
ecx ebx cmp,
f-find-next jnz,
edi [eax] 2 +off lea+,
esi ebp mov,
rep, cmpsb,
f-find-next jnz,
18 f-var mov-acc!32,          \ the matched header
edi xchg-eax,
f-done label
esi pop,
f-sys-ret jmp8,

f-word 's' 'y' 's' 'c' 'a' 'l' 'l' '6' f-code \ ( a b c d e f n -- r )  int 0x80, call number n
ebp [esi] mov@,
edi [esi] 8 +off mov@+,
edx [esi] 18 +off mov@+,
ecx [esi] 20 +off mov@+,
ebx [esi] 28 +off mov@+,
esi push,
esi [esi] 10 +off mov@+,
80 int,
esi pop,
esi 30 add8#,
f-sys-ext label
cdq,
f-sys-ret label
4 ret#,

f-word 's' 't' 'a' 't' 'e' f-code \ ( -- addr )  the sysvar page, where the STATE cell is
f-dpush call32,
eax f-state mov32#,
f-sys-ext jmp8,

f-immediate ';' f-code       \ ( -- )  end a definition
ecx f-state mov32#,
edi [ecx] 10 +off mov@+,      \ HERE
o-size, [edi] 4C2 movw!#,
[edi] 2 +off cl movb!+,       \ STATE ends in 00, the last byte of ret 4
[ecx] 10 +off 3 add!+-8#,
[ecx] 0 and8#,
f-sys-ret jmp8,

f-colon-tag label
f-word ':' f-code            \ ( "name" -- )  start a definition
0 push8#,
f-token call32,
ecx xchg-eax,
ebx f-state mov32#,
edi [ebx] 10 +off mov@+,      \ HERE = start of the full link
eax [edi] 4 +off lea+,        \ the new header starts at the tag
eax [ebx] 8 +off xchg+,
stosd,
edx xchg-eax,
stosb,
eax ecx mov,
stosb,
lodsd,
esi xchg-eax,
rep, movsb,
esi xchg-eax,
lodsd,
[ebx] 10 +off edi mov!+,      \ HERE follows the name
ecx inc,
[ebx] ecx mov!,               \ set STATE to 1 to compile
f-drop jmp32,
f-end label
