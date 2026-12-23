\ tinycc/jobs/build-kaem.fth -- compile kaem on the first Forth run.
\ The seed reads the library and this job together in /boot/start.fth.
\ The resident Forth already has the library, so its file holds just
\ this job.  Later runs must stop here if the job in argument 2 returns.
: boot-only  2 arg if, bye then, ; boot-only
include forth/layers.fth

\ boot-string ( "text" -- zaddr )  Keep the next token with its NUL.
: boot-string  here s, 0 c, ;
boot-string /x86/bin/kaem constant tool-output

\ Read the same unit as tinycc/build-tools.sh.  The last file gives
\ the directory for quoted includes.
boot-string tinycc/m2libc-native.c cc-input-file
boot-string tinycc/m2libc-kaem.c cc-input-file
boot-string vendor/mescc-tools/Kaem/variable.c cc-input-file
boot-string vendor/mescc-tools/Kaem/kaem_globals.c cc-input-file
boot-string vendor/mescc-tools/Kaem/kaem.c
dup cc-input-file dup zlen cc-prep-source-name
include tinycc/tool-compile.fth
