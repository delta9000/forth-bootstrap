: twice dup + ;
: times5 dup twice twice + ;
: times10 times5 twice ;
: negate dup nand 1 + ;

\ Reading one byte later divides by 256. Zero the extra byte.
0 4104 c!
: high-byte 4096 ! 4097 @ ;

\ For even n from 0 to 98, 26*n / 256 rounds down to n / 10.
: tens dup times5 times5 + high-byte ;

\ The last VGA row alternates ASCII bytes with color bytes.
: row24 757504 ;
: show
  dup tens dup 48 + row24 c!
  times10 negate + 48 + row24 2 + c! ;

21 twice show
