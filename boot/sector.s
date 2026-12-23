# BIOS loads this sector at 7C00 and passes the drive in DL. Set every
# segment we use to zero so a 16-bit address is a physical address.
#
# Between words, BX holds the top cell, [BP] the next and [BP+2] the third.
# BP grows down from 7000. The separate CALL stack grows down from 7800.
# Trusted source must balance both stacks and stay within their space.
# SI points to the next input byte. DX heads the dictionary. DI is the
# first free byte, advancing as we compile until clear resets it.
.intel_syntax noprefix
.code16
.equ buffer, 0x0600
.equ dictionary, 0x9800

.global start
start:
    cli
    ljmp 0, entry
entry:
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7800
    sti
    cld
    mov [drive], dl
    mov bp, 0x7000
    # Leave 7E00 through 8FFF for the image. Zero the assembler's label
    # slots, cursor and pass flag just once, before reading sector 1.
    mov di, 0x9000
    mov cx, 0x400
    rep stosw
    mov si, buffer+512
    call clear
next:
    call token
    # A token includes its trailing zero, so this matches only ";".
    cmp word ptr [di], ';'
    je enddef
    push si
    mov si, dx
# Search newest first. LODSW reads the link. CMPSB compares the name
# including its zero. XCHG preserves the comparison flags and leaves
# the next link in SI and, on a match, the first code address in AX.
search:
    test si, si
    jz number
    lodsw
    push di
    push cx
    repe cmpsb
    pop cx
    pop di
    xchg ax, si
    jne search
found:
    pop si
    cmp byte ptr [state], 0
    je run
    call compile
    jmp next
run:
    call ax
    jmp next
enddef:
    # Only state 1 (compiling) may end a definition. Append RET.
    dec byte ptr [state]
    jnz fail
    mov al, 0xc3
    stosb
    jmp next
number:
    # An unknown name must be an unsigned hexadecimal cell. Accept 0-9
    # and A-F. Check the high nibble before each shift to catch overflow.
    mov si, di
    xor cx, cx
digit:
    lodsb
    test al, al
    jz literal
    sub al, '0'
    cmp al, 9
    jbe ok
    sub al, 7
    cmp al, 10
    jb fail
    cmp al, 15
    ja fail
ok:
    test ch, 0xf0
    jnz fail
    shl cx, 4
    or cl, al
    jmp digit
literal:
    # Compiled literals push the same way as interpreted ones. Emit
    # CALL dup to save the old top, then MOV BX, imm16 to load the new.
    pop si
    cmp byte ptr [state], 0
    je value
    mov ax, offset dup
    call compile
    mov al, 0xbb
    stosb
    xchg ax, cx
    stosw
    jmp next
value:
    call dup
    mov bx, cx
    jmp next
compile:
    # E8 rel16 measures the distance from the end of this 3-byte CALL.
    sub ax, di
    sub ax, 3
    mov byte ptr [di], 0xe8
    inc di
    stosw
    ret

fail:
    # Print '?' on the BIOS console and halt.
    mov ax, 0x0e3f
    xor bx, bx
    int 0x10
    cli
stop:
    hlt
    jmp stop

get:
    # At the end of the buffer, read one sector via the BIOS disk
    # address packet. Only the low 16 bits of the sector number advance.
    cmp si, buffer+512
    jne have
    pusha
    mov si, offset dap
    mov dl, [drive]
    mov ah, 0x42
    int 0x13
    jc fail
    inc word ptr [lba]
    popa
    mov si, buffer
have:
    lodsb
    # A working program transfers control with go before zero padding.
    test al, al
    jz fail
    ret
token:
    # Reserve room for 63 bytes and a zero without wrapping DI. Borrow
    # this space for the token, then restore DI and return its size in CX.
    cmp di, -64
    jae fail
    call get
    cmp al, 32
    jbe token
    mov cx, 64
    push di
collect:
    dec cx
    jz fail
    stosb
    call get
    cmp al, 32
    ja collect
    mov byte ptr [di], 0
    inc di
    mov cx, di
    pop di
    sub cx, di
    # A lone backslash (92) starts a comment through the next LF.
    cmp word ptr [di], 92
    jne ready
skip:
    cmp al, 10
    je token
    call get
    jmp skip
ready:
    ret

# Built-in and compiled words share one layout. A two-byte link and
# a zero-terminated name are immediately followed by executable code.
.macro word prev, name
    .word \prev
    .asciz "\name"
.endm
dict:
    word 0, :
    # Link the new header now so the body can call itself. Keep the
    # name in place and begin compiling just past its terminating zero.
    xchg ax, dx
    mov dx, di
    stosw
    call token
    add di, cx
    inc byte ptr [state]
    ret
hdup:
    word dict, dup
dup:
    dec bp
    dec bp
    mov [bp], bx
    ret
hswap:
    word hdup, swap
    xchg [bp], bx
    ret
hover:
    word hswap, over
    call dup
    mov bx, [bp+2]
    ret
hadd:
    word hover, +
    add [bp], bx
    jmp drop
hsub:
    word hadd, -
    sub [bp], bx
    jmp drop
hmul:
    word hsub, *
    imul bx, [bp]
    jmp pop1
hnand:
    word hmul, nand
    and bx, [bp]
    not bx
    jmp pop1
hdrop:
    word hnand, drop
# Sums and differences are in [BP] and need drop. Products and NAND
# results are already in BX, so pop1 just frees the other operand.
drop:
    mov bx, [bp]
pop1:
    inc bp
    inc bp
    ret
hfetch:
    word hdrop, @
    mov bx, [bx]
    ret
hcfetch:
    word hfetch, c@
    movzx bx, byte ptr [bx]
    ret
hstore:
    word hcfetch, !
    # Both stores consume ( value address -- ). c! writes the low byte.
    mov ax, [bp]
    mov [bx], ax
    jmp pop2
hcstore:
    word hstore, c!
    mov ax, [bp]
    mov [bx], al
pop2:
    inc bp
    inc bp
    jmp drop
hemit:
    word hcstore, emit
    pusha
    mov al, bl
    mov ah, 0x0e
    xor bx, bx
    int 0x10
    popa
    jmp drop
hseek:
    word hemit, seek
    # Discard buffered input. The next get will refill at this sector.
    mov [lba], bx
    mov si, buffer+512
    jmp drop
hexit:
    word hseek, ?exit
    # In a definition, consume a flag. If true, discard the return
    # address into that definition so drop's RET goes to its caller.
    test bx, bx
    jz drop
    pop ax
    jmp drop
hgo:
    word hexit, go
    # Restore the boot drive for the new program. There is no return.
    mov dl, [drive]
    jmp bx
hclear:
    word hgo, clear
clear:
    # Forget user words. The second pass can reuse their space while
    # keeping every label address computed on the first pass.
    mov dx, offset hclear
    mov di, dictionary
    ret
.balign 4
dap:
    # Packet size in bytes, sector count, buffer offset and segment,
    # then the 64-bit logical block address of the next sector to read.
    .word 16, 1, buffer, 0
lba:
    .quad 1
drive: .byte 0
state: .byte 0
end:
    # Assembly fails if the code and data run into the BIOS signature.
.org 510
.word 0xaa55
