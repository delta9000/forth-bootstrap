\ The same job runs twice. Its table is fresh each time, but runs
\ belongs to the dictionary the sector built before starting the kernel.
: twice dup + ;
create answers  21 twice ,  22 twice ,
runs @ 1- answers cell[] @

\ Print the tens digit, then subtract its contribution to get the units.
: print-digit 48 + emit ;
dup 10 / dup print-digit
10 * - print-digit
10 emit
