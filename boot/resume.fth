\ The compiler redirects some library words to faster code in its job
\ arena. The kernel clears that arena between jobs. Undo the redirects
\ before using any word that could still jump there.
\
\ One log entry holds two cells, the address and the original eight
\ bytes. A native! writes five bytes. Undo in reverse order in case a
\ word was patched twice. The log at B008 has room for 255 entries.
: used $B000 ;
: slot $B008 used @ + ;
0 used !

: remember
  used @ 4080 = if, 3 die then,
  dup slot !  @ slot 8 + !
  used @ 16 + used ! ;
: apply-patch native! ;
: native!  >r dup remember r> apply-patch ;

\ Leave the words on this path unpatched. Only the sector's own +
\ does arithmetic here. Even 1- might still jump into cleared code.
: unpatch
  used @ 0= ?exit
  used @ -16 + used !
  slot 8 + @  slot @ !
  unpatch ;

\ A job can also redirect the library's deferred literal compiler.
' push-imm64, constant default-literal
' compile-literal defer-code-size + constant literal-hook
\ Both ends of this redirect live in the resident dictionary.
\ Like key, the token error handler switches when files become usable.
' too-long constant overflow-xt
' unknown constant unknown-xt
variable runs
: resume
  unpatch
  default-literal literal-hook !
  $9710 @ latest !
  $805A000 here-addr !
  0 include-depth !
  1 arg 0 0 open dup 0< if, 1 die then, input !
  overflow-xt unknown-xt apply-patch
  runs @ 1+ runs !
  start-files
  interpret ;

\ The kernel jumps here with argc on the stack and argv just above.
code: enter
c{ BE 00 90 05 08 }              \ mov esi, 0x8059000
c{ 8D 44 24 04 }                 \ lea eax, [esp+4]
c{ 89 46 28 }                    \ mov [esi+40], eax
c{ 31 C0 }                       \ xor eax, eax
c{ 99 }                          \ cdq
] resume [

\ File 4 exposes the resident dictionary to the exporter. Its last
\ cell points to the newest header so a reader can follow the links.
\ The kernel reads the first two fields as adjacent 32-bit pointers.
' enter $9700 !
latest @ $9710 !
latest @ ,
here $9704 !
