\ SPDX-FileCopyrightText: 2023 Richard Masters <grick23@gmail.com>
\ SPDX-License-Identifier: MIT

\ Builder kernel for direct Forth startup. The boot sector reads this
\ program twice. The first pass records addresses and the second fixes
\ forward references. The resident Forth service runs in its own region.
\ Hexadecimal numbers have a $ prefix.

\ Memory layout after the handoff
\ 54000000 - BBFFFFFF file data
\ 30000000 - 53FFFFFF saved process images and stacks
\ 08048000 - 2FFFFFFF current process image
\ 01080000 - 07FFFFFF protected-mode stack
\ 01000010 - 0107FFFF global file descriptors, 16 bytes per entry
\ { unused, address, length, unused }
\ 01000000 - 0100000F stdin disk locator
\ { logical sector (4 bytes), offset (2 bytes), unused }
\ 201800 -   FFFFFF file names 6..14335
\ 201400 -   2017FF file name 5
\ 201000 -   2013FF file name 4 ("/seed-forth")
\ 200C00 -   200FFF file name 3 ("/e820")
\ 100000 -   200BFF reserved
\ 80000 -    FFFFF BIOS
\ 50000 -    7FFFF scratch buffer
\ 40000 -    4FFFF stdin device buffer
\ 30000 -    3FFFF resident Forth service
\ 20000 -    2FFFF process descriptors, 16 entries of 4096 bytes
\ offset len    description
\ 0x000  0x004  process address
\ 0x004  0x004  brk pointer
\ 0x008  0x004  saved stack pointer (first process only)
\ 0x00C  0x004  saved stack pointer
\ 0x010  0x004  forked?
\ 0x014  0x004  saved brk pointer
\ 0x018  0x004  child exit code
\ 0x01C  0x004  address of saved process memory
\ 0x020  0x004  length of process memory
\ 0x024  0x004  address of saved process stack
\ 0x028  0x004  length of saved process stack
\ 0x02C  0x0D4  unused
\ 0x100  0x100  current directory
\ 0x200  0xE00  file descriptors, 448 entries of 8 bytes
\ { global_file_index, current_offset }
\ 10800 -    1FFFF BIOS memory map
\ 10000 -    107FF interrupt table
\ 9730 -     973F kernel source position and pass flag
\ 9718 -     971F boot drive
\ 9710 -     9717 dictionary head for the next job
\ 9704 -     9707 end of resident Forth code, exclusive
\ 9700 -     9703 resident Forth entry point
\ 7E00 -     8FFF builder kernel and spare space
\ 7C00 -     7DFF boot Forth
\ 7B00 -     7BFF saved 32-bit registers while in 16-bit mode
\ < 7B00            real mode stack

k-kernel-entry label
\ inputs:
\ dl: boot drive

\ We cannot be sure the registers are initialized to zero so we
\ do that first. We far jump in order to set CS.
\ Use special encoding of "xor ax, ax" to appease some BIOSes.
ax ax xor-rm,
$0 k-setcs @ jmp-far16,
k-setcs label
ds ax mov-sreg,
es ax mov-sreg,
ss ax mov-sreg,
sp k-real-stack mov16#,
cld,                              \ clear direction flag

k-kernel-main jmp16,

k-console-putc-16 label
\ input:
\ al: char to print

\ Note: with QEMU+Seabios this does not flush the last character or
\ CRLF of a line until the first character is output on the next line
\ and that character cannot be another CRLF.
bx push,
ax push,

\ Prepare to use BIOS tty output interrupt.
\ Page zero, normal attribute.
bx $7 mov16#,
\ Specify the `write character` BIOS routine
ah $E mov8#,

$A cmp-al#,
k-regular jnz,

\ convert LF to CR LF for BIOS output
al $D mov8#,
$10 int,
al $A mov8#,

k-regular label
$10 int,

ax pop,
bx pop,
ret,

k-console-put-hex-16 label
\ input:
\ al: byte to print as hex

ax push,

$F0 and-al#,
al $4 shrb#,
$9 cmp-al#,
k-alpha1 jg,

\ numeral
$30 add-al#,
k-print1 jmp8,

k-alpha1 label
$37 add-al#,

k-print1 label
k-console-putc-16 call16,

ax pop,                           \ restore original al
ax push,

$F and-al#,
$9 cmp-al#,
k-alpha2 jg,

\ numeral
$30 add-al#,
k-print2 jmp8,

k-alpha2 label
$37 add-al#,

k-print2 label
k-console-putc-16 call16,

ax pop,
ret,

k-boot-drive label
$80 c,

\ align address packet to 16 byte boundary
align16

k-addr-packet label
$10 w,
k-num-sectors-bios label
$40 w,
k-dest-offset label
$0 w,
k-dest-segment label
$4000 w,
k-starting-lba label
$0 $0 d, $0 $0 d,
k-end-addr-packet label

k-read-sectors-16 label
\ inputs:
\ edi: dest_addr (with segment)
\ ecx: first logical sector
\ ax: num_sectors

\ outputs:
\ edi: next byte to write to
\ ecx: next disk sector to read from

ax push,
o-size, ebx push,
si push,

si ax mov,                        \ si=num_sectors
o-size, ebx edi mov,              \ save the read destination in EBX

k-read-one-loop label
k-num-sectors-bios @ [16] si mov!16,
o-size, k-dest-offset @ [16] ebx mov!16,
o-size, k-starting-lba @ [16] ecx mov!16,
dl k-boot-drive @ [16] movb@16,
ah $42 mov8#,                      \ rw mode = 42 (read LBA)
si push,
si k-addr-packet @ mov16#,        \ disk address packet
o-size, pusha,
$13 int,
o-size, popa,
k-read-error jc,

di k-num-sectors-bios @ [16] mov@16,  \ number of sectors actually read
di di test,
k-read-error jz,

\ we read some sectors, advance
si pop,
si di sub,                        \ num_sectors -= num_sectors_bios
o-size, eax di movzx-w,
o-size, ecx eax add,
o-size, eax $9 shl#,               \ 512 == 2^9
o-size, ebx eax add,

si si test,
k-read-one-loop jnz,

o-size, edi ebx mov,

si pop,
o-size, ebx pop,
ax pop,
ret,

k-read-error label
\ POPA restored AX. Identify the failed operation and print its packet.
al $52 mov8#,                       \ R
k-console-putc-16 call16,
al $20 mov8#,
k-console-putc-16 call16,
si k-addr-packet @ mov16#,        \ disk address packet
k-read-debug label
al [si] movb@,
k-console-put-hex-16 call16,
si inc,
si k-end-addr-packet @ cmp16#,
k-read-debug jnz,

\ Reset the disk subsystem, then try again
dl k-boot-drive @ [16] movb@16,
ax ax xor,
o-size, pusha,
$13 int,
o-size, popa,
si pop,
k-read-one-loop jmp8,

k-write-sectors-16 label
\ inputs:
\ esi: source_addr (with segment)
\ ecx: first logical sector
\ ax: num_sectors

\ outputs:
\ esi: next byte to read from
\ ecx: next disk sector to write to

ax push,
o-size, ebx push,
di push,

di ax mov,                        \ di=num_sectors
o-size, ebx esi mov,              \ save the write source in EBX

k-write-one-loop label
k-num-sectors-bios @ [16] di mov!16,
o-size, k-dest-offset @ [16] ebx mov!16,
o-size, k-starting-lba @ [16] ecx mov!16,
dl k-boot-drive @ [16] movb@16,
ax $4300 mov16#,                   \ write LBA, no optional flags
si k-addr-packet @ mov16#,        \ disk address packet

o-size, pusha,
$13 int,
o-size, popa,
k-write-error jc,

si k-num-sectors-bios @ [16] mov@16,  \ number of sectors actually written
si si test,
k-write-error jz,

\ we wrote some sectors, advance
di si sub,                        \ num_sectors -= num_sectors_bios
o-size, eax si movzx-w,
o-size, ecx eax add,
o-size, eax $9 shl#,               \ 512 == 2^9
o-size, ebx eax add,

di di test,
k-write-one-loop jnz,

o-size, esi ebx mov,

di pop,
o-size, ebx pop,
ax pop,
ret,

k-write-error label
\ POPA restored AX. Identify the failed operation and print its packet.
al $57 mov8#,                       \ W
k-console-putc-16 call16,
al $20 mov8#,
k-console-putc-16 call16,
\ Keep the remaining sector count in DI for the retry.
si k-addr-packet @ mov16#,        \ disk address packet
k-write-debug label
al [si] movb@,
k-console-put-hex-16 call16,
si inc,
si k-end-addr-packet @ cmp16#,
k-write-debug jnz,

\ Reset the disk subsystem, then try again
dl k-boot-drive @ [16] movb@16,
ax ax xor,
o-size, pusha,
$13 int,
o-size, popa,
k-write-one-loop jmp8,

\ align GDT to 16 byte boundary
align16

\ The Global Descriptor Table for 32-bit mode.

k-gdt-start label
$0 $0 d, $0 $0 d,

k-gdt-code32 label
$FFFF w,                           \ limit 0:15
$0 w,                              \ base  0:15
$0 c,                              \ base 16:23
$9A c,                             \ access byte 10011010b
\ present=1 privilege=00 type=1
\ code=1 conforming=0 readable=1 accessed=0
$CF c,                             \ 11001111b
\ granularity=1 32-bit-default=1 64-bit seg=0 AVL=0
$0 c,

k-gdt-data32 label
$FFFF w,                           \ limit 0:15
$0 w,                              \ base  0:15
$0 c,                              \ base 16:23
$92 c,                             \ access byte 10010010b
\ present=1 privilege=00 type=1
\ data segment, expand-up, writable, accessed=0
$CF c,                             \ flags, limit 16:19 11001111b
\ granularity=1 32-bit-default=1 64-bit seg=0 AVL=0
$0 c,                              \ base 24:31

k-gdt-code16 label
$FFFF w,                           \ limit 0:15
$0 w,                              \ base  0:15
$0 c,                              \ base 16:23
$9A c,                             \ access byte 10011010b
\ present=1 privilege=00 type=1
\ code=1 conforming=0 readable=1 accessed=0
$8F c,                             \ 10001111b
\ granularity=1 32-bit-default=0 64-bit seg=0 AVL=0
$0 c,

k-gdt-data16 label
$FFFF w,                           \ limit 0:15
$0 w,                              \ base  0:15
$0 c,                              \ base 16:23
$92 c,                             \ access byte 10010010b
\ present=1 privilege=00 type=1
\ data segment, expand-up, writable, accessed=0
$8F c,                             \ flags, limit 16:19 10001111b
\ granularity=1 32-bit-default=0 64-bit seg=0 AVL=0
$0 c,                              \ base 24:31

k-gdt-locator label
k-gdt-locator @ k-gdt-start @ - 1- w,  \ length
k-gdt-start @ $0 d,                \ GDT_start

k-saved-gdt-locator label
$0 w,                              \ length
$0 $0 d,                            \ GDT_start

k-kernel-main label
\ inputs:
\ dl: boot_drive

\ Save the boot drive passed in DL.
k-boot-drive @ [16] dl movb!16,

\ check if A20 line needs handling
pushf,
ds push-sreg,
es push-sreg,
cli,

ax ax xor,                        \ ax = 0
es ax mov-sreg,

ax not,                           \ ax = 0xFFFF
ds ax mov-sreg,

di $500 mov16#,
si $510 mov16#,

es:, al [di] movb@,
ax push,

al [si] movb@,
ax push,

es:, [di] $0 movb!#,
[si] $FF movb!#,

es:, [di] $FF cmpb#,

ax pop,
[si] al movb!,

ax pop,
es:, [di] al movb!,

ax $0 mov16#,
k-check-a20-exit jz,

ax $1 mov16#,

k-check-a20-exit label
sti,
es pop-sreg,
ds pop-sreg,
popf,

k-init-a20 @ mov-ax!16,
ax ax test,
k-init-no-a20 jnz,

\ enable Gate A20
ax $2401 mov16#,                   \ enable A20 line
$15 int,

k-init-no-a20 label

\ adapted from https://wiki.osdev.org/Detecting_Memory_(x86)#Getting_an_E820_Memory_Map
\ use the INT 0x15, eax=0xE820 BIOS function to get a memory map

o-size, pusha,
o-size, pushf,
es push-sreg,
$1000 push16#,
es pop-sreg,
o-size, ebx ebx xor,              \ ebx must be 0 to start
es:, o-size, $800 [16] ebx mov!16,  \ mark structure as invalid initially
di $808 mov16#,                    \ write entries from 0x10808 for a final multiboot structure at 0x10804
o-size, ebp ebp xor,              \ accumulate the table length in BP
o-size, edx k-smap mov32#,        \ place "SMAP" into edx
o-size, eax $E820 $0 mov32#,
es:, o-size, [di] $14 +off $1 $0 movd!+#,  \ force a valid ACPI 3.X entry
o-size, ecx $18 $0 mov32#,          \ ask for 24 bytes
$15 int,
k-failed jc,                      \ carry set on first call means "unsupported function"
o-size, edx k-smap mov32#,        \ reload the signature in case the BIOS changed EDX
o-size, eax edx cmp,              \ on success, eax must have been reset to "SMAP"
k-failed jnz,
o-size, ebx ebx test,             \ reject a single-entry map
k-failed jz,
k-jmpin jmp8,
k-e820lp label
o-size, eax $E820 $0 mov32#,        \ reload EAX and ECX for every BIOS call
es:, o-size, [di] $14 +off $1 $0 movd!+#,  \ force a valid ACPI 3.X entry
o-size, ecx $18 $0 mov32#,          \ ask for 24 bytes again
$15 int,
k-e820f jc,                       \ carry set means "end of list already reached"
o-size, edx k-smap mov32#,        \ restore the signature
k-jmpin label
k-skipent jcxz,                   \ skip any 0 length entries
cl $14 cmpb#,                      \ does the record include extended attributes?
k-notext jbe,
es:, [di] $14 +off $1 testb@+#,     \ skip entries whose enabled bit is clear
k-skipent jz,
k-notext label
es:, o-size, ecx [di] $8 +off mov@+,  \ get lower uint32_t of memory region length
es:, o-size, ecx [di] $C +off or@+,  \ "or" it with upper uint32_t to test for zero
k-skipent jz,                     \ if length uint64_t is 0, skip entry
bp $18 add8#,                      \ add 24 bytes to the table length
es:, o-size, [di] $4 negate +off $14 $0 movd!+#,  \ set multiboot entry size
di $18 add8#,
k-skipent label
o-size, ebx ebx test,             \ if ebx resets to 0, list is complete
k-e820lp jnz,
k-e820f label
es:, o-size, $800 [16] ebp mov!16,  \ store the structure size
k-failed label
es pop-sreg,
o-size, popf,
o-size, popa,

\ enter 32-bit protected mode
cli,
k-saved-gdt-locator @ [16] sgdt,
k-gdt-locator @ [16] lgdt,
eax cr0 mov-cr@,
o-size, eax $1 or8#,
cr0 eax mov-cr!,
k-code32 k-setup-32bit @ jmp-far16,  \ sets CS

k-setup-32bit label
o-size, ax k-data32 mov16#,       \ data descriptor
ds ax mov-sreg,
ss ax mov-sreg,
es ax mov-sreg,
fs ax mov-sreg,
gs ax mov-sreg,
ebp k-protected-stack mov32#,
esp ebp mov,

k-setup-int-handlers call32,
k-internalshell jmp32,

k-setup-int-handlers label
ebx push,

\ handle the timer interrupt 08
ebx k-timer-vector mov32#,
o-size, [ebx] k-stub-interrupt-handler @ movw!#,  \ low 16 bits of handler address
o-size, [ebx] $6 +off $0 movw!+#,   \ high 16 bits are zero
o-size, [ebx] $2 +off k-code32 movw!+#,  \ 32-bit code selector
[ebx] $5 +off $8E movb!+#,          \ present, 32-bit interrupt gate

\ handle int 80
ebx k-syscall-vector mov32#,
o-size, [ebx] k-syscall-interrupt-handler @ movw!#,  \ low 16 bits of handler address
o-size, [ebx] $6 +off $0 movw!+#,   \ high 16 bits are zero
o-size, [ebx] $2 +off k-code32 movw!+#,  \ 32-bit code selector
[ebx] $5 +off $8E movb!+#,          \ present, 32-bit interrupt gate

\ load the interrupt table
cli,
k-idt-locator-32 @ $0 [32] lidt32,
ebx k-have-userspace @ $0 [32] mov@32,
ebx ebx test,
k-before-userspace jz,
sti,
k-before-userspace label
ebx pop,
ret,

k-stub-interrupt-handler label
iret,

k-have-userspace label
$0 $0 d,

k-idt-locator-32 label
$7FF w,                            \ length
k-idt-base d,                     \ IDT_start

k-init-a20 label
$0 w,

\ 32 -> 16 -> 32 bit switching functions

\ When switching between real mode and
\ protected, registers are stored here:

\ 7B14  edx
\ 7B10
\ 7B0C
\ 7B08  eax
\ 7B04  esp

\ 7B00  <- top of real mode stack

k-enter-16bit-real label
cli,
k-saved-eax $0 mov-acc!32,         \ preserve so we can use these locally
k-saved-edx $0 [32] edx mov!32,
edx pop,                          \ capture return address
k-saved-esp $0 [32] esp mov!32,    \ capture stack

\ The following far jump sets CS to a 16-bit protected mode selector
\ and the segment registers are also set to 16-bit protected mode selectors.
\ This is done prior to entering real mode.
k-code16 k-setup-16bit @ $0 jmp-far32,

k-setup-16bit label
ax k-data16 mov16#,
ss ax mov-sreg,
ds ax mov-sreg,
es ax mov-sreg,
gs ax mov-sreg,
fs ax mov-sreg,
sp k-real-stack mov16#,
eax cr0 mov-cr@,
o-size, eax $2 negate and8#,       \ clear protected mode
cr0 eax mov-cr!,
\ The following far jump sets CS to a 16-bit real mode segment
\ and the segment registers are also set to real mode segments.
$0 k-real-mode @ jmp-far16,

k-real-mode label
ax $0 mov16#,
ds ax mov-sreg,
fs ax mov-sreg,
gs ax mov-sreg,
ss ax mov-sreg,
es ax mov-sreg,
sp k-real-stack mov16#,
cli,
k-idt-locator-16 @ [16] lidt16,
k-saved-gdt-locator @ [16] lgdt,
sti,

\ Reset Gate A20 if needed
k-init-a20 @ mov-ax@16,
ax ax test,
k-enter-no-a20 jnz,
ax $2400 mov16#,                   \ disable A20 line
$15 int,

k-enter-no-a20 label
\ Using retf to set CS comes from here:
\ https://stackoverflow.com/questions/26448480/bios-interrupts-in-protected-mode
\ This page recommends a far jump followed by sti:
\ https://www.sudleyplace.com/pmtorm.html
$0 push8#,                         \ CS for return
dx push,                          \ IP for return
k-saved-eax mov-ax@16,            \ restore from above
dx k-saved-edx [16] mov@16,
retf,

\ align IDT locator to 16-byte boundary
align16

k-idt-locator-16 label
$3FF w,
$0 $0 d,

k-resume-32bit-mode label
ax push,
k-init-a20 @ mov-ax@16,
ax ax test,
k-exit-no-a20 jnz,

\ enter 32-bit protected mode
ax $2401 mov16#,                   \ enable A20 line
$15 int,

k-exit-no-a20 label
ax pop,
cli,
k-saved-eax mov-ax!16,            \ preserve, they might be return values from 16 bit
k-saved-edx [16] dx mov!16,
dx pop,                           \ carry the return IP in dx
ax pop,                           \ CS
k-saved-gdt-locator @ [16] sgdt,
k-gdt-locator @ [16] lgdt,
eax cr0 mov-cr@,
o-size, eax $1 or8#,               \ enable protected mode
cr0 eax mov-cr!,
k-code32 k-restore-32bit @ jmp-far16,

k-restore-32bit label
eax k-data32 $0 mov32#,            \ data descriptor
ds ax mov-sreg,
ss ax mov-sreg,
es ax mov-sreg,
fs ax mov-sreg,
gs ax mov-sreg,
esp k-saved-esp $0 [32] mov@32,    \ recover the protected-mode stack pointer
k-setup-int-handlers call32,
edx push,                         \ push the protected-mode return address
\ Reload the results of the real-mode call in AX and DX.
\ The upper halves of EAX and EDX still contain the values
\ saved by k-enter-16bit-real. The real-mode stores only
\ updated the low halves.
k-saved-eax $0 mov-acc@32,         \ restore the combined EAX
edx k-saved-edx $0 [32] mov@32,
ret,

k-console-putc label
\ Each BIOS wrapper switches to 16-bit mode and returns in 32-bit mode.
k-enter-16bit-real call32,
k-console-putc-16 call16,
$0 k-resume-32bit-mode @ call-far16,
ret,

k-console-put-hex label
k-enter-16bit-real call32,
k-console-put-hex-16 call16,
$0 k-resume-32bit-mode @ call-far16,
ret,

k-console-puts label
\ inputs
\ DS:ESI points to a NUL-terminated string
eax push,
esi push,
k-puts-loop label
al [esi] movb@,
$0 cmp-al#,
k-end-puts-loop jz,
k-console-putc call32,
esi inc,
k-puts-loop jmp8,
k-end-puts-loop label
al $A mov8#,
k-console-putc call32,
esi pop,
eax pop,
ret,

k-read-sectors label
\ inputs:
\ EDI holds the destination segment and offset
\ ecx: first logical sector
\ ax: num_sectors

k-enter-16bit-real call32,
k-read-sectors-16 call16,
$0 k-resume-32bit-mode @ call-far16,
ret,

k-write-sectors label
\ inputs:
\ ESI holds the source segment and offset
\ ecx: first logical sector
\ ax: num_sectors

k-enter-16bit-real call32,
k-write-sectors-16 call16,
$0 k-resume-32bit-mode @ call-far16,
ret,

k-reboot label
k-enter-16bit-real call32,
cli,
$F000 $FFF0 jmp-far16,              \ reboot

k-syscall-interrupt-handler label
\ INT 80 dispatches on the low byte of EAX.
$1 cmp-al#,
k-check-fork jnz,
k-handle-syscall-exit call32,
iret,

k-check-fork label
$2 cmp-al#,
k-check-read jnz,
k-handle-syscall-fork call32,
iret,

k-check-read label
$3 cmp-al#,
k-check-write jnz,
k-handle-syscall-read call32,
iret,

k-check-write label
$4 cmp-al#,
k-check-open jnz,
k-handle-syscall-write call32,
iret,

k-check-open label
$5 cmp-al#,
k-check-close jnz,
k-handle-syscall-open call32,
iret,

k-check-close label
$6 cmp-al#,
k-check-waitpid jnz,
k-handle-syscall-close call32,
iret,

k-check-waitpid label
$7 cmp-al#,
k-check-execve jnz,
k-handle-syscall-waitpid call32,
iret,

k-check-execve label
$B cmp-al#,
k-check-chdir jnz,
k-handle-syscall-execve call32,
iret,

k-check-chdir label
$C cmp-al#,
k-check-lseek jnz,
k-handle-syscall-chdir call32,
iret,

k-check-lseek label
$13 cmp-al#,
k-check-brk jnz,
k-handle-syscall-lseek call32,
iret,

k-check-brk label
$2D cmp-al#,
k-check-access jnz,
k-handle-syscall-brk call32,
iret,

k-check-access label
$21 cmp-al#,
k-check-mkdir jnz,
k-handle-syscall-access call32,
iret,

k-check-mkdir label
$27 cmp-al#,
k-check-wait4 jnz,
k-handle-syscall-mkdir call32,
iret,

k-check-wait4 label
$72 cmp-al#,
k-check-getcwd jnz,
eax eax xor,
[ecx] eax mov!,
iret,

k-check-getcwd label
$B7 cmp-al#,
k-syscall-ok jnz,
k-handle-syscall-getcwd call32,
iret,

k-syscall-ok label
\ return success for all unimplemented syscalls
eax eax xor,
iret,

k-next-filenum label
$5 $0 d,                            \ file 4 is /seed-forth

k-next-file-address label
$0 $5400 d,

k-handle-syscall-open label
\ inputs:
\ ebx: filename
\ ecx: flags

ebx push,
ecx push,
esi push,
edi push,

k-absolute-path call32,

ecx $40 $0 test32#,                 \ 0x40 is O_CREAT
k-open-read jz,

\ Create new file

\ Exit with error if directory does not exist

\ Go to the end of the filename.
esi ebx mov,
k-end-loop label
lodsb,
$0 cmp-al#,
k-end-loop jnz,
\ Look in reverse for last slash
esi dec,
std,                              \ go backwards
k-find-slash-loop label
lodsb,
$2F cmp-al#,
k-find-slash-loop jnz,
\ A slash at the start names the root directory.
cld,
esi inc,
esi ebx cmp,
k-after-dir-lookup jz,
\ Zero out slash
eax eax xor,
edi esi mov,
stosb,
\ Lookup directory
k-find-file call32,               \ eax=find_file(ebx)
\ Restore the slash.
[edi] $1 negate +off $2F movb!+#,
eax $1 negate cmp8#,
k-after-dir-lookup jnz,
k-open-finish-fail jmp32,

k-after-dir-lookup label

\ copy filename to new slot
esi ebx mov,
edi k-names mov32#,
k-next-filenum @ $0 mov-acc@32,
eax $A shl#,
edi eax add,
ecx $400 $0 mov32#,
rep, movsb,

\ set address of file
edi k-files mov32#,               \ pfile_descriptor = &file_descriptor[0]
k-next-filenum @ $0 mov-acc@32,
eax $4 shl#,
edi eax add,                      \ pfile_descriptor += sizeof(file_descriptor) * next_filenum
ecx k-next-file-address @ $0 [32] mov@32,

[edi] $4 +off ecx mov!+,           \ pfile_descriptor->file_addr = ecx

eax eax xor,
[edi] $8 +off eax mov!+,           \ pfile_descriptor->length = 0

k-next-filenum @ $0 mov-acc@32,    \ return next_filenum
k-next-filenum @ $0 [32] inc!32,
k-syscall-open-finish jmp8,

k-open-read label
k-find-file call32,
eax $1 negate cmp8#,
k-open-finish-fail jz,

ecx eax mov,
\ set read offset to start of file
esi k-files mov32#,               \ pfile_descriptor = &file_descriptor[0]
ecx $4 shl#,
esi ecx add,                      \ pfile_descriptor += sizeof(file_descriptor) * filenum

k-syscall-open-finish label
esi k-next-process-num @ $0 [32] mov@32,
esi dec,                          \ current process
esi $C shl#,
esi k-fd4 add32#,                 \ pproc_descriptor = &pproc_descriptor[current_process_num].open_files[4]

$4 push8#,                         \ start at fd=4
ecx pop,
k-find-slot-loop label
ebx [esi] mov@,                   \ get file number of fd slot
ebx ebx test,                     \ is this fd slot available?
k-got-slot jz,
ecx inc,                          \ no, go to next slot
esi $8 add8#,
k-find-slot-loop jmp8,
k-got-slot label
[esi] eax mov!,                   \ store file number in slot
eax ecx mov,                      \ return fd

ecx ecx xor,                      \ set current file offset to zero
[esi] $4 +off ecx mov!+,

k-open-finish-fail label

edi pop,
esi pop,
ecx pop,
ebx pop,
ret,

k-handle-syscall-close label
\ inputs:
\ ebx: fd

edi push,
edi k-next-process-num @ $0 [32] mov@32,
edi dec,                          \ current process
edi $C shl#,
edi k-proc-files add32#,          \ edi = all_procs[current_process_num].open_files
eax eax xor,
[edi] ebx index8 eax mov!-sib,    \ open_files[fd].global_index = 0
edi pop,
ret,

k-absolute-path label
\ inputs:
\ ebx: path
\ outputs:
\ ebx: absolute path

eax push,
edx push,
esi push,
edi push,

edi k-path-buffer mov32#,         \ scratch buffer
edi push,

\ if absolute path, skip prefixing current directory
[ebx] $2F cmpb#,
k-strcpy-path-arg jz,

\ get cwd
esi k-next-process-num @ $0 [32] mov@32,
esi dec,                          \ current process
esi $C shl#,
esi k-cwd add32#,                 \ pproc_descriptor = &pproc_descriptor[current_process_num].current_dir

k-strcpy-cwd-loop label
lodsb,
al al testb,
k-strcpy-path-arg jz,
stosb,
k-strcpy-cwd-loop jmp8,

k-strcpy-path-arg label
esi ebx mov,
\ skip leading ./
o-size, [esi] $2F2E cmp16#,
k-strcpy-path jnz,
esi inc,
esi inc,

k-strcpy-path label
ebx ebx xor,                      \ init last_char
k-strcpy-path-loop label
lodsb,
$2F cmp-al#,
k-ok-path-char jnz,
bl $2F cmpb#,
k-skip-extra-slash jz,
k-ok-path-char label
stosb,
k-skip-extra-slash label
al al testb,
k-maybe-strip-ending-slash jz,
bl al movb,                       \ save last_char
k-strcpy-path-loop jmp8,

k-maybe-strip-ending-slash label
bl $2F cmpb#,
k-handle-dots jnz,
eax eax xor,
edi dec,
edi dec,
stosb,

\ handle /. and /..
k-handle-dots label
edx pop,                          \ record first parent
edx push,

k-handle-dots-loop label
esi pop,                          \ get start location
esi push,                         \ save start location

k-find-slash label
lodsb,
$0 cmp-al#,
k-absolute-path-finish jz,
$2F cmp-al#,
k-find-slash jnz,

k-found-slash label
lodsb,
\ check for /. or /..
$0 cmp-al#,
k-absolute-path-finish jz,
$2E cmp-al#,
k-dot-or-dotdot jz,
edx esi mov,                      \ record start of parent
edx dec,                          \ go back to slash
edx dec,
k-find-slash jmp8,
k-dot-or-dotdot label
lodsb,
$2E cmp-al#,
k-remove-slashdot jnz,

k-remove-parent label
edi edx mov,
k-copy label
lodsb,
stosb,
$0 cmp-al#,
k-copy jnz,
k-handle-dots-loop jmp8,

k-remove-slashdot label
$0 cmp-al#,
k-not-ending-slashdot jnz,
esi dec,                          \ go back to null
k-not-ending-slashdot label
edi esi mov,
edi dec,
edi dec,
k-copy-over-slashdot label
lodsb,
stosb,
$0 cmp-al#,
k-copy-over-slashdot jnz,
k-handle-dots-loop jmp8,

k-absolute-path-finish label
ebx pop,

\ restore / if necessary
[ebx] $0 cmpb#,
k-abs-path-done jnz,
o-size, [ebx] $2F movw!#,

k-abs-path-done label
edi pop,
esi pop,
edx pop,
eax pop,
ret,

k-find-file label
\ inputs:
\ ebx: file_name
\ outputs:
\ eax: filenum

ecx push,
edx push,
esi push,
edi push,

k-next-filenum @ $0 mov-acc@32,
eax dec,
esi ebx mov,

k-checkfile label
eax $2 cmp8#,
k-not-found jz,
edi eax mov,
edi $A shl#,
edi k-names add32#,
k-strcmp call32,
k-find-file-finish jz,
eax dec,
k-checkfile jmp8,

k-not-found label
eax $FFFF $FFFF mov32#,

k-find-file-finish label
edi pop,
esi pop,
edx pop,
ecx pop,
ret,

k-fd-to-file-index label
\ inputs:
\ ebx: file descriptor number
\ outputs:
\ ebx: global file index
edi push,
edi k-next-process-num @ $0 [32] mov@32,
edi dec,                          \ current process
edi $C shl#,
edi k-proc-files add32#,          \ edi = all_procs[current_process_num].open_files
ebx [edi] ebx index8 mov@-sib,
edi pop,
ret,

k-handle-syscall-read label
\ inputs:
\ ecx: *return_char
\ ebx: file
\ edx: length

edx edx test,
k-nonzero-read jnz,
eax eax xor,
ret,

k-nonzero-read label
ebx push,
ecx push,
edx push,
esi push,
edi push,

ecx push,                         \ we need this later to return char
ebx $0 cmp8#,
k-read-memfile jnz,

\ stdin disk position is stored in fd 0
\ get current position
ebx k-files mov32#,
ecx [ebx] mov@,
eax eax xor,
o-size, ax [ebx] $4 +off mov@+,

\ End of the 32 KiB input buffer?
o-size, $7FFF cmp-ax#,
k-read-next-sector jz,

k-nextchar label
o-size, ax inc,
k-getchar jmp8,

k-read-next-sector label
edi k-disk-seg-off mov32#,        \ addr 0x40000
eax $40 $0 mov32#,                  \ num_sectors = 64
k-read-sectors call32,
\ save new location and offset
[ebx] ecx mov!,
eax eax xor,

k-getchar label
o-size, k-stdin-offset mov-acc!32,
ecx pop,
ebx k-disk-buffer mov32#,         \ device buffer
esi eax mov,                      \ offset
al [ebx] esi index1 movb@-sib,
[ecx] al movb!,
eax $1 $0 mov32#,
k-syscall-read-finish jmp8,

k-read-memfile label
eax ebx mov,                      \ eax = fd
k-fd-to-file-index call32,        \ ebx = global file index
\ get pointer to global file
esi k-files mov32#,               \ pfile_descriptor = &file_descriptor[0]
ebx $4 shl#,
esi ebx add,                      \ pfile_descriptor += sizeof(file_descriptor) * filenum

\ prepare to read
edi pop,                          \ edi = p_dst
ebx [esi] $4 +off mov@+,           \ ebx = pfile_descriptor->file_address
ecx ebx mov,
ecx [esi] $8 +off add@+,           \ ecx = file_address + length
ecx dec,                          \ ecx = last address to read

esi k-next-process-num @ $0 [32] mov@32,
esi dec,                          \ current process
esi $C shl#,
esi k-file-offset add32#,
eax $3 shl#,
esi eax add,                      \ esi = &all_procs[current_proc_num].files[eax].current_offset

ebx [esi] add@,                   \ ebx = file_addr + current_offset
esi ebx xchg,                     \ esi = p_src, ebx = &pproc_descriptor->offset
eax eax xor,                      \ bytes_read = 0

k-syscall-read-loop label
esi ecx cmp,                      \ past the end?
k-syscall-read-finish ja,

movsb,
eax inc,                          \ bytes_read++
[ebx] inc!,                       \ (*pcurrent_offset)++
edx dec,                          \ length_to_read--
k-syscall-read-loop jnz,

k-syscall-read-finish label
edi pop,
esi pop,
edx pop,
ecx pop,
ebx pop,
ret,

k-handle-syscall-brk label
esi push,

k-next-process-num @ $0 mov-acc@32,
eax dec,                          \ current process

esi k-proc-table mov32#,          \ pproc_descriptor = &proc_descriptor[0]
eax $C shl#,
esi eax add,                      \ pproc_descriptor += sizeof(proc_descriptor) * procnum

ebx ebx test,                     \ if ebx == 0, just return the current brk
k-get-brk jz,

\ set
\ initialize memory to zero
edi push,
edi [esi] $4 +off mov@+,
eax eax xor,
k-init-loop label
edi ebx cmp,
k-init-done jz,
stosb,
k-init-loop jmp8,
k-init-done label
edi pop,

[esi] $4 +off ebx mov!+,
eax ebx mov,
esi pop,
ret,

k-get-brk label
eax [esi] $4 +off mov@+,           \ pproc_descriptor->brk
esi pop,
ret,

k-handle-syscall-write label
\ inputs:
\ ebx: file
\ ecx: address of char to write
\ edx: num bytes to write
ecx push,
edx push,
esi push,
edi push,

eax eax xor,                      \ bytes_written = 0

ebx $2 cmp8#,                      \ std file?
k-write-memfile jg,

\ stdout,stderr -> console_out
k-std-loop label
edx edx test,
k-syscall-write-finish jz,
eax push,                         \ save num_written
al [ecx] movb@,
k-console-putc call32,
eax pop,                          \ restore num_written

eax inc,                          \ num_written++
ecx inc,                          \ advance the source pointer
edx dec,                          \ count--
k-std-loop jmp8,

k-write-memfile label
esi ecx mov,

\ use ecx as pointer to fd current offset
ecx k-next-process-num @ $0 [32] mov@32,
ecx dec,                          \ current process
ecx $C shl#,
ecx k-file-offset add32#,
ebx push,
ebx $3 shl#,
ecx ebx add,                      \ ecx = &all_procs[current_proc_num].files[ebx].current_offset
ebx pop,

\ lookup global file index from file descriptor
k-fd-to-file-index call32,
ebx $4 shl#,
ebx k-files add32#,               \ pfile_descriptor += sizeof(file_descriptor) * filenum

edi [ebx] $4 +off mov@+,           \ edi = pfile_descriptor->file_address
edi [ecx] add@,                   \ edi = file_addr + current_offset
k-write-loop label
edx edx test,
k-syscall-write-finish jz,
movsb,
[ecx] inc!,                       \ current_offset++
\ If current offset is past previous file length, then increase length
eax push,
eax [ecx] mov@,
eax [ebx] $8 +off cmp@+,
k-skip-lengthen jle,
[ebx] $8 +off inc!+,               \ file_length++
k-next-file-address @ $0 [32] inc!32,
k-skip-lengthen label
eax pop,
eax inc,                          \ num_written++
edx dec,
k-write-loop jmp8,

k-syscall-write-finish label
edi pop,
esi pop,
edx pop,
ecx pop,
ret,

k-next-save-process-address label
$0 $3000 d,

k-handle-syscall-fork label
ebx push,
ecx push,
edx push,
esi push,
edi push,
ebp push,

k-next-process-num @ $0 mov-acc@32,
eax dec,                          \ current process
edx eax mov,
edi k-proc-table mov32#,          \ pproc_descriptor = &proc_descriptor[0]
eax $C shl#,
edi eax add,                      \ pproc_descriptor += sizeof(proc_descriptor) * procnum

esi [edi] $4 +off mov@+,           \ save brk pointer
[edi] $14 +off esi mov!+,
esi esp mov,
[edi] $C +off esi mov!+,           \ save stack pointer so we can return again later
[edi] $10 +off inc!+,              \ fork = true

k-next-save-process-address @ $0 mov-acc@32,  \ set save stack location
[edi] $24 +off eax mov!+,

ecx k-protected-stack mov32#,
ecx esi sub,                      \ compute save stack length
k-next-save-process-address @ $0 [32] ecx add!32,
[edi] $28 +off ecx mov!+,
edi eax mov,
rep, movsb,                       \ save stack

\ copy current process image to storage
eax edx mov,                      \ restore current process num
eax $C shl#,
k-proc-table add-eax#,
esi [eax] mov@,                   \ esi = pproc_descriptor->process_address

ecx [eax] $14 +off mov@+,          \ process_length = brk - process_address
ecx esi sub,
[eax] $1C +off edi mov!+,          \ save address of saved process memory
[eax] $20 +off ecx mov!+,          \ save length of process memory
k-next-save-process-address @ $0 [32] ecx add!32,
rep, movsb,                       \ copy current process image to storage

eax eax xor,                      \ return as child, we'll return again as parent when child exits
ebp pop,
edi pop,
esi pop,
edx pop,
ecx pop,
ebx pop,
ret,

k-next-process-num label
$1 $0 d,

k-handle-syscall-execve label
\ inputs:
\ ebx: program_name
\ ecx: char **args
\ edx: env

k-next-process-num @ $0 mov-acc@32,
$1 cmp-al#,
k-not-first-process jnz,

\ first process
ebp k-first-proc mov32#,          \ ebp = &proc_descriptor[1]
[ebp] $8 +off esp mov!+,           \ save original stack pointer before pushing args
k-prepare-stack jmp8,

k-not-first-process label
\ Test the fork flag in the current process descriptor.
\ Create a child after fork. Otherwise replace the current process.
eax dec,                          \ eax = current_process
eax $C shl#,
k-proc-table add-eax#,            \ pproc_descriptor = &proc_descriptor[0]
ebp [eax] $10 +off mov@+,          \ create_new_process = pproc->forked
ebp ebp test,                     \ did current process fork?
k-forked jnz,

\ Overlay the current process.
k-next-process-num @ $0 mov-acc@32,
eax dec,
k-prepare-stack jmp8,

k-forked label
[eax] $10 +off dec!+,              \ clear the fork flag
k-next-process-num @ $0 mov-acc@32,

k-prepare-stack label
\ eax=process number to use
\ --- env ---
edi k-next-save-process-address @ $0 [32] mov@32,
$0 push8#,                         \ push end of env
k-push-env-loop label
\ copy env arg to memory for this process
esi [edx] mov@,
esi esi test,
k-end-env-loop jz,
edi push,                         \ push p_arg
ecx push,
ecx $100 $0 mov32#,                 \ memory per arg
rep, movsb,                       \ copy to new memory
ecx pop,
edx $4 add8#,
k-push-env-loop jmp8,

k-end-env-loop label
\ --- args ---
$0 push8#,                         \ push end of args
\ count args
eax eax xor,                      \ passed_args = 0
k-countloop label
[ecx] $0 cmp8#,
k-push-args jz,
eax inc,
ecx $4 add8#,
k-countloop jmp8,

k-push-args label
edx eax mov,                      \ save eax (can't push)
k-push-args-loop label
ecx $4 sub8#,

\ copy arg to memory for this process
esi [ecx] mov@,

edi push,                         \ push p_arg

ecx push,
ecx $100 $0 mov32#,                 \ memory per arg
rep, movsb,
ecx pop,
eax dec,
k-push-args-loop jnz,

\ finish with argc
eax edx mov,                      \ restore eax
eax push,

\ get current process descriptor
k-next-process-num @ $0 mov-acc@32,
eax dec,
eax push,                         \ save current process num
eax $C shl#,
k-proc-table add-eax#,            \ pproc_descriptor = &proc_descriptor[current_process_num]

k-next-save-process-address @ $0 [32] edi mov!32,

\ copy cwd from current process
$100 $0 add-eax#,
esi eax mov,
$1000 $0 add-eax#,
edi eax mov,
k-copy-cwd-loop label
lodsb,
stosb,
$0 cmp-al#,
k-copy-cwd-loop jnz,

eax pop,                          \ restore current process num
eax inc,                          \ eax = new process id

\ prepare process image in memory
eax push,                         \ save new process id
\ get file address and length
k-absolute-path call32,
k-find-file call32,               \ eax=find_file(ebx)

\ zero process memory.
\ Do this after looking up file name because that may come from process memory.
eax push,
edi push,
eax eax xor,
edi k-image-base mov32#,
ecx $8000 $26FB mov32#,             \ clear up to 2F000000 exclusive
rep, stosb,
edi pop,
eax pop,

\ File 4 runs in place. Give it a fresh 32 MiB process arena.
eax $4 cmp8#,
k-load-elf jnz,
edx k-resident-entry [32] mov@32,
ebx k-image-base mov32#,
edi $8000 $A02 mov32#,              \ common code adds 20000 to reach A048000
k-image-ready jmp8,

k-load-elf label
eax $4 shl#,                       \ pfile_descriptor = sizeof(file_descriptor) * filenum
k-files add-eax#,                 \ pfile_descriptor += &file_descriptors[0]

eax [eax] $4 +off mov@+,           \ eax = pfile_descriptor->file_address
ebx eax mov,                      \ save file address
ecx ecx xor,
o-size, cx [eax] $2C +off mov@+,   \ get number of program headers
edx [eax] $18 +off mov@+,          \ get process entry address
eax [eax] $1C +off add@+,          \ calc first program header address

k-program-header-loop label
ecx push,                         \ save program header count
esi [eax] $4 +off mov@+,           \ get segment file source offset
esi ebx add,                      \ calc segment file address
edi [eax] $8 +off mov@+,           \ get segment memory destination address
ecx [eax] $10 +off mov@+,          \ get segment length
rep, movsb,

eax $20 add8#,                     \ go to next program header
ecx pop,                          \ restore program header count
ecx dec,
k-program-header-loop jnz,

ebx [ebx] $1C +off add@+,          \ calc first program header address
ebx [ebx] $8 +off mov@+,           \ get first segment memory address

k-image-ready label
eax pop,                          \ restore new process num

ebp ebp test,                     \ new process (vs overlay)?
k-record-process-address jnz,
eax dec,                          \ overlay

k-record-process-address label
eax $C shl#,
k-proc-table add-eax#,            \ pproc_descriptor = &pproc_descriptor[current_process_num]

[eax] ebx mov!,                   \ pproc_descriptor->process_address = first segment address

\ setup brk
edi $0 $2 add32#,                   \ brk after last segment plus 0x20000
[eax] $4 +off edi mov!+,           \ pproc_descriptor->brk
edi edi xor,
[eax] $10 +off edi mov!+,          \ pproc->forked = false

\ clear open file descriptors
edi eax mov,
edi $200 $0 add32#,
eax eax xor,
ecx $E00 $0 mov32#,
rep, stosb,

ebp ebp test,                     \ new process (vs overlay)?
k-after-new-process jz,

\ prepare for next process
k-next-process-num @ $0 [32] inc!32,

k-after-new-process label
\ get entry point and jump
edx push,
eax eax xor,
ebx ebx xor,
ecx ecx xor,
edx edx xor,
esi esi xor,
edi edi xor,
ebp ebp xor,
ret,

k-handle-syscall-chdir label
esi push,
edi push,

k-absolute-path call32,
k-find-file call32,
eax $1 negate cmp8#,
k-chdir-finish jz,

eax $4 shl#,
k-length-field add-eax#,          \ eax = &file_descriptor[filenum].file_length
[eax] $0 cmp8#,
k-chdir-ok jz,

\ can't chdir to a file
eax $FFFF $FFFF mov32#,
k-chdir-finish jmp8,

k-chdir-ok label
esi ebx mov,
edi k-next-process-num @ $0 [32] mov@32,
edi dec,                          \ current process
edi $C shl#,
edi k-cwd add32#,                 \ pproc_descriptor = &pproc_descriptor[current_process_num].current_dir

lodsb,                            \ first slash
stosb,
lodsb,
stosb,
$0 cmp-al#,
k-chdir-loop jnz,
eax eax xor,
k-chdir-finish jz,                \ if "/" don't add slash

k-chdir-loop label
lodsb,
stosb,
$0 cmp-al#,
k-chdir-loop jnz,
edi dec,

k-add-slash label
al $2F mov8#,
stosb,
eax eax xor,
stosb,

k-chdir-finish label
edi pop,
esi pop,
ret,

k-handle-syscall-exit label
k-next-process-num @ $0 mov-acc@32,
eax dec,                          \ current process
k-next-process-num @ $0 mov-acc!32,
eax dec,

$0 cmp-al#,
k-not-first jnz,
\ first process
esp k-first-esp [32] mov@32,
ret,

k-not-first label
eax $C shl#,
k-proc-table add-eax#,            \ pproc_descriptor = &proc_descriptor[0]
[eax] $18 +off ebx mov!+,          \ save child exit code

edi [eax] mov@,                   \ edi = pproc_descriptor->process_address
esi [eax] $1C +off mov@+,          \ esi = pproc_descriptor->address_of_saved_process_memory
ecx [eax] $20 +off mov@+,          \ ecx = pproc_descriptor->length_of_process_memory
rep, movsb,

esi [eax] $24 +off mov@+,          \ deallocate memory for saved process
k-next-save-process-address @ $0 [32] esi mov!32,

esp [eax] $C +off mov@+,           \ restore stack pointer
esi [eax] $14 +off mov@+,          \ restore brk pointer
[eax] $4 +off esi mov!+,

esi [eax] $24 +off mov@+,          \ restore stack
edi esp mov,
ecx [eax] $28 +off mov@+,
rep, movsb,

\ mimic syscall_fork's finish
eax $1 $0 mov32#,                   \ process number for fork
ebp pop,
edi pop,
esi pop,
edx pop,
ecx pop,
ebx pop,
ret,                              \ go back to parent

k-handle-syscall-waitpid label
esi k-next-process-num @ $0 [32] mov@32,
esi dec,                          \ current process
esi $C shl#,
esi k-exit-status add32#,         \ pchild_code = &pproc_descriptor[current_process_num].child_exit_code
eax [esi] mov@,                   \ get exit code
eax $8 shl#,
[ecx] eax mov!,                   \ waitval = ret << 8
eax eax xor,
ret,

k-handle-syscall-lseek label
\ inputs:
\ ebx: fd
\ ecx: value
\ edx: method (0=SEEK_SET, 1=SEEK_CUR, 2=SEEK_END)
\ outputs:
\ eax: offset

esi push,

esi k-next-process-num @ $0 [32] mov@32,
esi dec,                          \ current process
esi $C shl#,
esi k-file-offset add32#,         \ pproc_descriptor = &pproc_descriptor[current_process_num].files[0].offset

edx $1 cmp8#,
k-seek-end jg,
k-seek-set jl,

k-seek-cur label
eax [esi] ebx index8 mov@-sib,    \ get current_offset
eax ecx add,                      \ current_pos += offset
[esi] ebx index8 eax mov!-sib,    \ set current_pos
esi pop,
ret,

k-seek-set label
[esi] ebx index8 ecx mov!-sib,    \ set current_pos
eax ecx mov,
esi pop,
ret,

k-seek-end label
esi push,
ebx push,
k-fd-to-file-index call32,
esi k-files mov32#,               \ pfile_descriptor = &file_descriptor[0]
ebx $4 shl#,
esi ebx add,
eax [esi] $8 +off mov@+,           \ get current_length
eax ecx add,                      \ current_length += offset
ebx pop,
esi pop,

[esi] ebx index8 eax mov!-sib,    \ set current_offset

esi pop,
ret,

k-handle-syscall-access label
\ inputs:
\ ebx: path
\ ecx: mode
k-absolute-path call32,
k-find-file call32,
eax $1 negate cmp8#,
k-access-error-exit jz,
eax eax xor,
k-access-error-exit label
ret,

k-handle-syscall-mkdir label
\ inputs:
\ ebx: path
\ ecx: mode
ecx push,
ecx $41 $0 mov32#,
k-handle-syscall-open call32,
eax $1 negate cmp8#,
k-open-error-exit jz,
eax eax xor,
k-open-error-exit label
ecx pop,
ret,

k-handle-syscall-getcwd label
\ inputs:
\ ebx: buf
\ ecx: buf size
\ outputs:
\ eax: buf
esi push,
edi push,

edi ebx mov,
esi k-next-process-num @ $0 [32] mov@32,
esi dec,                          \ current process
esi $C shl#,
esi k-cwd add32#,                 \ pproc_descriptor = &pproc_descriptor[current_process_num].current_dir

\ Handle root differently because we don't strip trailing slash
o-size, [esi] $2F cmp8#,           \ is cwd == "/" ?
k-copy-cwd jnz,
o-size, movsw,                    \ copy "/" to buffer
k-getcwd-cleanup jmp8,

k-copy-cwd label
lodsb,
stosb,
$0 cmp-al#,
k-copy-cwd jnz,
edi $2 sub8#,                      \ strip trailing slash
stosb,

k-getcwd-cleanup label
eax ebx mov,
edi pop,
esi pop,
ret,

k-strcmp label
\ inputs:
\ esi: string1
\ edi: string2
\ outputs:
\ zero flag

eax push,
ebx push,
esi push,
edi push,

k-check-byte label
al [esi] movb@,
bl [edi] movb@,
al bl cmpb,
k-strcmp-finish jnz,
esi inc,
edi inc,
al al testb,
k-check-byte jnz,
bl bl testb,
k-check-byte jnz,

k-strcmp-finish label
edi pop,
esi pop,
ebx pop,
eax pop,
ret,

k-io-char label
$0 c,
$0 c,                              \ free

k-read label
ebx push,
ecx push,
edx push,
eax $3 $0 mov32#,                   \ syscall=read
ecx k-io-char @ $0 mov32#,
edx $1 $0 mov32#,

$80 int,

$0 cmp-al#,
k-read-finish jz,

ah $1 mov8#,
k-io-char @ $0 mov-al@32,

k-read-finish label
edx pop,
ecx pop,
ebx pop,
ret,

k-write label
eax push,
ebx push,
ecx push,
edx push,

k-io-char @ $0 mov-al!32,
eax $4 $0 mov32#,                   \ syscall=write
ecx k-io-char @ $0 mov32#,
edx $1 $0 mov32#,
$80 int,

edx pop,
ecx pop,
ebx pop,
eax pop,
ret,

k-string-src label
's' 'r' 'c' nul,

\ src: create file from stdin

\ Read an integer, N, in decimal from stdin.
\ Read a space.
\ Then, read a file name to create.
\ Read a newline.
\ Then, read N bytes from stdin and write to the new file.

k-src label
eax push,
ebx push,
ecx push,
edx push,
esi push,
edi push,

esi k-string-src @ $0 mov32#,
k-console-puts call32,

k-read call32,
k-read call32,
k-read call32,

ecx ecx xor,                      \ count=0
k-parse-count-loop label
k-read call32,
$20 cmp-al#,
k-got-count jz,

ecx ecx $A imul8#,                 \ count = count * 10
$30 sub-al#,
eax al movzx-b,
ecx eax add,                      \ count += digit

k-parse-count-loop jmp8,

k-got-count label
\ clear arguments
ecx push,
eax eax xor,
edx k-program mov32#,
ecx $800 $0 mov32#,

k-src-args-zeroloop label
[edx] al movb!,
edx inc,
ecx dec,
k-src-args-zeroloop jnz,
ecx pop,

ecx push,
ecx k-program mov32#,
k-get-filename-loop label
k-read call32,

$A cmp-al#,
k-got-filename jz,
[ecx] al movb!,
ecx inc,
k-get-filename-loop jmp8,
k-got-filename label
ecx pop,

esi k-program mov32#,
k-console-puts call32,

\ open filename for write
ecx push,
ebx k-program mov32#,
eax $5 $0 mov32#,                   \ syscall_open
ecx $241 $0 mov32#,                 \ O_TRUNC | O_CREAT | O_WRONLY
edx $180 $0 mov32#,                 \ owner read and write permissions
$80 int,
ecx pop,
edx eax mov,

\ edx has the open file number

k-read-write-loop label
ecx ecx test,
k-src-finish jz,
ebx ebx xor,                      \ ebx=0=stdin
k-read call32,
ebx edx mov,                      \ prepare to write
k-write call32,
ecx dec,                          \ count--
k-read-write-loop jmp8,

k-src-finish label
edi pop,
esi pop,
edx pop,
ecx pop,
ebx pop,
eax pop,
ret,

k-cmd-args label
k-program d,
k-argument d,

k-cmd-env label
$0 $0 d,

k-handle-other-command label
eax push,
ebx push,
ecx push,
edx push,
esi push,

k-enable-flush @ $0 [32] $0 cmp@32-8#,
k-clear-args jz,
k-flush-disk call32,

k-clear-args label
\ clear arguments
edx k-program mov32#,
[edx] al movb!,
edx inc,
eax eax xor,
ecx $7FF $0 mov32#,
k-other-args-zeroloop label
[edx] al movb!,
edx inc,
ecx dec,
k-other-args-zeroloop jnz,

\ Enable interrupts before launching the program.
eax inc,
k-have-userspace @ $0 mov-acc!32,
sti,

edx k-program-tail mov32#,
k-get-program-name label
k-read call32,
$20 cmp-al#,
k-got-program-name jz,
[edx] al movb!,
edx inc,
k-get-program-name jmp8,

k-got-program-name label
edx k-argument mov32#,
k-get-argument1-loop label
k-read call32,
$A cmp-al#,
k-got-argument1 jz,
[edx] al movb!,
edx inc,
k-get-argument1-loop jmp8,

k-got-argument1 label
esi k-program mov32#,
k-console-puts call32,

esi k-argument mov32#,
k-console-puts call32,

ebx k-program mov32#,
ecx k-cmd-args @ $0 mov32#,
edx k-cmd-env @ $0 mov32#,
k-handle-syscall-execve call32,

esi pop,
edx pop,
ecx pop,
ebx pop,
eax pop,
ret,

k-enable-flush label
$0 $0 d,

k-flush-disk label
eax push,
\ copy memory file /dev/hda to the boot disk
ebx k-str-dev-hda @ $0 mov32#,
k-find-file call32,
eax $1 negate cmp8#,
k-ok-flush jnz,

k-error-exit label
esi k-str-error-no-writes @ $0 mov32#,
k-console-puts call32,

\ one space to flush last line
al $20 mov8#,
k-console-putc call32,
eax pop,
ret,

k-ok-flush label
\ get file address to read
eax $4 shl#,
k-files add-eax#,
esi [eax] $4 +off mov@+,           \ file_address
ebx [eax] $8 +off mov@+,           \ bytes_to_write = file_length

\ print length
eax ebx mov,
ecx $4 $0 mov32#,
k-shift-loop label
eax $18 ror#,
k-console-put-hex call32,
ecx dec,
k-shift-loop jnz,
al $A mov8#,
k-console-putc call32,

\ set starting disk location to write
ecx ecx xor,

k-sector-loop label
\ Copy 512 bytes to the real-mode disk buffer.
ecx push,                         \ save disk location
edi k-disk-buffer mov32#,
ecx $200 $0 mov32#,
rep, movsb,
ecx pop,

\ Write that buffer to the boot disk.
esi push,                         \ save our location in the file
esi k-disk-seg-off mov32#,        \ addr 0x40000
eax $1 $0 mov32#,                   \ num_sectors = 1
k-write-sectors call32,
esi pop,

ebx $200 $0 sub32#,                 \ bytes_to_write -= 512

k-sector-loop jg,

al $20 mov8#,
k-console-putc call32,
eax pop,
ret,

k-str-build-finished label
'B' 'u' 'i' 'l' 'd' space, 'f' 'i' 'n' 'i' 's' 'h' 'e' 'd' '.' nul,

k-str-error-no-writes label
'E' 'R' 'R' 'O' 'R' ':' space, 'n' 'o' space, 'h' 'd' 'a' space, 'w' 'r' 'i' 't' 'e' 's' '!' nul,

k-str-dev-hda label
'/' 'd' 'e' 'v' '/' 'h' 'd' 'a' nul,

k-str-e820 label
'/' 'e' '8' '2' '0' nul,

k-internalshell label
\ File 3 holds the optional memory map. File 4 always names the seed.
\ clear file name table
edi k-names mov32#,
ecx $0 $E0 mov32#,
eax eax xor,
rep, stosb,

\ check for an E820 memory map
k-map-size mov-acc@32,
eax eax test,
k-no-e820 jz,
k-map-length mov-acc!32,
k-map-address [32] k-map-data movd!32#,
esi k-str-e820 @ $0 mov32#,
edi k-map-name mov32#,
ecx $6 $0 mov32#,
rep, movsb,

k-no-e820 label
\ Register /seed-forth as file 4. Each name occupies 1024 bytes.
edi k-seed-name mov32#,
eax $732F $6565 mov32#,             \ "/see"
stosd,
eax $2D64 $6F66 mov32#,             \ "d-fo"
stosd,
eax $7472 $68 mov32#,               \ "rth" and NUL
stosd,

\ Expose the resident code through /seed-forth for the exporter.
edi k-seed-address mov32#,        \ descriptor 4 + 4
eax k-resident-base mov32#,
stosd,                            \ file address
k-resident-end mov-acc@32,
eax k-resident-base sub32#,
stosd,                            \ file length in bytes

k-stage2-stdin label
\ The first command record starts at k-stdin-sector.
k-files [32] k-stdin-sector $0 movd!32#,

k-after-set-stdin label
\ Start at the end of the buffer to trigger the first 64-sector read.
o-size, k-stdin-offset [32] $7FFF movw!32#,
o-size, k-cwd [32] $2F movw!32#,   \ proc[0].cwd = "/"
o-size, $1100 $2 [32] $2F movw!32#,  \ proc[1].cwd = "/"

\ clear file descriptors for process 0
edi k-proc-files mov32#,
ecx $E00 $0 mov32#,
eax eax xor,
rep, stosb,

\ read from stdin
ebx ebx xor,

k-process-command label
k-read call32,
$0 cmp-al#,
k-build-finished jz,

k-check-src-command label
$73 cmp-al#,                       \ s begins a source record
k-check-flush-command jnz,

k-handle-src-command label
k-src call32,
k-process-command jmp8,

k-check-flush-command label
$66 cmp-al#,                       \ f requests a disk flush
k-call-handle-other-command jnz,

k-handle-flush-command label
k-read call32,                    \ read the newline
k-enable-flush @ $0 [32] inc!32,
k-process-command jmp8,

k-call-handle-other-command label
k-handle-other-command call32,
k-process-command jmp8,

k-build-finished label
esi k-str-build-finished @ $0 mov32#,
k-console-puts call32,

k-flush-disk call32,

k-shell-reboot label
k-reboot jmp32,

k-kernel-end label
