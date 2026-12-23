\ test-020-cc-arena.fth — smoke test for cc-alloc, bytes-eq and lookup.
\ Run by ./test.sh after the library and 020: 0 = pass, 255 = fail.
\
\ Pattern matches test-010-lib.fth: the first test seeds an accumulator, every
\ subsequent test ANDs its boolean in.  The trailing `0= die` turns
\ acc=-1 into exit code 0 and acc=0 into exit code 255.

\ cc-alloc rounds the size, preserving the base address modulo 8.
\ A 9-byte request takes 16 bytes. The next allocation starts there
\ and leaves the first cell intact.
[lit] 9 cc-alloc                                 ( a1 )
[lit] 42 over !                                  \ store 42 at a1
[lit] 8 cc-alloc                                 ( a1 a2 )
[lit] 99 over !                                  \ write in the second block
2dup <>                                          ( a1 a2 f1 )
>r                                               ( a1 a2  R-f1 )
2dup swap [lit] 16 + =                           ( a1 a2 f2 )
r> and >r                                        ( a1 a2  R-f1andf2 )
swap @ [lit] 42 =                                ( a2 f3 )
r> and                                           ( a2 acc )
swap [lit] 8 + cc-arena-ptr @ = and              ( acc )

\ ----- bytes-eq: matching buffers -----
\ Allocate two 4-byte regions, fill both with "ABCD", compare.
[lit] 4 cc-alloc                                  ( acc bufM )
dup [lit] 65 swap c!                              \ buf[0] = 'A'
dup [lit] 1 + [lit] 66 swap c!                    \ buf[1] = 'B'
dup [lit] 2 + [lit] 67 swap c!                    \ buf[2] = 'C'
dup [lit] 3 + [lit] 68 swap c!                    \ buf[3] = 'D'
[lit] 4 cc-alloc                                  ( acc bufM bufN )
dup [lit] 65 swap c!
dup [lit] 1 + [lit] 66 swap c!
dup [lit] 2 + [lit] 67 swap c!
dup [lit] 3 + [lit] 68 swap c!
\ stack: ( acc bufM bufN ) — both filled with "ABCD"
[lit] 4 bytes-eq                                  ( acc f-match )
and                                                ( acc' )

\ ----- bytes-eq: mismatched buffers -----
\ "ABCD" vs "ABCc" — last byte different.  bytes-eq returns 0; 0= → -1.
[lit] 4 cc-alloc                                  ( acc bufP )
dup [lit] 65 swap c!
dup [lit] 1 + [lit] 66 swap c!
dup [lit] 2 + [lit] 67 swap c!
dup [lit] 3 + [lit] 68 swap c!                    \ "ABCD"
[lit] 4 cc-alloc                                  ( acc bufP bufQ )
dup [lit] 65 swap c!
dup [lit] 1 + [lit] 66 swap c!
dup [lit] 2 + [lit] 67 swap c!
dup [lit] 3 + [lit] 99 swap c!                    \ "ABCc" (last byte 'c'=99)
[lit] 4 bytes-eq 0=                               ( acc f-mismatch )
and                                                ( acc' )

\ ----- bytes-eq: zero-length is trivially equal -----
\ Pass any addresses with u=0 — should return -1 immediately.
[lit] 4 cc-alloc dup                              ( acc a a )
[lit] 0 bytes-eq                                  ( acc f )
and                                                ( acc' )

\ ----- lookup after the library redirects find to its hash table -----
\ Read LAST_FOUND inside the word, before the interpreter looks up
\ another token.  The immediate bit on ; must leave its distance intact.
: header-of  ' drop latest 16 + @ ;
header-of ; fh-prev header-of state = and
\ The name dup now selects the newer definition.  The original xt
\ still follows its tag, length and three letters.
seed-dup [lit] 5 - fh-prev 0= and

\ The newer definition wins.  Its full link still reaches the older one.
: sample ;
latest @
: sample ; immediate
header-of sample dup latest @ = >r
fh-prev = r> and and

\ ----- exit with derived code -----
0= die
