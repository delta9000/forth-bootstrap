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

: al $C0 ; : cl $C1 ; : dl $C2 ; : bl $C3 ; : ah $C4 ;
: ax $C0 ; : cx $C1 ; : dx $C2 ; : bx $C3 ;
: sp $C4 ; : bp $C5 ; : si $C6 ; : di $C7 ;
: eax $C0 ; : ecx $C1 ; : edx $C2 ; : ebx $C3 ;
: esp $C4 ; : ebp $C5 ; : esi $C6 ; : edi $C7 ;
: es $0 ; : ss $2 ; : ds $3 ; : fs $4 ; : gs $5 ; : cr0 $0 ;
: [si] $4 ; : [di] $5 ;
: [eax] $0 ; : [ecx] $1 ; : [edx] $2 ; : [ebx] $3 ;
: [ebp] $5 ; : [esi] $6 ; : [edi] $7 ;

\ An instruction has at most one memory operand. Save its displacement
\ until the opcode and ModR/M byte have been emitted. The same byte slot
\ holds a scale-index-base byte for indexed addressing.
: offset-lo $9800 ;  : offset-hi $9808 ;
: +off offset-lo ! $40 + ;
: [16] offset-lo ! $6 ;
: [32] offset-hi ! offset-lo ! $5 ;
: sib swap $7 and $8 * + + offset-lo ! $4 ;
: index1 $0 sib ;  : index8 $C0 sib ;
: disp, offset-lo @ c, ;
: addr16, offset-lo @ w, ;
: addr32, offset-lo @ offset-hi @ d, ;

\ Hold a two-cell immediate across encoding of the operands.
: imm-lo $9810 ;  : imm-hi $9818 ;
: save# imm-hi ! imm-lo ! ;
: imm32, imm-lo @ imm-hi @ d, ;
: reg-no $7 and ;
: reg-op, swap reg-no + c, ;
\ The register number belongs in bits 3..5. cell[] computes 8*i + base.
: modrm, reg-no swap cell[] c, ;
: load-rm, swap modrm, ;

\ Prefixes and implicit operands
: es:, $26 c, ;  : o-size, $66 c, ;  : rep, $F3 c, ;
: cli, $FA c, ;  : sti, $FB c, ;  : cld, $FC c, ;  : std, $FD c, ;
: ret, $C3 c, ;  : retf, $CB c, ;  : iret, $CF c, ;
: int, $CD c, c, ;
: movsb, $A4 c, ;  : movsw, $A5 c, ;
: stosb, $AA c, ;  : stosd, $AB c, ;  : lodsb, $AC c, ;

\ Stack operations
: push, $50 reg-op, ;  : pop, $58 reg-op, ;
: push8#, $6A c, c, ;  : push16#, $68 c, w, ;
: push-sreg, $8 * $6 + c, ;  : pop-sreg, $8 * $7 + c, ;
: pusha, $60 c, ;  : popa, $61 c, ;
: pushf, $9C c, ;  : popf, $9D c, ;

\ Short, near and far control transfers. A far pointer takes the
\ segment or selector first, then the offset.
: jc, $72 c, rel8, ;  : jz, $74 c, rel8, ;  : jnz, $75 c, rel8, ;
: jbe, $76 c, rel8, ;  : ja, $77 c, rel8, ;
: jl, $7C c, rel8, ;  : jle, $7E c, rel8, ;  : jg, $7F c, rel8, ;
: jcxz, $E3 c, rel8, ;  : jmp8, $EB c, rel8, ;
: call16, $E8 c, rel16, ;  : call32, $E8 c, rel32, ;
: jmp16, $E9 c, rel16, ;  : jmp32, $E9 c, rel32, ;
: call-far16, $9A c, w, w, ;
: jmp-far16, $EA c, w, w, ;
: jmp-far32, $EA c, d, w, ;

\ Descriptor tables and special registers
: system, $0F c, $1 c, ;
: sgdt, system, $0 modrm, addr16, ;
: lgdt, system, $2 modrm, addr16, ;
: lidt16, system, $3 modrm, addr16, ;
: lidt32, system, $3 modrm, addr32, ;
: mov-sreg, $8E c, load-rm, ;
: mov-cr@, $0F c, $20 c, modrm, ;
: mov-cr!, $0F c, $22 c, load-rm, ;

\ Data movement. With no @ or !, MOV accepts a register destination.
: mov, $89 c, modrm, ;  : mov!, mov, ;  : mov@, $8B c, load-rm, ;
: movb, $88 c, modrm, ;  : movb!, movb, ;  : movb@, $8A c, load-rm, ;
: mov@+, mov@, disp, ;  : mov!+, mov!, disp, ;
: mov@-sib, mov@, disp, ;  : mov!-sib, mov!, disp, ;
: movb@-sib, movb@, disp, ;
: mov@16, mov@, addr16, ;  : mov!16, mov!, addr16, ;
: mov@32, mov@, addr32, ;  : mov!32, mov!, addr32, ;
: movb@16, movb@, addr16, ;  : movb!16, movb!, addr16, ;
: movzx-b, $0F c, $B6 c, load-rm, ;
: movzx-w, $0F c, $B7 c, load-rm, ;
: xchg, $87 c, load-rm, ;
: mov8#, swap $B0 reg-op, c, ;
: mov16#, swap $B8 reg-op, w, ;
: mov32#, save# $B8 reg-op, imm32, ;
: mov-al@32, $A0 c, d, ;  : mov-al!32, $A2 c, d, ;
: mov-ax@16, $A1 c, w, ;  : mov-ax!16, $A3 c, w, ;
: mov-acc@32, $A1 c, d, ;  : mov-acc!32, $A3 c, d, ;
: movb!#, $C6 c, swap $0 modrm, c, ;
: movb!+#, $C6 c, swap $0 modrm, disp, c, ;
: movw!#, $C7 c, swap $0 modrm, w, ;
: movw!+#, $C7 c, swap $0 modrm, disp, w, ;
: movd!+#, save# $C7 c, $0 modrm, disp, imm32, ;
: movw!32#, $C7 c, swap $0 modrm, addr32, w, ;
: movd!32#, save# $C7 c, $0 modrm, addr32, imm32, ;

\ Arithmetic and tests
: add, $1 c, modrm, ;  : add@, $3 c, load-rm, ;
: add@+, add@, disp, ;  : add!32, add, addr32, ;
: add-al#, $4 c, c, ;  : add-eax#, $5 c, d, ;
: or@+, $B c, load-rm, disp, ;
: and-al#, $24 c, c, ;  : sub, $29 c, modrm, ;
: sub-al#, $2C c, c, ;
: xor, $31 c, modrm, ;  : xor-rm, $33 c, load-rm, ;
: cmpb, $38 c, modrm, ;  : cmp, $39 c, modrm, ;
: cmp@+, $3B c, load-rm, disp, ;
: cmp-al#, $3C c, c, ;  : cmp-ax#, $3D c, w, ;
: inc, $40 reg-op, ;  : dec, $48 reg-op, ;
: inc!, $FF c, $0 modrm, ;  : inc!+, inc!, disp, ;
: inc!32, inc!, addr32, ;  : dec!+, $FF c, $1 modrm, disp, ;
: imul8#, imm-lo ! $6B c, load-rm, imm-lo @ c, ;
: cmpb#, $80 c, swap $7 modrm, c, ;
: add32#, save# $81 c, $0 modrm, imm32, ;
: sub32#, save# $81 c, $5 modrm, imm32, ;
: cmp16#, $81 c, swap $7 modrm, w, ;
: add8#, $83 c, swap $0 modrm, c, ;  : or8#, $83 c, swap $1 modrm, c, ;
: and8#, $83 c, swap $4 modrm, c, ;  : sub8#, $83 c, swap $5 modrm, c, ;
: cmp8#, $83 c, swap $7 modrm, c, ;
: cmp@32-8#, $83 c, swap $7 modrm, addr32, c, ;
: testb, $84 c, modrm, ;  : test, $85 c, modrm, ;
: shrb#, $C0 c, swap $5 modrm, c, ;
: ror#, $C1 c, swap $1 modrm, c, ;  : shl#, $C1 c, swap $4 modrm, c, ;
: testb@+#, $F6 c, swap $0 modrm, disp, c, ;
: test32#, save# $F7 c, $0 modrm, imm32, ;
: not, $F7 c, $2 modrm, ;

\ NUL-terminated strings
: nul, $0 c, ;  : space, $20 c, ;  : '!' $21 c, ;  : '.' $2E c, ;
: '/' $2F c, ;  : '0' $30 c, ;  : '2' $32 c, ;  : '8' $38 c, ;
: ':' $3A c, ;  : 'B' $42 c, ;  : 'E' $45 c, ;  : 'O' $4F c, ;
: 'R' $52 c, ;  : 'a' $61 c, ;  : 'c' $63 c, ;  : 'd' $64 c, ;
: 'e' $65 c, ;  : 'f' $66 c, ;  : 'h' $68 c, ;  : 'i' $69 c, ;
: 'l' $6C c, ;  : 'n' $6E c, ;  : 'o' $6F c, ;  : 'r' $72 c, ;
: 's' $73 c, ;  : 't' $74 c, ;  : 'u' $75 c, ;  : 'v' $76 c, ;
: 'w' $77 c, ;

\ Fixed memory addresses and BIOS constants.
\ Values above FFFF leave two cells, low half first.
: k-real-stack $7B00 ;
: k-saved-esp $7B04 ;
: k-saved-eax $7B08 ;
: k-saved-edx $7B14 ;
: k-smap $4150 $534D ;
: k-idt-base $0 $1 ;
: k-timer-vector $40 $1 ;
: k-syscall-vector $400 $1 ;
: k-map-size $800 $1 ;
: k-map-data $804 $1 ;
: k-proc-table $0 $2 ;
: k-exit-status $18 $2 ;
: k-cwd $100 $2 ;
: k-proc-files $200 $2 ;
: k-file-offset $204 $2 ;
: k-fd4 $220 $2 ;
: k-first-proc $1000 $2 ;
: k-first-esp $1008 $2 ;
: k-resident-entry $9700 $0 ;
: k-resident-end $9704 $0 ;
: k-resident-base $0 $3 ;
: k-disk-buffer $0 $4 ;
: k-disk-seg-off $0 $4000 ;
: k-path-buffer $0 $5 ;
: k-names $0 $20 ;
: k-map-name $C00 $20 ;
: k-seed-name $1000 $20 ;
: k-files $0 $100 ;
: k-stdin-offset $4 $100 ;
: k-length-field $8 $100 ;
: k-map-address $34 $100 ;
: k-map-length $38 $100 ;
: k-seed-address $44 $100 ;
: k-program $0 $4D0 ;
: k-program-tail $1 $4D0 ;
: k-argument $400 $4D0 ;
: k-protected-stack $0 $800 ;
: k-image-base $8000 $804 ;
: k-stdin-sector $101 ;    \ The first command record is at disk sector 257.

\ Each label names one cell for the assembled address.
: k-kernel-entry $9A00 ;
: k-setcs $9A08 ;
: k-console-putc-16 $9A10 ;
: k-regular $9A18 ;
: k-console-put-hex-16 $9A20 ;
: k-alpha1 $9A28 ;
: k-print1 $9A30 ;
: k-alpha2 $9A38 ;
: k-print2 $9A40 ;
: k-boot-drive $9A48 ;
: k-addr-packet $9A50 ;
: k-num-sectors-bios $9A58 ;
: k-dest-offset $9A60 ;
: k-dest-segment $9A68 ;
: k-starting-lba $9A70 ;
: k-end-addr-packet $9A78 ;
: k-read-sectors-16 $9A80 ;
: k-read-one-loop $9A88 ;
: k-read-error $9A90 ;
: k-read-debug $9A98 ;
: k-write-sectors-16 $9AA0 ;
: k-write-one-loop $9AA8 ;
: k-write-error $9AB0 ;
: k-write-debug $9AB8 ;
: k-gdt-start $9AC0 ;
: k-gdt-code32 $9AC8 ;
: k-gdt-data32 $9AD0 ;
: k-gdt-code16 $9AD8 ;
: k-gdt-data16 $9AE0 ;
: k-gdt-locator $9AE8 ;
: k-saved-gdt-locator $9AF0 ;
: k-kernel-main $9AF8 ;
: k-check-a20-exit $9B08 ;
: k-init-no-a20 $9B18 ;
: k-e820lp $9B20 ;
: k-jmpin $9B28 ;
: k-notext $9B30 ;
: k-skipent $9B38 ;
: k-e820f $9B40 ;
: k-failed $9B48 ;
: k-setup-32bit $9B50 ;
: k-setup-int-handlers $9B58 ;
: k-before-userspace $9B60 ;
: k-stub-interrupt-handler $9B68 ;
: k-have-userspace $9B70 ;
: k-idt-locator-32 $9B78 ;
: k-init-a20 $9B80 ;
: k-enter-16bit-real $9B88 ;
: k-setup-16bit $9B90 ;
: k-real-mode $9B98 ;
: k-enter-no-a20 $9BA0 ;
: k-idt-locator-16 $9BA8 ;
: k-resume-32bit-mode $9BB0 ;
: k-exit-no-a20 $9BB8 ;
: k-restore-32bit $9BC0 ;
: k-console-putc $9BC8 ;
: k-console-put-hex $9BD0 ;
: k-console-puts $9BD8 ;
: k-puts-loop $9BE0 ;
: k-end-puts-loop $9BE8 ;
: k-read-sectors $9BF0 ;
: k-write-sectors $9BF8 ;
: k-reboot $9C00 ;
: k-syscall-interrupt-handler $9C08 ;
: k-check-fork $9C10 ;
: k-check-read $9C18 ;
: k-check-write $9C20 ;
: k-check-open $9C28 ;
: k-check-close $9C30 ;
: k-check-waitpid $9C38 ;
: k-check-execve $9C40 ;
: k-check-chdir $9C48 ;
: k-check-lseek $9C50 ;
: k-check-brk $9C58 ;
: k-check-access $9C60 ;
: k-check-mkdir $9C68 ;
: k-check-wait4 $9C70 ;
: k-check-getcwd $9C78 ;
: k-syscall-ok $9C80 ;
: k-next-filenum $9C88 ;
: k-next-file-address $9C90 ;
: k-handle-syscall-open $9C98 ;
: k-end-loop $9CA0 ;
: k-find-slash-loop $9CA8 ;
: k-after-dir-lookup $9CB0 ;
: k-open-read $9CB8 ;
: k-syscall-open-finish $9CC0 ;
: k-find-slot-loop $9CC8 ;
: k-got-slot $9CD0 ;
: k-open-finish-fail $9CD8 ;
: k-handle-syscall-close $9CE0 ;
: k-absolute-path $9CE8 ;
: k-strcpy-cwd-loop $9CF0 ;
: k-strcpy-path-arg $9CF8 ;
: k-strcpy-path $9D00 ;
: k-strcpy-path-loop $9D08 ;
: k-ok-path-char $9D10 ;
: k-skip-extra-slash $9D18 ;
: k-maybe-strip-ending-slash $9D20 ;
: k-handle-dots $9D28 ;
: k-handle-dots-loop $9D30 ;
: k-find-slash $9D38 ;
: k-found-slash $9D40 ;
: k-dot-or-dotdot $9D48 ;
: k-remove-parent $9D50 ;
: k-copy $9D58 ;
: k-remove-slashdot $9D60 ;
: k-not-ending-slashdot $9D68 ;
: k-copy-over-slashdot $9D70 ;
: k-absolute-path-finish $9D78 ;
: k-abs-path-done $9D80 ;
: k-find-file $9D88 ;
: k-checkfile $9D90 ;
: k-not-found $9D98 ;
: k-find-file-finish $9DA0 ;
: k-fd-to-file-index $9DA8 ;
: k-handle-syscall-read $9DB0 ;
: k-nonzero-read $9DB8 ;
: k-nextchar $9DC0 ;
: k-read-next-sector $9DC8 ;
: k-getchar $9DD0 ;
: k-read-memfile $9DD8 ;
: k-syscall-read-loop $9DE0 ;
: k-syscall-read-finish $9DE8 ;
: k-handle-syscall-brk $9DF0 ;
: k-init-loop $9DF8 ;
: k-init-done $9E00 ;
: k-get-brk $9E08 ;
: k-handle-syscall-write $9E10 ;
: k-std-loop $9E18 ;
: k-write-memfile $9E20 ;
: k-write-loop $9E28 ;
: k-skip-lengthen $9E30 ;
: k-syscall-write-finish $9E38 ;
: k-next-save-process-address $9E40 ;
: k-handle-syscall-fork $9E48 ;
: k-next-process-num $9E50 ;
: k-handle-syscall-execve $9E58 ;
: k-not-first-process $9E60 ;
: k-forked $9E68 ;
: k-prepare-stack $9E70 ;
: k-push-env-loop $9E78 ;
: k-end-env-loop $9E80 ;
: k-countloop $9E88 ;
: k-push-args $9E90 ;
: k-push-args-loop $9E98 ;
: k-copy-cwd-loop $9EA0 ;
: k-program-header-loop $9EA8 ;
: k-record-process-address $9EB0 ;
: k-after-new-process $9EB8 ;
: k-handle-syscall-chdir $9EC0 ;
: k-chdir-ok $9EC8 ;
: k-chdir-loop $9ED0 ;
: k-add-slash $9ED8 ;
: k-chdir-finish $9EE0 ;
: k-handle-syscall-exit $9EE8 ;
: k-not-first $9EF0 ;
: k-handle-syscall-waitpid $9EF8 ;
: k-handle-syscall-lseek $9F00 ;
: k-seek-cur $9F08 ;
: k-seek-set $9F10 ;
: k-seek-end $9F18 ;
: k-handle-syscall-access $9F20 ;
: k-access-error-exit $9F28 ;
: k-handle-syscall-mkdir $9F30 ;
: k-open-error-exit $9F38 ;
: k-handle-syscall-getcwd $9F40 ;
: k-copy-cwd $9F48 ;
: k-getcwd-cleanup $9F50 ;
: k-strcmp $9F58 ;
: k-check-byte $9F60 ;
: k-strcmp-finish $9F68 ;
: k-io-char $9F70 ;
: k-read $9F78 ;
: k-read-finish $9F80 ;
: k-write $9F88 ;
: k-string-src $9F90 ;
: k-src $9F98 ;
: k-parse-count-loop $9FA0 ;
: k-got-count $9FA8 ;
: k-src-args-zeroloop $9FB0 ;
: k-get-filename-loop $9FB8 ;
: k-got-filename $9FC0 ;
: k-read-write-loop $9FC8 ;
: k-src-finish $9FD0 ;
: k-cmd-args $9FD8 ;
: k-cmd-env $9FE0 ;
: k-handle-other-command $9FE8 ;
: k-clear-args $9FF0 ;
: k-other-args-zeroloop $9FF8 ;
: k-get-program-name $A000 ;
: k-got-program-name $A008 ;
: k-get-argument1-loop $A010 ;
: k-got-argument1 $A018 ;
: k-enable-flush $A020 ;
: k-flush-disk $A028 ;
: k-error-exit $A030 ;
: k-ok-flush $A038 ;
: k-shift-loop $A040 ;
: k-sector-loop $A048 ;
: k-str-build-finished $A050 ;
: k-str-error-no-writes $A058 ;
: k-str-dev-hda $A060 ;
: k-str-e820 $A068 ;
: k-internalshell $A070 ;
: k-no-e820 $A078 ;
: k-stage2-stdin $A080 ;
: k-after-set-stdin $A088 ;
: k-process-command $A090 ;
: k-check-src-command $A098 ;
: k-handle-src-command $A0A0 ;
: k-check-flush-command $A0A8 ;
: k-handle-flush-command $A0B0 ;
: k-call-handle-other-command $A0B8 ;
: k-build-finished $A0C0 ;
: k-shell-reboot $A0C8 ;
: k-kernel-end $A0D0 ;
: k-load-elf $A0D8 ;
: k-image-ready $A0E0 ;

\ A selector is the offset of its descriptor in the GDT.
: k-code32 k-gdt-code32 @ k-gdt-start @ - ;
: k-data32 k-gdt-data32 @ k-gdt-start @ - ;
: k-code16 k-gdt-code16 @ k-gdt-start @ - ;
: k-data16 k-gdt-data16 @ k-gdt-start @ - ;
