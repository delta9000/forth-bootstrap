\ execve reads consecutive four-byte pointers. Each ! stores a pointer
\ and four zero bytes, so the list always ends with a null pointer.
create args 12 4 * allot
variable next-arg
args next-arg !
: arg,  here s, 0 c, next-arg @ ! 4 next-arg +! ;
arg, /tcc
arg, -nostdlib arg, -static arg, -o arg, /out
arg, /crt1.o arg, /crti.o arg, /answer.c
arg, /libc.a arg, /libtcc1.a arg, /crtn.o
args ptr@ args next-arg @ 0 0 0 11 syscall6
1 die
