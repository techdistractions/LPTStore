.intel_syntax noprefix
.code16
.arch i8086
.global _start
.global scratch
.extern ctl_start,bench_start,test_start,probe_start,format_mode
.text
_start:
 push cs
 pop ds
 push cs
 pop es
 cld
 mov ax,[2]
 mov bx,cs
 sub ax,bx
 cmp ax,0x1000
 jb badmem
 mov ax,0x3306
 int 0x21
 cmp bx,0x1606
 jne baddos
 mov si,0x81
 call spaces
 cmp byte ptr [si],13
 je ctl
 cmp byte ptr [si],'/'
 jne help
 inc si
 lodsb
 and al,0xdf
 cmp al,'?'
 je help
 cmp al,'B'
 je bench
 cmp al,'T'
 je test
 cmp al,'P'
 je partition
 cmp al,'F'
 je format
ctl:
 jmp ctl_start
bench:
 call tail
 jmp bench_start
test:
 call tail
 jmp test_start
partition:
 call tail
 call loaded
 jc mounted_partitions
 jmp offline
mounted_partitions:
 # CFCTL status lists all drive letters; /P parsed as status there.
 jmp ctl_start
format:
 cmp byte ptr [si],'2'
 je fmt_two
 cmp byte ptr [si],'4'
 je fmt_four
 mov ax,[si]
 cmp ax,0x3631 # 16
 je fmt16
 cmp ax,0x3233 # 32
 jne fmt_fat16
 mov byte ptr [format_mode],32
 jmp fmt_args
fmt_fat16:
 and ax,0xdfdf
 cmp ax,0x5441 # AT
 jne help
 cmp word ptr [si+2],0x3631 # 16
 jne help
 mov byte ptr [format_mode],64
 add si,2
 jmp fmt_args
fmt_two:
 mov byte ptr [format_mode],2
 inc si
 jmp fmt_tail
fmt_four:
 mov byte ptr [format_mode],4
 inc si
 jmp fmt_tail
fmt16:
 mov byte ptr [format_mode],16
fmt_args:
 add si,2
fmt_tail:
 call tail
 call loaded
 jc loaded_error
offline:
 # Direct probe/format only on A: and real console, with no mounted driver.
 mov ah,0x19
 int 0x21
 or al,al
 jnz need_a
 mov ax,0x4400
 xor bx,bx
 int 0x21
 jc console_error
 test dl,0x80
 jz console_error
 mov ax,0x4400
 mov bx,1
 int 0x21
 jc console_error
 test dl,0x80
 jz console_error
 jmp probe_start
# CFUTIL is DOS 6.22 only; scan entire DPB chain before raw I/O.
# Carry set if driver found OR chain is suspicious (fail closed).
loaded:
 mov ah,0x52
 int 0x21
 les bx,es:[bx]
 mov cx,26
scan:
 cmp bx,0xffff
 je no_driver
 push es
 push bx
 les di,es:[bx+0x13]
 cmp word ptr es:[di+11],0x4853
 jne next
 cmp word ptr es:[di+13],0x4350
 jne next
 cmp word ptr es:[di+15],0x5246
 jne next
 cmp byte ptr es:[di+17],'1'
 je found
next:
 pop bx
 pop es
 les bx,es:[bx+0x19]
 loop scan
 stc
 ret
found:
 pop bx
 pop es
 stc
 ret
no_driver:
 clc
 ret
spaces:
 cmp byte ptr [si],32
 je skip
 cmp byte ptr [si],9
 jne done
skip:
 inc si
 jmp spaces
done:
 ret
tail:
 call spaces
 cmp byte ptr [si],13
 jne help
 ret
badmem:
 mov dx,offset memmsg
 jmp error
baddos:
 mov dx,offset dosmsg
 jmp error
loaded_error:
 mov dx,offset loadedmsg
 jmp error
need_a:
 mov dx,offset amsg
 jmp error
console_error:
 mov dx,offset consolemsg
 jmp error
help:
 mov dx,offset helpmsg
 mov ah,9
 int 0x21
 mov ax,0x4c00
 int 0x21
error:
 mov ah,9
 int 0x21
 mov ax,0x4c01
 int 0x21
memmsg: .ascii "CFUTIL requires 64 KiB free conventional memory.\r\n$"
dosmsg: .ascii "CFUTIL requires MS-DOS 6.22.\r\n$"
loadedmsg: .ascii "Refused: LPTSTORE installed. Reboot with F5 to skip CONFIG.SYS.\r\n$"
amsg: .ascii "Run from A: with Windows and disk caches closed.\r\n$"
consolemsg: .ascii "Direct console required.\r\n$"
helpmsg: .ascii "CFUTIL 0.0.4 - DOS 6.22\r\n"
 .ascii "CFUTIL       status / identity\r\n"
 .ascii " /M mount    /U unmount   /S swap (requires /SUPSWAP)\r\n"
 .ascii " /RO read-only            /RW read/write\r\n"
 .ascii " /B file benchmark        /T read integrity + high sectors\r\n"
 .ascii " /P partition/volume probe (read-only)\r\n"
 .ascii " /F16 partition + format up to 16 MiB FAT12\r\n"
 .ascii " /F32 partition + format near 32 MB FAT12\r\n"
 .ascii " /F2 /F4 erase card; create 2 or 4 FAT12 partitions\r\n"
 .ascii " /FAT16 partition + format FAT16 (32 MB to ~2 GiB)\r\n"
 .ascii " Format commands ERASE spare cards; boot F5 first.\r\n$"
.bss
.align 2
scratch: .space 33792
