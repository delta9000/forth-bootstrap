\ Additional i386 words used by the ELF. [esp] needs a SIB byte even
\ for a plain displacement. Its scale is 1 and index 4 means no index.
: ch C5 ;  : [esp] 4 ;
: mov@-esp+, mov@, 24 c, disp, ;
: movb!+, movb!, disp, ;
: movb!-sib, movb!, disp, ;
: movw!-sib#, C7 c, swap 0 modrm, disp, w, ;
: movzx-b+, movzx-b, disp, ;
: lea+, 8D c, load-rm, disp, ;
: xchg-eax, 90 reg-op, ;
: xchg+, xchg, disp, ;
: push@, FF c, 6 modrm, ;
: call*, FF c, 2 modrm, ;
: ret#, C2 c, w, ;
: jae, 73 c, rel8, ;
: js, 78 c, rel8, ;
: loop, E2 c, rel8, ;
: jecxz, E3 c, rel8, ;

: adc, 11 c, modrm, ;
: adc!+, adc, disp, ;
: sbb, 19 c, modrm, ;
: and, 21 c, modrm, ;
: and!+, and, disp, ;
: or, 9 c, modrm, ;
: not!+, not, disp, ;
: mul, F7 c, 4 modrm, ;
: imul, F c, AF c, load-rm, ;
: shl1, D1 c, 4 modrm, ;
: shr1, D1 c, 5 modrm, ;
: rcl1!+, D1 c, 2 modrm, disp, ;
: add!+-8#, 83 c, swap 0 modrm, disp, c, ;
: testb@#, F6 c, swap 0 modrm, c, ;
: cdq, 99 c, ;   : lodsd, AD c, ;
: movsd, A5 c, ; : cmpsb, A6 c, ;
: stosw, o-size, stosd, ;

\ Label slots hold assembly addresses. Only the stored ELF pointers
\ use the virtual address at which Linux loads the executable.
: f-program      9000 ;  : f-start        9002 ;  : f-raised       9004 ;
: f-interpret    9006 ;  : f-execute      9008 ;  : f-no-file      900A ;
: f-eof          900C ;  : f-bye          900E ;  : f-compile      9010 ;
: f-emit         9012 ;  : f-advance      9014 ;  : f-again        9016 ;
: f-number       9018 ;  : f-digit        901A ;  : f-unknown      901C ;
: f-fatal        901E ;  : f-dpush        9020 ;  : f-drop         9022 ;
: f-drop-ret     9024 ;  : f-div-step     9026 ;  : f-fits         9028 ;
: f-keep         902A ;  : f-extend       902C ;  : f-key          902E ;
: f-token        9030 ;  : f-read         9032 ;  : f-token-end    9034 ;
: f-comment      9036 ;  : f-restart      9038 ;  : f-token-next   903A ;
: f-token-ret    903C ;  : f-store-char   903E ;  : f-find         9040 ;
: f-find-next    9042 ;  : f-back         9044 ;  : f-done         9046 ;
: f-sys-ext      9048 ;  : f-sys-ret      904A ;  : f-colon-tag    904C ;
: f-end          904E ;

: k-seed-length f-end @ k-seed-forth @ - ;
: f-offset @ k-seed-forth @ - ;
: f-addr f-offset 8000 + 804 ;
: f-base 8000 804 ;
: f-state 9000 805 ;
: f-var 9000 + 805 ;
: f-arena A000 805 ;
: f-limit 8000 A04 ;
: f-size, w, 0 w, ;

\ Each quoted character emits one byte. f-head, records this header's
\ distance from the last, doubles it and adds the immediate flag.
\ f-code writes back the length once the name is complete.
: '*' 2A c, ;  : '+' 2B c, ;  : '6' 36 c, ;  : ';' 3B c, ;
: '=' 3D c, ;  : '>' 3E c, ;  : '@' 40 c, ;  : 'F' 46 c, ;
: 'L' 4C c, ;  : 'k' 6B c, ;  : 'p' 70 c, ;  : 'y' 79 c, ;
: f-prev 91E2 ;
: f-head, pc f-prev @ - 2 * + pc f-prev ! c, 0 c, ;
: f-word 0 f-head, ;
: f-immediate 1 f-head, ;
: f-code pc f-prev @ - 2 - f-prev @ 1+ c! ;
