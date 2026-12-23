\ At power-on the boot sector zeroes the label slots and this flag.
\ Reread the same source once. All forward addresses are now known.
: second 9602 ;
: resolve second @ ?exit 1 second ! 1 seek ;
resolve
7E00 go
