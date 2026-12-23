\ Inputs and constants are hexadecimal. Print 00 through 99 in decimal.
: twice dup + ;
: and nand dup nand ;
: digit 30 + emit ;

\ Stack is remainder, tens. Stop when remainder - A is negative.
: tens
  over A - 8000 and ?exit
  1 + swap A - swap tens ;
: show 0 tens digit digit D emit A emit 20 emit ;

15 twice show

\ Jump to CLI, HLT in the sector. See the end of fail in sector.s.
7CB0 go
