.intel_syntax noprefix
.code16
.arch i8086
.global ctl_start
.text
ctl_start:
 push cs
 pop ds
 cld
 mov ax,0x3306
 int 0x21
 cmp bx,0x1606 # DOS 6.22 true version
 jne wrongdos
 mov dx,offset critical
 mov ax,0x2524
 int 0x21
 # Forbid redirected standard input/output (including to the CF).
 mov ax,0x4400
 xor bx,bx
 int 0x21
 jc console_fail
 test dl,0x80
 jz console_fail
 mov ax,0x4400
 mov bx,1
 int 0x21
 jc console_fail
 test dl,0x80
 jz console_fail
 mov dx,offset intro
 call say
 mov si,0x81
 call spaces
 mov al,[si]
 cmp al,13
 je parsed
 cmp al,'/'
 jne usage
 inc si
 lodsb
 and al,0xdf
 mov [action],al
 cmp al,'R'
 jne arg_end
 lodsb
 and al,0xdf
 cmp al,'O'
 je arg_ro
 cmp al,'W'
 jne usage
 mov byte ptr [action],'W'
 jmp arg_end
arg_ro:
 mov byte ptr [action],'O'
arg_end:
 call spaces
 cmp byte ptr [si],13
 jne usage
parsed:
 cmp byte ptr [action],'P'
 jne parsed_action
 mov byte ptr [action],0
parsed_action:
 mov ah,0x52
 int 0x21
 mov ax,es:[bx+4]
 mov [sft],ax
 mov ax,es:[bx+6]
 mov [sft+2],ax
 les bx,es:[bx]
 mov cx,26
find_dpb:
 cmp bx,0xffff
 je missing
 push es
 push bx
 les di,es:[bx+0x13]
 cmp word ptr es:[di+11],0x4853
 jne next_dpb
 cmp word ptr es:[di+13],0x4350
 jne next_dpb
 cmp word ptr es:[di+15],0x5246
 jne next_dpb
 cmp byte ptr es:[di+17],'1'
 jne next_dpb
 cmp word ptr es:[di+20],0x173a
 jne next_dpb
 or di,di
 jnz next_dpb
 pop bx
 pop es
 mov [dpb],bx
 mov [dpb+2],es
 mov al,es:[bx]
 cmp al,2
 jb missing
 cmp al,25
 ja missing
 mov [drive],al
 add al,'A'
 mov [rootpath],al
 les di,es:[bx+0x13]
 jmp driver_found
next_dpb:
 pop bx
 pop es
 les bx,es:[bx+0x19]
 loop find_dpb
 jmp missing
driver_found:
 mov al,es:[di+10]
 mov [units],al
 mov ax,es:[di+6]
 mov [strategy],ax
 mov [strategy+2],es
 mov ax,es:[di+8]
 mov [entry],ax
 mov [entry+2],es
 mov al,0x80
 call request
 jc failed
 cmp byte ptr [action],0
 je show_status
 cmp byte ptr [units],1
 jne multi_refused
 cmp byte ptr [action],'O'
 je check_console_drive
 cmp byte ptr [action],'W'
 je check_console_drive
 cmp byte ptr [packet+15],1
 jne fixedmode
check_console_drive:
 # DOS prompt on A:; never change state from C: or inside Windows.
 mov ah,0x19
 int 0x21
 or al,al
 jnz need_a
 cmp byte ptr [action],'M'
 je mount
 cmp byte ptr [action],'U'
 je unmount
 cmp byte ptr [action],'S'
 je unmount
 cmp byte ptr [action],'O'
 je set_ro
 cmp byte ptr [action],'W'
 je set_rw
 jmp usage
unmount:
 cmp byte ptr [packet+13],1
 jne failed
 call prepare
 mov al,0x81
 call request
 jc failed
 mov dx,offset offmsg
 call say
 cmp byte ptr [action],'S'
 jne ok
 mov dx,offset swapmsg
 call say
 mov ah,0x08
 int 0x21
 cmp al,13
 jne ok
mount:
 mov al,0x80
 call request
 jc failed
 cmp byte ptr [packet+13],2
 jne failed
 call check_open
 jc busy
 mov dx,offset mountmsg
 call say
 mov al,0x82
 call request
 jc failed
 # Force DOS to re-read the drive and rebuild DPB. Driver refuses writes
 # until the changed-media Build BPB callback has completed.
 mov byte ptr [critical_seen],0
 les bx,[dpb]
 mov word ptr es:[bx+0x1f],0xffff
 mov dl,[drive]
 inc dl
 mov ah,0x32
 int 0x21
 push cs
 pop ds
 or al,al
 jnz rebuild_fail
 cmp byte ptr [critical_seen],0
 jne rebuild_fail
 mov dl,[drive]
 inc dl
 mov ah,0x36
 int 0x21
 cmp ax,0xffff
 je rebuild_fail
 cmp byte ptr [critical_seen],0
 jne rebuild_fail
 mov al,0x85
 call request
 jc rebuild_fail
 mov dx,offset onmsg
 call say
 jmp show_status
set_ro:
 cmp byte ptr [packet+13],1
 jne failed
 call prepare
 mov al,0x83
 call request
 jc failed
 jmp show_status
set_rw:
 cmp byte ptr [packet+13],1
 jne failed
 call prepare
 mov al,0x84
 call request
 jc failed
 jmp show_status
prepare:
 call check_open
 jc busy
 mov byte ptr [critical_seen],0
 mov dx,offset rootpath
 mov ah,0x3b
 int 0x21
 jc failed
 mov dx,offset flushmsg
 call say
 mov ah,0x0d
 int 0x21
 cmp byte ptr [critical_seen],0
 jne failed
 call check_open
 jc busy
 ret
# Scan DOS 6.22 SFT chain for open local files on the actual C: DPB.
# SHARE may not be loaded; don't depend solely on driver open notifications.
check_open:
 les bx,[sft]
 mov bp,64
sft_table:
 cmp bx,0xffff
 je no_open
 dec bp
 jz open_found
 mov cx,es:[bx+4]
 cmp cx,1024
 ja open_found
 mov di,bx
 add di,6
 jc open_found
 jcxz sft_next
sft_entry:
 cmp word ptr es:[di],0
 je sft_skip
 test word ptr es:[di+5],0x8080
 jnz sft_skip
 mov ax,es:[di+7]
 cmp ax,[dpb]
 jne sft_skip
 mov ax,es:[di+9]
 cmp ax,[dpb+2]
 je open_found
sft_skip:
 add di,0x3b
 jc open_found
 loop sft_entry
sft_next:
 les bx,es:[bx]
 jmp sft_table
open_found:
 stc
 ret
no_open:
 clc
 ret
show_status:
 mov al,0x80
 call request
 jc failed
 mov dl,[rootpath]
 mov ah,2
 int 0x21
 mov dx,offset drive_msg
 call say
 mov dx,offset fixedmsg
 cmp byte ptr [packet+15],0
 je mode_print
 mov dx,offset remmsg
mode_print:
 call say
 mov al,[packet+13]
 mov dx,offset faultmsg
 cmp al,0
 je state_print
 mov dx,offset online_msg
 cmp al,1
 je state_print
 mov dx,offset offline_msg
 cmp al,2
 je state_print
 mov dx,offset pending_msg
state_print:
 call say
 cmp byte ptr [packet+13],1
 jne ok
 mov dx,offset modelmsg
 call say
 mov si,[packet+16]
 mov cx,40
 call driver_text
 mov dx,offset fwmsg
 call say
 mov si,[packet+18]
 mov cx,8
 call driver_text
 mov dx,offset capmsg
 call say
 mov ax,[packet+20]
 mov dx,[packet+22]
 mov cx,11
cap_shift:
 shr dx,1
 rcr ax,1
 loop cap_shift
 call decimal32
 mov dx,offset mibmsg
 call say
 mov dx,offset ro_msg
 cmp byte ptr [packet+14],0
 je access_print
 mov dx,offset rw_msg
access_print:
 call say
 # List DOS drive letters belonging to the same device header. No raw I/O.
 mov dx,offset unitsmsg
 call say
 mov ah,0x52
 int 0x21
 les bx,es:[bx]
 mov cx,26
list_units:
 cmp bx,0xffff
 je list_done
 cmp word ptr es:[bx+0x13],0
 jne list_next
 mov ax,es:[bx+0x15]
 cmp ax,[entry+2]
 jne list_next
 push es
 push bx
 push cx
 mov al,es:[bx+1]
 mov [packet+1],al
 mov dl,es:[bx]
 add dl,'A'
 mov ah,2
 int 0x21
 mov dx,offset list_lba_msg
 call say
 mov al,0x87
 call request
 jc list_query_fail
 mov ax,[packet+16]
 mov dx,[packet+18]
 call decimal32
 mov dx,offset list_size_msg
 call say
 mov ax,[packet+20]
 mov dx,[packet+22]
 call decimal32
 jmp list_query_done
list_query_fail:
 mov dx,offset list_unknown_msg
 call say
list_query_done:
 mov byte ptr [packet+1],0
 mov dx,offset units_end
 call say
 pop cx
 pop bx
 pop es
list_next:
 les bx,es:[bx+0x19]
 loop list_units
list_done:
 mov dx,offset units_end
 call say
 jmp ok
multi_refused:
 mov dx,offset multimsg
 jmp error_msg
# Direct far calls with DOS-style packet, outside DOS critical sections.
request:
 mov [packet+2],al
 mov word ptr [packet+3],0
 push ds
 push ds
 pop es
 mov bx,offset packet
 lcall [strategy]
 lcall [entry]
 pop ds
 mov ax,[packet+3]
 test ax,0x8000
 jnz request_bad
 test ax,0x0100
 jz request_bad
 clc
 ret
request_bad:
 stc
 ret
driver_text:
 push ds
 mov ax,[entry+2]
 mov ds,ax
text_loop:
 lodsb
 mov dl,al
 push cx
 push si
 mov ah,2
 int 0x21
 pop si
 pop cx
 loop text_loop
 pop ds
 ret
decimal32:
 mov bx,10
 mov di,offset digits_end
num_loop:
 mov si,ax
 mov ax,dx
 xor dx,dx
 div bx
 mov bp,ax
 mov ax,si
 div bx
 add dl,'0'
 dec di
 mov [di],dl
 mov dx,bp
 or ax,ax
 jnz num_loop
 or dx,dx
 jnz num_loop
 mov dx,di
 jmp say
spaces:
 cmp byte ptr [si],32
 je next_space
 cmp byte ptr [si],9
 jne spaces_done
next_space:
 inc si
 jmp spaces
spaces_done:
 ret
critical:
 mov byte ptr cs:[critical_seen],1
 mov al,3
 iret
say:
 mov ah,9
 int 0x21
 ret
console_fail:
 mov dx,offset consolemsg
 jmp error_msg
wrongdos:
 mov dx,offset dosmsg
 jmp error_msg
missing:
 mov dx,offset missingmsg
 jmp error_msg
fixedmode:
 mov dx,offset fixederr
 jmp error_msg
need_a:
 mov dx,offset amsg
 jmp error_msg
busy:
 mov dx,offset busymsg
 jmp error_msg
rebuild_fail:
 mov al,0x86
 call request
 mov dx,offset rebuildmsg
 jmp error_msg
failed:
 mov dx,offset failmsg
 jmp error_msg
usage:
 mov dx,offset helpmsg
 jmp error_msg
error_msg:
 call say
 mov ax,0x4c01
 int 0x21
ok:
 mov ax,0x4c00
 int 0x21
strategy: .long 0
entry: .long 0
dpb: .long 0
sft: .long 0
packet: .byte 30,0,0
 .space 21
 .word 0x173a
 .space 4
digits: .space 10
digits_end: .byte 36
action: .byte 0
critical_seen: .byte 0
units: .byte 0
drive: .byte 0
unitsmsg: .ascii "Mounted DOS volumes:\r\n$"
list_lba_msg: .ascii ": Start LBA $"
list_size_msg: .ascii ", sectors $"
list_unknown_msg: .ascii "unavailable$"
units_end: .ascii "\r\n$"
multimsg: .ascii "Multiple volumes: access mode changes require reboot.\r\n$"
rootpath: .asciz "?:\\"
drive_msg: .ascii ": LPTSTORE drive\r\n$"
intro: .ascii "LPTSTORE 0.0.4 CF Manager\r\n$"
helpmsg: .ascii "CFUTIL [/U | /M | /S | /RO | /RW]\r\n$"
consolemsg: .ascii "Run CFUTIL directly without redirection.\r\n$"
dosmsg: .ascii "Requires MS-DOS 6.22.\r\n$"
missingmsg: .ascii "LPTSTORE 0.0.4 driver not found.\r\n$"
fixederr: .ascii "Fixed mode. Boot with /SUPSWAP first.\r\n$"
amsg: .ascii "Exit Windows/apps and switch to A: first.\r\n$"
busymsg: .ascii "Open CF files or invalid DOS file table; no change made.\r\n$"
rebuildmsg: .ascii "DOS media rebuild failed. Reboot before use.\r\n$"
failmsg: .ascii "Operation failed. Do not remove media unless safely unmounted.\r\n$"
flushmsg: .ascii "Flushing DOS buffers...\r\n$"
offmsg: .ascii "Drive unmounted. Safe to switch OFF external reader.\r\n$"
swapmsg: .ascii "Replace CF with reader OFF, switch reader ON, press ENTER.\r\nAny other key leaves Drive unmounted.\r\n$"
mountmsg: .ascii "Detecting card and rebuilding DOS media state...\r\n$"
onmsg: .ascii "Drive mounted. Configured access restored.\r\n$"
fixedmsg: .ascii "Mode: fixed\r\n$"
remmsg: .ascii "Mode: removable\r\n$"
online_msg: .ascii "Drive online\r\n$"
offline_msg: .ascii "Drive safely unmounted\r\n$"
faultmsg: .ascii "Drive offline after fault; reboot required\r\n$"
pending_msg: .ascii "Drive rebuild pending; writes blocked\r\n$"
modelmsg: .ascii "Model: $"
fwmsg: .ascii "\r\nFirmware: $"
capmsg: .ascii "\r\nCapacity: $"
mibmsg: .ascii " MiB (whole)$"
ro_msg: .ascii "\r\nAccess: read-only\r\n$"
rw_msg: .ascii "\r\nAccess: read/write\r\n$"
