\ The library is complete. The assembler can now use its arithmetic,
\ control flow, eight-byte cells and $ prefix for hexadecimal numbers.
: negate 0 swap - ;

\ The kernel has its own output cursor. An unaligned word writes exactly
\ two bytes. The x86 vocabulary supplies 32-bit operands low half first.
: cursor $9820 ;
$7E00 cursor !
: pc cursor @ ;
: c, pc c! pc 1+ cursor ! ;
: w, dup c, 256 / c, ;
: d, swap w, w, ;

\ Relative offsets count from the end of the displacement field.
: label pc swap ! ;
: rel8, @ pc 1+ - c, ;
: rel16, @ pc 2 + - w, ;
: rel32, @ pc 4 + - dup 65536 / d, ;
: align16 pc 15 and 0= ?exit 0 c, align16 ;
