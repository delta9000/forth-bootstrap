\ The boot sector interprets this file first. All numbers are hex.
\ The second pass discards the vocabulary but keeps the label addresses.
clear
: and nand dup nand ;
: negate dup nand 1 + ;
: 1+ 1 + ;
: 1- 1 - ;

\ Emit from 7E00 upward. A double word comes in low cell first.
: cursor 9600 ;
7E00 cursor !
: pc cursor @ ;
: c, pc c! pc 1+ cursor ! ;
: w, pc ! pc 2 + cursor ! ;
: d, swap w, w, ;

\ The distance is measured from the end of the displacement field.
: label pc swap ! ;
: rel8, @ pc 1+ - c, ;
: rel16, @ pc 2 + - w, ;
: high FFFF swap 8000 and ?exit drop 0 ;
: rel32, @ pc 4 + - dup high d, ;

\ For a nonzero low nibble, subtracting one leaves 0 through E.
\ Only zero becomes FFFF. Stop there, otherwise pad one byte and retry.
: align16 pc F and 1- 8000 and ?exit 0 c, align16 ;
