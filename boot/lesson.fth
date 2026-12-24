include forth/layers.fth
create tool-output s, /out 0 c,
create lesson-source s, /src/input.c 0 c,
lesson-source dup zlen cc-prep-source-name
lesson-source cc-input-file
include tinycc/tool-compile.fth
