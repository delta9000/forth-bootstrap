\ tinycc/tool-compile.fth -- the driver that compiles one program against
\ M2libc: a source-preparation tool, kaem, or a test.
\
\ The caller is tinycc/jobs/tool.fth, tinycc/jobs/build-kaem.fth or
\ tests/cc/job.fth.  Each loads forth/layers.fth, defines tool-output
\ to return the NUL-terminated output path, gives the unit's name to
\ cc-prep-source-name for quoted includes and lists the C inputs with
\ cc-input-file.  This driver uses M2libc's include paths and writes
\ an executable (0755) so the first tools can run before we have chmod.
[lit] 8388608 cc-arena-map
create tool-include s, vendor/stage0-posix/M2libc
tool-include [lit] 26 cc-prep-add-include
create tool-include-stage0 s, vendor/stage0-posix
tool-include-stage0 [lit] 19 cc-prep-add-include
variable tool-fd
variable tool-pointer
variable tool-count
: tool-write-output
  tool-output [lit] 577 [lit] 493 open
  dup 0< if, [lit] 121 die then, tool-fd !
  cc-out-buf tool-pointer ! cc-out-pos @ tool-count !
  begin, tool-count @ while,
    tool-fd @ tool-pointer @ tool-count @ write
    dup 0< if, [lit] 122 die then,
    dup 0= if, [lit] 123 die then,
    dup tool-pointer +! tool-count @ swap - tool-count !
  repeat,
  tool-fd @ close if, [lit] 124 die then, ;
: tool-main
  cc-load-files cc-preprocess cc-out-init cc-globals-init
  cc-emit-elf-header cc-native-program cc-finalize-globals cc-finalize-elf
  tool-write-output bye ;
tool-main
