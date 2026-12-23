# Link at 0x7c00, where the BIOS puts this sector. DL identifies the disk.
# The source is trusted. It must balance both stacks and keep growing
# definitions clear of unread input. No memory bounds are checked.
.intel_syntax noprefix
.code16
.equ sys, 0x8059000
.global start
start:
    cli
    xor ax,ax
    mov ds,ax
    mov ss,ax
    mov sp,0x7c00
    sti
    # BIOS extended reads take a disk address packet at DS:SI.
    # Save CX, SI and DL around each read. The BIOS must preserve DS.
    # Read 64 sectors each from LBA 1, 65, 129 and 193. They form one
    # contiguous input stream at 0x40000 through 0x5ffff in RAM.
    mov si,offset dap
    mov cx,4
read:
    mov ah,0x42
    pusha
    int 0x13
    popa                     # Preserve the carry flag from the BIOS.
    jc fail
    # One addition updates two adjacent bytes in the packet. Add 8 to
    # the segment's high byte (32 KiB) and 64 to the low byte of the LBA.
    # The LBA byte wraps only after the final read.
    add word ptr [si+7],0x4008
    loop read

    # Enable A20 via the PC's fast gate. CR0 bit 0 starts clear in real
    # mode, so INC sets just that bit. The far jump loads the code selector.
    cli
    cld
    in al,0x92
    or al,2
    out 0x92,al
    lgdt [gdt]
    mov eax,cr0
    inc ax
    mov cr0,eax
    ljmp 8,boot32

# The unused first GDT entry shares eight bytes with the error path and
# the GDT pointer. Selectors 8 and 16 map code and data from address zero.
gdt0:
fail:
    cli
    hlt
gdt:
    .word 23
    .long gdt-2
    .quad 0xcf9a000000ffff
    .quad 0xcf92000000ffff

.code32
boot32:
    mov cl,16                # LOOP left CX zero. Selectors use its low 16 bits.
    mov ds,ecx
    mov ss,ecx
    mov es,ecx
    # Flat 32-bit physical addresses, paging off. The return stack grows
    # down from 0x30000 and new code grows up from there toward the input.
    # The data stack grows down from sys. Provide RAM through sys+47.
    mov esp,0x30000
    mov esi,sys
    mov edi,esi
    xor eax,eax
    push 12
    pop ecx
    # Clear six eight-byte cells. Each small store leaves the rest zero.
    # +0 mode (0 interpret, 1 compile)    +8 newest header
    # +16 next free byte (HERE)         +24 saved by find in reader.fth
    # +32 next input byte               +40 BIOS drive
    rep stosd
    mov [esi+40],dl
    mov word ptr [esi+8],offset hcolon
    mov [esi+16],esp
    mov byte ptr [esi+34],4     # Byte 2 of the input address makes 0x40000.
    jmp next

# Forth calling convention. EDX:EAX holds the top 64-bit cell, high:low.
# ESI points at the cell beneath it, low half first. EBX, ECX, EDI and
# EBP are scratch. Keep DF clear. PUSH 0 pads a 32-bit return address to
# one cell on the ESP stack. Every Forth word returns with RET 4.
run:
    # Restore the top saved by next before executing the matched word.
    lodsd
    xchg edx,eax
    lodsd
    xchg edx,eax
    push 0
    call ebx
next:
    # Save the top so the scanner can reuse its registers. At startup
    # this saves a dummy cell beneath the empty logical stack.
    push 0
    call dpush
pushed:
    # Save the data stack pointer while ESI points into the input.
    push esi
    call token
    mov ebx,[ebp+8]

# Walk from newest to oldest. Each header is a tag byte, a length byte,
# the exact name bytes and then executable code. A name wins even when
# all its characters are digits. POPAD preserves the comparison flags.
search:
    test ebx,ebx
    jz number
    movzx eax,byte ptr [ebx]
    cmp [ebx+1],cl
    jne miss
    lea edi,[ebx+2]
    pushad
    repe cmpsb
    popad
    je found
miss:
    # Bits 1..7 give the distance back in bytes. A zero distance means
    # the previous header's absolute address is stored before the tag.
    shr eax,1
    jnz shortlink
    mov ebx,[ebx-4]
shortlink:
    sub ebx,eax
    jmp search
found:
    # Bit 0 marks immediate words. In mode 0 run any word. In mode 1
    # run immediate words and compile calls to the others.
    pop esi
    lea ebx,[edi+ecx]
    and al,1
    cmp al,[ebp]
    jae run
    jmp compile

# No match. Accumulate unsigned decimal digits modulo 2^64. For a value
# hi*2^32 + lo, only the low 32 bits of hi*10 can affect the result.
number:
    mul ebx                  # EBX=0 on failed lookup, so EDX:EAX=0.
digit:
    xchg eax,ebx             # Park lo. EAX now holds zero or the previous digit.
    lodsb
    sub al,48
    cmp al,9
    ja error
    xchg eax,ebx
    imul edi,edx,10          # Keep hi*10 while MUL overwrites EDX:EAX.
    push 10
    pop edx
    mul edx                  # Full 64-bit product of previous low part and 10.
    add eax,ebx              # Fold in this digit.
    adc edx,edi              # Add high part and carry, wrapping modulo 2^64.
    loop digit
    pop esi
    # ECX is now zero. In interpret mode the number is already on top.
    # Otherwise save lo and compile a call to dup before loading the number.
    cmp [ebp],ecx
    je next
    push eax
    mov bx,offset dpush      # Upper half of EBX is still zero.

# Emit 6A 00 E8 followed by a four-byte displacement. Back up one byte
# to overwrite the spare zero. CALL measures from the end of that field,
# so the displacement is target - (EDI + 4).
compile:
    mov edi,[ebp+16]
    mov eax,0xe8006a
    stosd
    dec edi
    lea eax,[ebx-4]
    sub eax,edi
    stosd
    dec ecx                  # Only a number arrived with ECX zero.
    jns advance
literal:
    mov al,0xb8              # Emit MOV EAX,lo32 and MOV EDX,hi32.
    stosb
    pop eax
    stosd
    mov al,0xba
    stosb
    xchg eax,edx
    stosd
advance:
    mov [ebp+16],edi
    jmp pushed               # Compiling left the saved stack untouched.
error:
    hlt

# Scan in place. Return the token start in ESI, length in ECX and sys
# in EBP. Consume one delimiter (byte <= 32) and save the next address.
# Use names of 1..255 bytes. End the source with whitespace and zero
# padding. A leading backslash skips through a required line feed.
token:
    mov ebp,sys
    mov esi,[ebp+32]
skip:
    lodsb
    test al,al
    jz error
    cmp al,32
    jbe skip
    cmp al,92
    je comment
    push esi                 # Just past the first character.
    xor ecx,ecx
collect:
    inc cl                   # A name length must fit in one byte.
    jz error                 # Stop on the 256th byte, before writing a header.
    lodsb
    cmp al,32
    ja collect
    mov [ebp+32],esi
    pop esi
    dec esi                  # Point at the first character.
    ret
comment:
    lodsb
    cmp al,10
    jne comment
    jmp skip

# Built-ins fit within 127 bytes of the preceding header. The assembler
# computes each distance from the tags and the length from the name.
.macro word prev,name,imm=0
    .byte (.-\prev)*2+\imm
    .byte 2f-1f
1:  .ascii "\name"
2:
.endm

# Packet size and reserved byte, sector count, offset, segment, then LBA.
# The upper four bytes of the LBA double as dup's null previous pointer.
.balign 4
dap:
    .word 16,64,0,0x4000
    .quad 1
hdup:
    word hdup,dup
dpush:
    sub esi,8
    mov [esi],eax
    mov [esi+4],edx
    jmp done
hswap:
    word hdup,swap
    xchg eax,[esi]
    xchg edx,[esi+4]
    jmp done

# Addresses use the low 32 bits of a cell. Fetch reads the high half
# first because the low half replaces the address in EAX. Both stores
# consume the entire value below the address, even for a one-byte write.
hfetch:
    word hswap,@
    mov edx,[eax+4]
    mov eax,[eax]
    jmp done
hstore:
    word hfetch,!
    xchg eax,edi
    movsd
    movsd
    jmp drop
hcstore:
    word hstore,c!
    xchg eax,edi
    lodsd
    stosb
    lodsd
    jmp drop

# Combine the top two cells in memory, then drop to reload the result.
# ADC carries overflow from the low half into the high half.
hadd:
    word hcstore,+
    add [esi],eax
    adc [esi+4],edx
    jmp drop
hnand:
    word hadd,nand
    and [esi],eax
    and [esi+4],edx
    not dword ptr [esi]
    not dword ptr [esi+4]
    jmp drop
hdrop:
    word hnand,drop
drop:
    lodsd
    xchg eax,edx
    lodsd
    xchg eax,edx
    jmp done
hstate:
    word hdrop,state
    push 0
    call dpush
    mov eax,sys
    cdq                      # sys is positive, so its high half is zero.
done:
    ret 4

# The immediate semicolon (ASCII 59) appends C2 04 00, the encoding
# of RET 4. The fourth byte written by STOSD is free for the next use.
# The source must use semicolon only while compiling.
hsemi:
    .byte (.-hstate)*2+1,1,59
    pushad
    mov ebp,sys
    mov edi,[ebp+16]
    mov eax,0x4c2
    stosd
    dec edi
    dec byte ptr [ebp]
    jmp update

# Colon reads the new name, writes a full 32-bit link and points LATEST
# at the following tag. Publishing the header before compiling the body
# lets the definition call itself. PUSHAD protects the caller's data stack.
hcolon:
    word hsemi,:
    pushad
    call token
    mov edi,[ebp+16]
    mov eax,[ebp+8]
    stosd
    mov [ebp+8],edi
    xor eax,eax
    mov ah,cl
    stosw
    rep movsb
    inc byte ptr [ebp]
update:
    mov [ebp+16],edi
    popad
    jmp done
end:
.org 510
.word 0xaa55                 # BIOS signature bytes 55 AA.
