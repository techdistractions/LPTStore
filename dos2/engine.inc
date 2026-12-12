# EPAT protocol sequences based on Linux epat.c, Grant R. Guenther,
# GPL-2.0-or-later. Native access from Sharp 3.0B ROM.
.macro D v
 mov al,\v
 call w0
.endm
.macro C v
 mov al,\v
 call w2
.endm
.macro WR r,v
 D (0x60+\r)
 C 1
 D \v
 C 4
.endm
.macro WI r,v
 WR (0x18+\r),\v
.endm
# write data / control. Native mirrors BIOS shadow+word commit.
w0:
 cmp byte ptr [native],0
 jne n0
 mov dx,0x3bc
 out dx,al
 ret
n0:
 pushf
 cli
 mov es:[0x1fb8],al
 mov ax,es:[0x1fb8]
 mov es:[0x6940],ax
 popf
 ret
w2:
 cmp byte ptr [native],0
 jne n2
 mov dx,0x3be
 out dx,al
 ret
n2:
 pushf
 cli
 mov ah,es:[0x1fb9]
 and ah,0xc0
 and al,0x3f
 or al,ah
 mov es:[0x1fb9],al
 mov ax,es:[0x1fb8]
 mov es:[0x6940],ax
 popf
 ret
r1:
 cmp byte ptr [native],0
 jne n1
 mov dx,0x3bd
 in al,dx
 ret
n1:
 mov al,es:[0x6920]
 xor al,0x80
 ret
# CPP command in AL
cpp:
 push ax
 C 4
 D 0x22
 D 0xaa
 D 0x55
 D 0
 D 0xff
 D 0x87
 D 0x78
 pop ax
 call w0
 C 4
 C 5
 C 4
 D 0xff
 ret
disconnect:
 mov al,0x30
 call cpp
 mov al,byte ptr [saved]
 call w0
 mov al,byte ptr [saved+1]
 call w2
 ret
# internal version register 0xb, mode 0
version:
 D 0xb
 C 1
 C 3
 call r1
 mov bl,al
 C 4
 call r1
 and al,0xf0
 mov cl,4
 shr bl,cl
 or al,bl
 ret
# Read ATA status register via EPAT mode 0, preserve loop registers.
read_status:
 push bx
 push cx
 D 0x1f
 C 1
 C 3
 call r1
 mov bl,al
 C 4
 call r1
 and al,0xf0
 mov cl,4
 shr bl,cl
 or al,bl
 mov [status],al
 pop cx
 pop bx
 ret
# Bounded polls: 16384 status reads max, even if the BIOS clock stops.
# Stage 1: ready (not busy, no DRQ, DRDY), stage 2: DRQ,
# stage 3: command completed (no busy or DRQ). Ignore stale ERR only before command.
wait_ready:
 mov byte ptr [stage],1
 jmp poll
wait_drq:
 mov byte ptr [stage],2
 jmp poll
wait_done:
 mov byte ptr [stage],3
poll:
 mov cx,16384
poll_next:
 call read_status
 cmp al,0xff
 je poll_fail
 # A zero status is not a completed write on this ATA device.
 cmp byte ptr [operation],4
 je poll_status_valid
 or al,al
 jz poll_again
poll_status_valid:
 test al,0x80
 jnz poll_again
 cmp byte ptr [stage],1
 je poll_ready
 test al,0x21
 jnz poll_fail
 cmp byte ptr [stage],2
 je poll_drq
 test al,8
 jz poll_success
 jmp poll_again
poll_ready:
 and al,0x48
 cmp al,0x40
 je poll_success
 jmp poll_again
poll_drq:
 test al,8
 jnz poll_success
poll_again:
 loop poll_next
poll_fail:
 stc
 ret
poll_success:
 clc
 ret
block_start:
 D 7
 C 1
 C 3
 D 0xff
 ret
block_end:
 D 0
 C 4
 ret
# Known-good R5 nibble handshake, store bytes rather than compare pattern.
read_block:
 call block_start
 xor si,si
byte_loop:
 cmp si,511
 jne notlast
 D 0xfd
notlast:
 mov bx,si
 and bl,1
 mov al,bl
 add al,6
 call w2
 call r1
 mov bh,al
 test al,8
 jnz second_done
 mov al,bl
 add al,4
 call w2
 call r1
second_done:
 and al,0xf0
 mov cl,4
 shr bh,cl
 or al,bh
 mov [di],al
 inc di
 inc si
 cmp si,512
 jb byte_loop
 jmp block_end
# Same native control writes, inline with shadow update and interrupt protection.
.macro FC v
 pushf
 cli
 mov ax,es:[0x1fb8]
 and ah,0xc0
 or ah,\v
 mov es:[0x1fb9],ah
 mov es:[0x6940],ax
 popf
.endm
.macro FR
 mov al,es:[0x6920]
 xor al,0x80
.endm
.macro BYTE ph
 FC (6+\ph)
 FR
 mov bl,al
 test al,8
 jnz 1f
 FC (4+\ph)
 FR
1:
 and al,0xf0
 shr bl,cl
 or al,bl
 mov [di],al
 inc di
.endm
.macro CACHE_INIT
 mov ah,dh
 and ah,0xc0
 or ah,6
 mov bh,ah
 inc bh
.endm
.macro CB ph
 .if \ph == 0
 mov dh,ah
 .else
 mov dh,bh
 .endif
 mov [0x1fb9],dh
 mov [0x6940],dx
 mov al,[0x6920]
 mov bl,al
 test al,8
 jnz 1f
 xor dh,2
 mov [0x1fb9],dh
 mov [0x6940],dx
 mov al,[0x6920]
1:
 and al,0xf0
 shr bl,cl
 or al,bl
 xor al,0x88
 stosb
.endm
.macro R10GROUP name,byteop,setup
read_\name:
 call block_start
 push ds
 push es
 push es
 pop ds
 push cs
 pop es
 mov cl,4
 mov si,15
2:
 pushf
 cli
 mov dx,[0x1fb8]
 .ifnb \setup
 \setup
 .endif
 .rept 16
 \byteop 0
 \byteop 1
 .endr
 popf
 dec si
 jz 3f
 jmp 2b
3:
 pushf
 cli
 mov dx,[0x1fb8]
 .ifnb \setup
 \setup
 .endif
 .rept 15
 \byteop 0
 \byteop 1
 .endr
 popf
 pop es
 pop ds
 mov cl,4
 BYTE 0
 D 0xfd
 BYTE 1
 jmp block_end
.endm
R10GROUP cached,CB,CACHE_INIT

# EPAT SPP 8-bit write, Linux epat_write_block modes 0-2.
# Two distinct native commits per byte: data first, then phase toggle.
# Interrupts disabled only for 8-byte groups, preserving incoming IF.
write_block:
 D 0x67
 C 1
 C 5
 mov cx,64
write_group:
 pushf
 cli
 mov ah,es:[0x1fb9]
 .rept 8
 lodsb
 mov es:[0x1fb8],al
 mov es:[0x6940],ax
 xor ah,1
 mov es:[0x1fb9],ah
 mov es:[0x6940],ax
 .endr
 popf
 dec cx
 jz write_finish
 jmp write_group
write_finish:
 C 7
 C 4
 ret
