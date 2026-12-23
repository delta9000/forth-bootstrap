\ One byte at a time, with a scratch byte above the token buffer.
: emit  state 400 + c!  1 state 400 + 1 0 0 0 4 syscall6 drop ;
: digit  48 + emit ;
: -  dup nand 1 + + ;
: twice  dup + ;

\ Print the tens digit. Subtract ten times that digit to get the units.
21 twice
dup 10 / dup digit
10 * - digit
10 emit
