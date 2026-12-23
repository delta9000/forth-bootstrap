\ Leave the boot Forth and enter the kernel with the BIOS drive in DL.
\ The sector left the BIOS interrupt table in place. Its GDT has no
\ 16-bit segments, so install the kernel's table before changing CS.
: gate $A100 ;
: lgdt32, system, $2 modrm, addr32, ;

gate cursor !
cli,
k-gdt-locator @ $0 [32] lgdt32,
k-code16 pc $7 + $0 jmp-far32,    \ resume just beyond this 7-byte jump

\ Protected mode, 16-bit defaults. Clear only CR0.PE.
ax k-data16 mov16#,
ds ax mov-sreg,
es ax mov-sreg,
fs ax mov-sreg,
gs ax mov-sreg,
ss ax mov-sreg,
eax cr0 mov-cr@,
$FE and-al#,
cr0 eax mov-cr!,
$0 pc $5 + jmp-far16,             \ reload CS in real mode

\ Install a real-mode stack before enabling interrupts.
ax ax xor,
ds ax mov-sreg,
es ax mov-sreg,
fs ax mov-sreg,
gs ax mov-sreg,
ss ax mov-sreg,
sp k-real-stack mov16#,
dl $9718 [16] movb@16,
sti,
$0 k-kernel-entry @ jmp-far16,

gate execute
