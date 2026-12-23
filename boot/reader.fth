\ INPUT holds a pointer into the source in RAM. At the terminating
\ zero leave the pointer in place. A new INPUT takes effect at once.
: input state 32 + ;
: key input @ c@ dup 0= ?exit input dup @ 1 + swap ! ;

\ Use the compiler itself to lay down a call inside a native word.
\ The immediate bit is bit zero of the newest header's tag.
: latest state 8 + ;
: [ 0 state ! ;
1 latest @ c!
: ] 1 state ! ;

\ There are no system calls yet. An oversized token stops the boot.
\ The wrapper leaves room for a jump. Once the kernel can write to
\ the console, resume redirects too-long to the library's unknown.
code: halt
244 c,                        \ hlt
: too-long halt ;

\ ( -- addr u ) Save the old top and keep the length in ECX.
\ Call key with the buffer address on top. This leaves the address
\ beneath the byte, even when the library redirects key to file-key.
code: token
131 c, 238 c, 8 c,            \ sub esi, 8
137 c, 6 c,                   \ mov [esi], eax
137 c, 86 c, 4 c,             \ mov [esi+4], edx
49 c, 201 c,                  \ xor ecx, ecx
189 c, 0 c, 144 c, 5 c, 8 c,  \ 1: mov ebp, 0x8059000
141 c, 69 c, 48 c,            \ lea eax, [ebp+48]
153 c,                        \ cdq
81 c,                         \ push ecx
85 c,                         \ push ebp
] key [
93 c,                         \ pop ebp
89 c,                         \ pop ecx
139 c, 62 c,                  \ mov edi, [esi]
133 c, 201 c,                 \ test ecx, ecx
120 c, 18 c,                  \ js 3f
133 c, 192 c,                 \ test eax, eax
116 c, 6 c,                   \ jz 2f
60 c, 32 c,                   \ cmp al, 32
119 c, 28 c,                  \ ja 7f
227 c, 17 c,                  \ jecxz 5f
\ LOOP subtracts one. Only a lone backslash starts a comment.
226 c, 19 c,                  \ 2: loop 6f
128 c, 63 c, 92 c,            \ cmp byte ptr [edi], 92
117 c, 14 c,                  \ jne 6f
73 c,                         \ dec ecx
\ The count is now -1. Include the delimiter in the test for LF.
133 c, 192 c,                 \ 3: test eax, eax
116 c, 4 c,                   \ jz 4f
60 c, 10 c,                   \ cmp al, 10
117 c, 1 c,                   \ jne 5f
65 c,                         \ 4: inc ecx
173 c,                        \ 5: lodsd
173 c,                        \ lodsd
235 c, 199 c,                 \ jmp 1b
\ Undo LOOP's decrement, even for an empty token at end of input.
65 c,                         \ 6: inc ecx
145 c,                        \ xchg eax, ecx
194 c, 4 c, 0 c,              \ ret 4
136 c, 4 c, 15 c,             \ 7: mov [edi+ecx], al
65 c,                         \ inc ecx
132 c, 237 c,                 \ test ch, ch
116 c, 239 c,                 \ jz 5b
\ The address is already on the stack. Put 256 on top for unknown.
145 c,                        \ xchg eax, ecx
] too-long [

\ ( addr u -- xt | 0 ) The zero high half of LATEST acts as a tag
\ with a full link. For a short link, bits 1..7 hold the distance
\ back to the previous tag. A match leaves EDI just past the name.
code: find
189 c, 0 c, 144 c, 5 c, 8 c,  \ mov ebp, 0x8059000
139 c, 22 c,                  \ mov edx, [esi]
131 c, 198 c, 8 c,            \ add esi, 8
86 c,                         \ push esi
147 c,                        \ xchg eax, ebx
141 c, 69 c, 12 c,            \ lea eax, [ebp+12]
15 c, 182 c, 8 c,             \ 1: movzx ecx, byte ptr [eax]
209 c, 233 c,                 \ shr ecx, 1
117 c, 3 c,                   \ jnz 2f
139 c, 64 c, 252 c,           \ mov eax, [eax-4]
41 c, 200 c,                  \ 2: sub eax, ecx
116 c, 21 c,                  \ jz 3f
15 c, 182 c, 72 c, 1 c,       \ movzx ecx, byte ptr [eax+1]
57 c, 217 c,                  \ cmp ecx, ebx
117 c, 234 c,                 \ jne 1b
141 c, 120 c, 2 c,            \ lea edi, [eax+2]
137 c, 214 c,                 \ mov esi, edx
243 c, 166 c,                 \ repe cmpsb
117 c, 225 c,                 \ jne 1b
137 c, 69 c, 24 c,            \ mov [ebp+24], eax
151 c,                        \ xchg eax, edi
94 c,                         \ 3: pop esi
49 c, 210 c,                  \ xor edx, edx
194 c, 4 c, 0 c,              \ ret 4

\ The full link takes four bytes. LATEST points at the zero tag
\ just after it. The name length and bytes follow without padding.
: here state 16 + @ ;
: link, dup c, 256 / dup c, 256 / dup c, 256 / c, ;
: name, dup 0= ?exit
  swap dup c@ c, 1 + swap 0 dup nand + name, ;
: header token latest @ link, here latest ! 0 c, dup c,
  name, drop drop 1 state ! ;

\ Both defining words now read names through the replaceable key.
: : header ;
: code: : 0 state ! ;
