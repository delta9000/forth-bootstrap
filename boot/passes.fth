\ Mark the current input position after the interpreter consumes mark.
\ The second pass rereads only the kernel. Keep the assembler, its label
\ cells and every word compiled since the sector started.
: source-start $9730 ;
: second $9738 ;
0 second !
: resolve second @ ?exit 1 second ! $7E00 cursor ! source-start @ input ! ;
: mark input @ source-start ! ;
mark
