\ SPDX-FileCopyrightText: 2023 Richard Masters <grick23@gmail.com>
\ SPDX-License-Identifier: MIT

\ Postfix x86 vocabulary for the builder kernel.
\ Operands follow Intel order. The mnemonic comes last.
\ # means immediate, @ means load, ! means store, + means disp8.
\ A 32-bit immediate takes two cells, low half then high half.
\ Numeric suffixes on memory transfers give absolute address width.
\ The processor's current mode determines width unless o-size, changes it.
\ The register words carry ModR/M mode 11. A bracketed register
\ denotes memory instead. [si] and [di] use 16-bit addressing.

: al C0 ; : cl C1 ; : dl C2 ; : bl C3 ; : ah C4 ;
: ax C0 ; : cx C1 ; : dx C2 ; : bx C3 ;
: sp C4 ; : bp C5 ; : si C6 ; : di C7 ;
: eax C0 ; : ecx C1 ; : edx C2 ; : ebx C3 ;
: esp C4 ; : ebp C5 ; : esi C6 ; : edi C7 ;
: es 0 ; : ss 2 ; : ds 3 ; : fs 4 ; : gs 5 ; : cr0 0 ;
: [si] 4 ; : [di] 5 ;
: [eax] 0 ; : [ecx] 1 ; : [edx] 2 ; : [ebx] 3 ;
: [ebp] 5 ; : [esi] 6 ; : [edi] 7 ;

\ An instruction has at most one memory operand. Save its displacement
\ until the opcode and ModR/M byte have been emitted. The same byte slot
\ holds a scale-index-base byte for indexed addressing.
: offset-lo 95F0 ;  : offset-hi 95F2 ;
: +off offset-lo ! 40 + ;
: [16] offset-lo ! 6 ;
: [32] offset-hi ! offset-lo ! 5 ;
: sib swap 7 and 8 * + + offset-lo ! 4 ;
: index1 0 sib ;  : index8 C0 sib ;
: disp, offset-lo @ c, ;
: addr16, offset-lo @ w, ;
: addr32, offset-lo @ offset-hi @ d, ;

\ Hold a two-cell immediate across encoding of the operands.
: imm-lo 95F4 ;  : imm-hi 95F6 ;
: save# imm-hi ! imm-lo ! ;
: imm32, imm-lo @ imm-hi @ d, ;
: reg-no 7 and ;
: reg-op, swap reg-no + c, ;
: modrm, reg-no 8 * + c, ;
: load-rm, swap modrm, ;

\ Prefixes and implicit operands
: es:, 26 c, ;  : o-size, 66 c, ;  : rep, F3 c, ;
: cli, FA c, ;  : sti, FB c, ;  : cld, FC c, ;  : std, FD c, ;
: ret, C3 c, ;  : retf, CB c, ;  : iret, CF c, ;
: int, CD c, c, ;
: movsb, A4 c, ;  : movsw, A5 c, ;
: stosb, AA c, ;  : stosd, AB c, ;  : lodsb, AC c, ;

\ Stack operations
: push, 50 reg-op, ;  : pop, 58 reg-op, ;
: push8#, 6A c, c, ;  : push16#, 68 c, w, ;
: push-sreg, 8 * 6 + c, ;  : pop-sreg, 8 * 7 + c, ;
: pusha, 60 c, ;  : popa, 61 c, ;
: pushf, 9C c, ;  : popf, 9D c, ;

\ Short, near and far control transfers. A far pointer takes the
\ segment or selector first, then the offset.
: jc, 72 c, rel8, ;  : jz, 74 c, rel8, ;  : jnz, 75 c, rel8, ;
: jbe, 76 c, rel8, ;  : ja, 77 c, rel8, ;
: jl, 7C c, rel8, ;  : jle, 7E c, rel8, ;  : jg, 7F c, rel8, ;
: jcxz, E3 c, rel8, ;  : jmp8, EB c, rel8, ;
: call16, E8 c, rel16, ;  : call32, E8 c, rel32, ;
: jmp16, E9 c, rel16, ;  : jmp32, E9 c, rel32, ;
: call-far16, 9A c, w, w, ;
: jmp-far16, EA c, w, w, ;
: jmp-far32, EA c, d, w, ;

\ Descriptor tables and special registers
: system, 0F c, 1 c, ;
: sgdt, system, 0 modrm, addr16, ;
: lgdt, system, 2 modrm, addr16, ;
: lidt16, system, 3 modrm, addr16, ;
: lidt32, system, 3 modrm, addr32, ;
: mov-sreg, 8E c, load-rm, ;
: mov-cr@, 0F c, 20 c, modrm, ;
: mov-cr!, 0F c, 22 c, load-rm, ;

\ Data movement. With no @ or !, MOV accepts a register destination.
: mov, 89 c, modrm, ;  : mov!, mov, ;  : mov@, 8B c, load-rm, ;
: movb, 88 c, modrm, ;  : movb!, movb, ;  : movb@, 8A c, load-rm, ;
: mov@+, mov@, disp, ;  : mov!+, mov!, disp, ;
: mov@-sib, mov@, disp, ;  : mov!-sib, mov!, disp, ;
: movb@-sib, movb@, disp, ;
: mov@16, mov@, addr16, ;  : mov!16, mov!, addr16, ;
: mov@32, mov@, addr32, ;  : mov!32, mov!, addr32, ;
: movb@16, movb@, addr16, ;  : movb!16, movb!, addr16, ;
: movzx-b, 0F c, B6 c, load-rm, ;
: movzx-w, 0F c, B7 c, load-rm, ;
: xchg, 87 c, load-rm, ;
: mov8#, swap B0 reg-op, c, ;
: mov16#, swap B8 reg-op, w, ;
: mov32#, save# B8 reg-op, imm32, ;
: mov-al@32, A0 c, d, ;  : mov-al!32, A2 c, d, ;
: mov-ax@16, A1 c, w, ;  : mov-ax!16, A3 c, w, ;
: mov-acc@32, A1 c, d, ;  : mov-acc!32, A3 c, d, ;
: movb!#, C6 c, swap 0 modrm, c, ;
: movb!+#, C6 c, swap 0 modrm, disp, c, ;
: movw!#, C7 c, swap 0 modrm, w, ;
: movw!+#, C7 c, swap 0 modrm, disp, w, ;
: movd!+#, save# C7 c, 0 modrm, disp, imm32, ;
: movw!32#, C7 c, swap 0 modrm, addr32, w, ;
: movd!32#, save# C7 c, 0 modrm, addr32, imm32, ;

\ Arithmetic and tests
: add, 1 c, modrm, ;  : add@, 3 c, load-rm, ;
: add@+, add@, disp, ;  : add!32, add, addr32, ;
: add-al#, 4 c, c, ;  : add-eax#, 5 c, d, ;
: or@+, B c, load-rm, disp, ;
: and-al#, 24 c, c, ;  : sub, 29 c, modrm, ;
: sub-al#, 2C c, c, ;
: xor, 31 c, modrm, ;  : xor-rm, 33 c, load-rm, ;
: cmpb, 38 c, modrm, ;  : cmp, 39 c, modrm, ;
: cmp@+, 3B c, load-rm, disp, ;
: cmp-al#, 3C c, c, ;  : cmp-ax#, 3D c, w, ;
: inc, 40 reg-op, ;  : dec, 48 reg-op, ;
: inc!, FF c, 0 modrm, ;  : inc!+, inc!, disp, ;
: inc!32, inc!, addr32, ;  : dec!+, FF c, 1 modrm, disp, ;
: imul8#, imm-lo ! 6B c, load-rm, imm-lo @ c, ;
: cmpb#, 80 c, swap 7 modrm, c, ;
: add32#, save# 81 c, 0 modrm, imm32, ;
: sub32#, save# 81 c, 5 modrm, imm32, ;
: cmp16#, 81 c, swap 7 modrm, w, ;
: add8#, 83 c, swap 0 modrm, c, ;  : or8#, 83 c, swap 1 modrm, c, ;
: and8#, 83 c, swap 4 modrm, c, ;  : sub8#, 83 c, swap 5 modrm, c, ;
: cmp8#, 83 c, swap 7 modrm, c, ;
: cmp@32-8#, 83 c, swap 7 modrm, addr32, c, ;
: testb, 84 c, modrm, ;  : test, 85 c, modrm, ;
: shrb#, C0 c, swap 5 modrm, c, ;
: ror#, C1 c, swap 1 modrm, c, ;  : shl#, C1 c, swap 4 modrm, c, ;
: testb@+#, F6 c, swap 0 modrm, disp, c, ;
: test32#, save# F7 c, 0 modrm, imm32, ;
: not, F7 c, 2 modrm, ;

\ NUL-terminated strings
: nul, 0 c, ;  : space, 20 c, ;  : '!' 21 c, ;  : '.' 2E c, ;
: '/' 2F c, ;  : '0' 30 c, ;  : '2' 32 c, ;  : '8' 38 c, ;
: ':' 3A c, ;  : 'B' 42 c, ;  : 'E' 45 c, ;  : 'O' 4F c, ;
: 'R' 52 c, ;  : 'a' 61 c, ;  : 'c' 63 c, ;  : 'd' 64 c, ;
: 'e' 65 c, ;  : 'f' 66 c, ;  : 'h' 68 c, ;  : 'i' 69 c, ;
: 'l' 6C c, ;  : 'n' 6E c, ;  : 'o' 6F c, ;  : 'r' 72 c, ;
: 's' 73 c, ;  : 't' 74 c, ;  : 'u' 75 c, ;  : 'v' 76 c, ;
: 'w' 77 c, ;

\ Fixed memory addresses and BIOS constants.
\ Values above FFFF leave two cells, low half first.
: k-real-stack 7B00 ;
: k-saved-esp 7B04 ;
: k-saved-eax 7B08 ;
: k-saved-edx 7B14 ;
: k-smap 4150 534D ;
: k-idt-base 0 1 ;
: k-timer-vector 40 1 ;
: k-syscall-vector 400 1 ;
: k-map-size 800 1 ;
: k-map-data 804 1 ;
: k-proc-table 0 2 ;
: k-exit-status 18 2 ;
: k-cwd 100 2 ;
: k-proc-files 200 2 ;
: k-file-offset 204 2 ;
: k-fd4 220 2 ;
: k-first-proc 1000 2 ;
: k-first-esp 1008 2 ;
: k-disk-buffer 0 4 ;
: k-disk-seg-off 0 4000 ;
: k-path-buffer 0 5 ;
: k-names 0 20 ;
: k-map-name C00 20 ;
: k-seed-name 1000 20 ;
: k-files 0 100 ;
: k-stdin-offset 4 100 ;
: k-length-field 8 100 ;
: k-map-address 34 100 ;
: k-map-length 38 100 ;
: k-seed-address 44 100 ;
: k-program 0 4D0 ;
: k-program-tail 1 4D0 ;
: k-argument 400 4D0 ;
: k-protected-stack 0 800 ;
: k-image-base 8000 804 ;
: k-stdin-sector AF ;    \ The first command record is at disk sector 175.

\ Each label names one cell for the assembled address.
: k-kernel-entry 9200 ;
: k-setcs 9202 ;
: k-console-putc-16 9204 ;
: k-regular 9206 ;
: k-console-put-hex-16 9208 ;
: k-alpha1 920A ;
: k-print1 920C ;
: k-alpha2 920E ;
: k-print2 9210 ;
: k-boot-drive 9212 ;
: k-addr-packet 9214 ;
: k-num-sectors-bios 9216 ;
: k-dest-offset 9218 ;
: k-dest-segment 921A ;
: k-starting-lba 921C ;
: k-end-addr-packet 921E ;
: k-read-sectors-16 9220 ;
: k-read-one-loop 9222 ;
: k-read-error 9224 ;
: k-read-debug 9226 ;
: k-write-sectors-16 9228 ;
: k-write-one-loop 922A ;
: k-write-error 922C ;
: k-write-debug 922E ;
: k-gdt-start 9230 ;
: k-gdt-code32 9232 ;
: k-gdt-data32 9234 ;
: k-gdt-code16 9236 ;
: k-gdt-data16 9238 ;
: k-gdt-locator 923A ;
: k-saved-gdt-locator 923C ;
: k-kernel-main 923E ;
: k-check-a20-exit 9242 ;
: k-init-no-a20 9246 ;
: k-e820lp 9248 ;
: k-jmpin 924A ;
: k-notext 924C ;
: k-skipent 924E ;
: k-e820f 9250 ;
: k-failed 9252 ;
: k-setup-32bit 9254 ;
: k-setup-int-handlers 9256 ;
: k-before-userspace 9258 ;
: k-stub-interrupt-handler 925A ;
: k-have-userspace 925C ;
: k-idt-locator-32 925E ;
: k-init-a20 9260 ;
: k-enter-16bit-real 9262 ;
: k-setup-16bit 9264 ;
: k-real-mode 9266 ;
: k-enter-no-a20 9268 ;
: k-idt-locator-16 926A ;
: k-resume-32bit-mode 926C ;
: k-exit-no-a20 926E ;
: k-restore-32bit 9270 ;
: k-console-putc 9272 ;
: k-console-put-hex 9274 ;
: k-console-puts 9276 ;
: k-puts-loop 9278 ;
: k-end-puts-loop 927A ;
: k-read-sectors 927C ;
: k-write-sectors 927E ;
: k-reboot 9280 ;
: k-syscall-interrupt-handler 9282 ;
: k-check-fork 9284 ;
: k-check-read 9286 ;
: k-check-write 9288 ;
: k-check-open 928A ;
: k-check-close 928C ;
: k-check-waitpid 928E ;
: k-check-execve 9290 ;
: k-check-chdir 9292 ;
: k-check-lseek 9294 ;
: k-check-brk 9296 ;
: k-check-access 9298 ;
: k-check-mkdir 929A ;
: k-check-wait4 929C ;
: k-check-getcwd 929E ;
: k-syscall-ok 92A0 ;
: k-next-filenum 92A2 ;
: k-next-file-address 92A4 ;
: k-handle-syscall-open 92A6 ;
: k-end-loop 92A8 ;
: k-find-slash-loop 92AA ;
: k-after-dir-lookup 92AC ;
: k-open-read 92AE ;
: k-syscall-open-finish 92B0 ;
: k-find-slot-loop 92B2 ;
: k-got-slot 92B4 ;
: k-open-finish-fail 92B6 ;
: k-handle-syscall-close 92B8 ;
: k-absolute-path 92BA ;
: k-strcpy-cwd-loop 92BC ;
: k-strcpy-path-arg 92BE ;
: k-strcpy-path 92C0 ;
: k-strcpy-path-loop 92C2 ;
: k-ok-path-char 92C4 ;
: k-skip-extra-slash 92C6 ;
: k-maybe-strip-ending-slash 92C8 ;
: k-handle-dots 92CA ;
: k-handle-dots-loop 92CC ;
: k-find-slash 92CE ;
: k-found-slash 92D0 ;
: k-dot-or-dotdot 92D2 ;
: k-remove-parent 92D4 ;
: k-copy 92D6 ;
: k-remove-slashdot 92D8 ;
: k-not-ending-slashdot 92DA ;
: k-copy-over-slashdot 92DC ;
: k-absolute-path-finish 92DE ;
: k-abs-path-done 92E0 ;
: k-find-file 92E2 ;
: k-checkfile 92E4 ;
: k-not-found 92E6 ;
: k-find-file-finish 92E8 ;
: k-fd-to-file-index 92EA ;
: k-handle-syscall-read 92EC ;
: k-nonzero-read 92EE ;
: k-nextchar 92F0 ;
: k-read-next-sector 92F2 ;
: k-getchar 92F4 ;
: k-read-memfile 92F6 ;
: k-syscall-read-loop 92F8 ;
: k-syscall-read-finish 92FA ;
: k-handle-syscall-brk 92FC ;
: k-init-loop 92FE ;
: k-init-done 9300 ;
: k-get-brk 9302 ;
: k-handle-syscall-write 9304 ;
: k-std-loop 9306 ;
: k-write-memfile 9308 ;
: k-write-loop 930A ;
: k-skip-lengthen 930C ;
: k-syscall-write-finish 930E ;
: k-next-save-process-address 9310 ;
: k-handle-syscall-fork 9312 ;
: k-next-process-num 9314 ;
: k-handle-syscall-execve 9316 ;
: k-not-first-process 9318 ;
: k-forked 931A ;
: k-prepare-stack 931C ;
: k-push-env-loop 931E ;
: k-end-env-loop 9320 ;
: k-countloop 9322 ;
: k-push-args 9324 ;
: k-push-args-loop 9326 ;
: k-copy-cwd-loop 9328 ;
: k-program-header-loop 932A ;
: k-record-process-address 932C ;
: k-after-new-process 932E ;
: k-handle-syscall-chdir 9330 ;
: k-chdir-ok 9332 ;
: k-chdir-loop 9334 ;
: k-add-slash 9336 ;
: k-chdir-finish 9338 ;
: k-handle-syscall-exit 933A ;
: k-not-first 933C ;
: k-handle-syscall-waitpid 933E ;
: k-handle-syscall-lseek 9340 ;
: k-seek-cur 9342 ;
: k-seek-set 9344 ;
: k-seek-end 9346 ;
: k-handle-syscall-access 9348 ;
: k-access-error-exit 934A ;
: k-handle-syscall-mkdir 934C ;
: k-open-error-exit 934E ;
: k-handle-syscall-getcwd 9350 ;
: k-copy-cwd 9352 ;
: k-getcwd-cleanup 9354 ;
: k-strcmp 9356 ;
: k-check-byte 9358 ;
: k-strcmp-finish 935A ;
: k-io-char 935C ;
: k-read 935E ;
: k-read-finish 9360 ;
: k-write 9362 ;
: k-string-src 9364 ;
: k-src 9366 ;
: k-parse-count-loop 9368 ;
: k-got-count 936A ;
: k-src-args-zeroloop 936C ;
: k-get-filename-loop 936E ;
: k-got-filename 9370 ;
: k-read-write-loop 9372 ;
: k-src-finish 9374 ;
: k-cmd-args 9376 ;
: k-cmd-env 9378 ;
: k-handle-other-command 937A ;
: k-clear-args 937C ;
: k-other-args-zeroloop 937E ;
: k-get-program-name 9380 ;
: k-got-program-name 9382 ;
: k-get-argument1-loop 9384 ;
: k-got-argument1 9386 ;
: k-enable-flush 9388 ;
: k-flush-disk 938A ;
: k-error-exit 938C ;
: k-ok-flush 938E ;
: k-shift-loop 9390 ;
: k-sector-loop 9392 ;
: k-str-build-finished 9394 ;
: k-str-error-no-writes 9396 ;
: k-str-dev-hda 9398 ;
: k-str-e820 939A ;
: k-internalshell 939C ;
: k-no-e820 939E ;
: k-stage2-stdin 93A0 ;
: k-after-set-stdin 93A2 ;
: k-process-command 93A4 ;
: k-check-src-command 93A6 ;
: k-handle-src-command 93A8 ;
: k-check-flush-command 93AA ;
: k-handle-flush-command 93AC ;
: k-call-handle-other-command 93AE ;
: k-build-finished 93B0 ;
: k-shell-reboot 93B2 ;
: k-seed-forth 93B4 ;

\ A selector is the offset of its descriptor in the GDT.
: k-code32 k-gdt-code32 @ k-gdt-start @ - ;
: k-data32 k-gdt-data32 @ k-gdt-start @ - ;
: k-code16 k-gdt-code16 @ k-gdt-start @ - ;
: k-data16 k-gdt-data16 @ k-gdt-start @ - ;
