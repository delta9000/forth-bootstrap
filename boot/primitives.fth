\ The sector's colon creates a header and turns compilation on.
\ Switch back to interpretation and write machine code at HERE.
: code: : 0 state ! ;
: c, state 16 + @ c! state 16 + dup @ 1 + swap ! ;

\ EDX:EAX holds the top cell. ESI points to the next one.
\ Every call has a zero above its return address. RET 4 skips it.

\ ( addr -- byte )
code: c@
15 c, 182 c, 0 c,          \ movzx eax, byte ptr [eax]
153 c,                     \ cdq
194 c, 4 c, 0 c,           \ ret 4

\ ( x -- ) Move x beneath this word's return address and padding.
code: >r
91 c,                      \ pop ebx
89 c,                      \ pop ecx
82 c,                      \ push edx
80 c,                      \ push eax
81 c,                      \ push ecx
83 c,                      \ push ebx
173 c,                     \ lodsd
146 c,                     \ xchg eax, edx
173 c,                     \ lodsd
146 c,                     \ xchg eax, edx
194 c, 4 c, 0 c,           \ ret 4

\ ( -- x ) Save the old top and recover x from the return stack.
code: r>
131 c, 238 c, 8 c,         \ sub esi, 8
137 c, 6 c,                \ mov [esi], eax
137 c, 86 c, 4 c,          \ mov [esi+4], edx
91 c,                      \ pop ebx
89 c,                      \ pop ecx
88 c,                      \ pop eax
90 c,                      \ pop edx
81 c,                      \ push ecx
83 c,                      \ push ebx
194 c, 4 c, 0 c,           \ ret 4

\ ( a b -- product ) Add the cross terms to the high half of a_low*b_low.
code: *
145 c,                     \ xchg eax, ecx
173 c,                     \ lodsd
147 c,                     \ xchg eax, ebx
173 c,                     \ lodsd
15 c, 175 c, 193 c,        \ imul eax, ecx
15 c, 175 c, 211 c,        \ imul edx, ebx
1 c, 208 c,                \ add eax, edx
145 c,                     \ xchg eax, ecx
247 c, 227 c,              \ mul ebx
1 c, 202 c,                \ add edx, ecx
194 c, 4 c, 0 c,           \ ret 4

\ ( a b -- quotient ) Unsigned division. Shift each dividend bit
\ into EDI:EBX. A successful subtraction sets the new quotient bit.
code: /
49 c, 219 c,               \ xor ebx, ebx
49 c, 255 c,               \ xor edi, edi
106 c, 64 c,               \ push 64
89 c,                      \ pop ecx
209 c, 38 c,               \ 1: shl dword ptr [esi], 1
209 c, 86 c, 4 c,          \ rcl dword ptr [esi+4], 1
17 c, 219 c,               \ adc ebx, ebx
17 c, 255 c,               \ adc edi, edi
41 c, 195 c,               \ sub ebx, eax
25 c, 215 c,               \ sbb edi, edx
115 c, 6 c,                \ jae 2f
1 c, 195 c,                \ add ebx, eax
17 c, 215 c,               \ adc edi, edx
235 c, 2 c,                \ jmp 3f
255 c, 6 c,                \ 2: inc dword ptr [esi]
226 c, 231 c,              \ 3: loop 1b
173 c,                     \ lodsd
146 c,                     \ xchg eax, edx
173 c,                     \ lodsd
146 c,                     \ xchg eax, edx
194 c, 4 c, 0 c,           \ ret 4

\ ( x -- flag ) True is all 64 bits set.
code: 0=
9 c, 208 c,                \ or eax, edx
131 c, 248 c, 1 c,         \ cmp eax, 1
25 c, 192 c,               \ sbb eax, eax
153 c,                     \ cdq
194 c, 4 c, 0 c,           \ ret 4

\ ( a b c d e f number -- result ) Save EBP before loading argument f.
code: syscall6
85 c,                      \ push ebp
139 c, 46 c,               \ mov ebp, [esi]
139 c, 126 c, 8 c,         \ mov edi, [esi+8]
139 c, 86 c, 24 c,         \ mov edx, [esi+24]
139 c, 78 c, 32 c,         \ mov ecx, [esi+32]
139 c, 94 c, 40 c,         \ mov ebx, [esi+40]
86 c,                      \ push esi
139 c, 118 c, 16 c,        \ mov esi, [esi+16]
205 c, 128 c,              \ int 0x80
94 c,                      \ pop esi
93 c,                      \ pop ebp
131 c, 198 c, 48 c,        \ add esi, 48
153 c,                     \ cdq
194 c, 4 c, 0 c,           \ ret 4

\ ( flag -- ) A true flag skips the return into the enclosing word.
code: ?exit
9 c, 208 c,                \ or eax, edx
116 c, 3 c,                \ jz 1f
131 c, 196 c, 8 c,         \ add esp, 8
173 c,                     \ 1: lodsd
146 c,                     \ xchg eax, edx
173 c,                     \ lodsd
146 c,                     \ xchg eax, edx
194 c, 4 c, 0 c,           \ ret 4

\ Keep the BIOS drive before the library uses ARGV. Zero means
\ there is no file to open yet. INPUT still points into the disk text.
state 40 + @ 38680 !
0 state 40 + !
