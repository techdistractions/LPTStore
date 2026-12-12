.intel_syntax noprefix
.code16
.arch i8086
.global test_start
.text
test_start:
 push cs
 pop ds
 push cs
 pop es
 cld
 mov ax,[2]
 mov bx,cs
 sub ax,bx
 cmp ax,0x1000
 jae mem_ok
 mov dx,offset memmsg
 jmp fail
mem_ok:
 mov dx,offset intro
 call puts
 mov ah,0x30
 int 0x21
 cmp al,6
 jne fail_version
 # Install private critical-error handler (Fail); DOS restores INT24 on exit.
 mov dx,offset critical
 mov ax,0x2524
 int 0x21
 mov ah,0x52
 int 0x21
 les bx,es:[bx]
 mov cx,26
scan:
 cmp bx,0xffff
 je missing
 push es
 push bx
 les di,es:[bx+0x13]
 cmp word ptr es:[di+11],0x4853 # SH
 jne notours
 cmp word ptr es:[di+13],0x4350 # PC
 jne notours
 cmp word ptr es:[di+15],0x5246 # FR
 jne notours
 cmp byte ptr es:[di+17],'1'
 jne notours
 mov si,es:[di+18]
 mov ax,es:[si+12]
 mov [mount_ticks],ax
 mov ax,es:[si]
 mov dx,es:[si+2]
 mov [start_lba],ax
 mov [start_lba+2],dx
 mov ax,es:[si+4]
 mov dx,es:[si+6]
 mov [volume_sectors],ax
 mov [volume_sectors+2],dx
 pop bx
 pop es
 mov al,es:[bx]
 cmp al,2
 jb missing
 cmp al,25
 ja missing
 mov [drive],al
 add al,'A'
 mov [letter],al
 mov [path],al
 mov [filespec],al
 mov dx,offset foundmsg
 call puts
 mov dx,offset mountmsg
 call puts
 mov ax,[mount_ticks]
 call decimal
 mov dx,offset crlf
 call puts
 mov dx,offset partmsg
 call puts
 mov ax,[start_lba]
 mov dx,[start_lba+2]
 call decimal32
 mov dx,offset volmsg
 call puts
 mov ax,[volume_sectors]
 mov dx,[volume_sectors+2]
 call decimal32
 mov dx,offset crlf
 call puts
 call commit
 jmp raw_test
notours:
 pop bx
 pop es
 les bx,es:[bx+0x19]
 dec cx
 jz missing
 jmp scan
missing:
 mov dx,offset missingmsg
 call puts
 call commit
 mov ax,0x4c02
 int 0x21
fail_version:
 mov dx,offset versionmsg
 jmp fail
raw_test:
 # read 32 logical sectors twice through DOS INT25, compare bytes.
 push cs
 pop es
 mov word ptr [packet+4],32
 mov word ptr [packet+6],offset buf1
 mov word ptr [packet+8],cs
 call start_timer
 call absread
 jc raw_fail
 call stop_timer
 mov dx,offset raw1msg
 call puts
 mov ax,[elapsed]
 call decimal
 mov dx,offset crlf
 call puts
 mov word ptr [packet+6],offset buf2
 call start_timer
 call absread
 jc raw_fail
 call stop_timer
 mov dx,offset raw2msg
 call puts
 mov ax,[elapsed]
 call decimal
 mov dx,offset crlf
 call puts
 push cs
 pop es
 mov si,offset buf1
 mov di,offset buf2
 mov cx,16384
 repe cmpsb
 jne mismatch
 cmp word ptr [buf1+510],0xaa55
 jne mismatch
 cmp word ptr [buf1+11],512
 jne mismatch
 mov dx,offset rawok
 call puts
 call commit
 # Exercise high logical LBAs when present; read-only. Compare twice.
 mov word ptr [packet+4],1
 mov ax,[volume_sectors]
 mov dx,[volume_sectors+2]
 sub ax,1
 sbb dx,0
 mov [last_lba],ax
 mov [last_lba+2],dx
 mov word ptr [packet],0
 mov word ptr [packet+2],1
 cmp dx,1
 jb high_last
 call high_sample
 mov word ptr [packet+2],2
 cmp word ptr [last_lba+2],2
 jb high_last
 call high_sample
high_last:
 mov ax,[last_lba]
 mov dx,[last_lba+2]
 mov [packet],ax
 mov [packet+2],dx
 call high_sample
 # root enumeration, including directory names; no writes to mounted volume.
 mov dx,offset dta
 mov ah,0x1a
 int 0x21
 mov dx,offset filespec
 mov cx,0x10
 mov ah,0x4e
 int 0x21
 jc root_empty
 mov dx,offset rootmsg
 call puts
 mov word ptr [entries],0
root_loop:
 inc word ptr [entries]
 mov si,offset dta+30
 call asciiprint
 mov dx,offset crlf
 call puts
 # Select first non-empty regular file for DOS handle read test.
 cmp byte ptr [path+3],0
 jne next_entry
 test byte ptr [dta+21],0x18
 jnz next_entry
 mov ax,[dta+26]
 or ax,[dta+28]
 jz next_entry
 push cs
 pop es
 mov si,offset dta+30
 mov di,offset path+3
 mov cx,13
 rep movsb
next_entry:
 cmp word ptr [entries],64
 jae root_end
 mov ah,0x4f
 int 0x21
 jnc root_loop
 cmp ax,18
 jne dir_fail
root_end:
 mov dx,offset rootok
 call puts
 call commit
 cmp byte ptr [path+3],0
 je no_file
 mov dx,offset filemsg
 call puts
 mov si,offset path
 call asciiprint
 mov dx,offset crlf
 call puts
 mov dx,offset path
 mov ax,0x3d00
 int 0x21
 jc file_fail
 mov [handle],ax
 mov word ptr [total_k],0
 mov word ptr [tail],0
 mov word ptr [checksum],0
 call start_timer
file_loop:
 mov bx,[handle]
 mov dx,offset buf1
 mov cx,16384
 mov ah,0x3f
 int 0x21
 jc file_close_fail
 or ax,ax
 jz file_end
 push ax
 mov cx,ax
 mov si,offset buf1
 xor bx,bx
sum_loop:
 lodsb
 xor ah,ah
 add bx,ax
 loop sum_loop
 add [checksum],bx
 pop ax
 add ax,[tail]
 mov [tail],ax
 mov cl,10
 shr ax,cl
 add [total_k],ax
 and word ptr [tail],1023
 cmp word ptr [total_k],128
 jb file_loop
file_end:
 call stop_timer
 mov bx,[handle]
 mov ah,0x3e
 int 0x21
 jc file_fail
 mov dx,offset fileok
 call puts
 mov ax,[total_k]
 call decimal
 mov dx,offset kibmsg
 call puts
 mov ax,[tail]
 call decimal
 mov dx,offset tailmsg
 call puts
 mov ax,[elapsed]
 call decimal
 mov dx,offset tickmsg
 call puts
 mov ax,[checksum]
 call decimal
 mov dx,offset summsg
 call puts
 jmp success
root_empty:
 cmp ax,18
 jne dir_fail
 mov dx,offset emptymsg
 call puts
no_file:
 mov dx,offset skipmsg
 call puts
success:
 mov dx,offset passmsg
 call puts
 call commit
 mov ax,0x4c00
 int 0x21
raw_fail:
 mov dx,offset rawerr
 jmp fail
mismatch:
 mov dx,offset mismatchmsg
 jmp fail
dir_fail:
 mov dx,offset direrr
 jmp fail
file_close_fail:
 mov bx,[handle]
 mov ah,0x3e
 int 0x21
file_fail:
 mov dx,offset fileerr
fail:
 call puts
 call commit
 mov ax,0x4c01
 int 0x21
high_sample:
 mov word ptr [packet+6],offset buf1
 call absread
 jc raw_fail
 mov word ptr [packet+6],offset buf2
 call absread
 jc raw_fail
 push cs
 pop es
 mov si,offset buf1
 mov di,offset buf2
 mov cx,256
 repe cmpsw
 jne mismatch
 mov dx,offset highmsg
 call puts
 mov ax,[packet]
 mov dx,[packet+2]
 call decimal32
 mov dx,offset crlf
 call puts
 call commit
 ret
absread:
 push ds
 push es
 mov al,[drive]
 cmp word ptr [volume_sectors+2],0
 jne abs_extended
 mov cx,[packet+4]
 mov dx,[packet]
 mov bx,[packet+6]
 int 0x25
 jmp abs_done
abs_extended:
 mov cx,0xffff
 mov bx,offset packet
 int 0x25
abs_done:
 # INT25 leaves flags on stack. discard without changing carry.
 pop dx
 pop es
 pop ds
 ret
critical:
 mov al,3
 iret
start_timer:
 xor ah,ah
 int 0x1a
 mov [tick],dx
 ret
stop_timer:
 xor ah,ah
 int 0x1a
 sub dx,[tick]
 mov [elapsed],dx
 ret
commit:
 mov bx,1
 mov ah,0x68
 int 0x21
 ret
puts:
 mov ah,9
 int 0x21
 ret
asciiprint:
 lodsb
 or al,al
 jz ascii_end
 mov dl,al
 mov ah,2
 int 0x21
 jmp asciiprint
ascii_end:
 ret
decimal32:
 # DX:AX to decimal using two word divisions.
 xor cx,cx
 mov bx,10
dword_loop:
 push ax
 mov ax,dx
 xor dx,dx
 div bx
 mov si,ax
 pop ax
 div bx
 push dx
 inc cx
 mov dx,si
 mov di,ax
 or di,dx
 jnz dword_loop
 jmp numout
decimal:
 xor cx,cx
 mov bx,10
numloop:
 xor dx,dx
 div bx
 push dx
 inc cx
 or ax,ax
 jnz numloop
numout:
 pop dx
 add dl,'0'
 mov ah,2
 int 0x21
 loop numout
 ret
intro: .ascii "LPTSTORE 0.0.4 - DOS block-device test (read-only)\r\n$"
foundmsg: .ascii "Resident LPTSTORE driver found at "
letter: .ascii "?:\r\n$"
memmsg: .ascii "FAIL: need 64 KiB free conventional memory.\r\n$"
mountmsg: .ascii "Driver init + partition mount ticks: $"
partmsg: .ascii "Partition start LBA: $"
volmsg: .ascii "; volume sectors: $"
missingmsg: .ascii "FAIL: LPTSTORE drive not installed. Check boot messages.\r\n$"
versionmsg: .ascii "FAIL: test requires MS-DOS 6.x.\r\n$"
raw1msg: .ascii "DOS logical 16 KiB read 1 ticks: $"
raw2msg: .ascii "DOS logical 16 KiB read 2 ticks: $"
crlf: .ascii "\r\n$"
rawok: .ascii "PASS: 16384 bytes match; valid FAT boot sector.\r\n$"
rawerr: .ascii "FAIL: DOS absolute read error.\r\n$"
mismatchmsg: .ascii "FAIL: logical reads differ or invalid boot sector.\r\n$"
rootmsg: .ascii "Root directory (up to 64 entries):\r\n$"
rootok: .ascii "PASS: DOS directory enumeration.\r\n$"
emptymsg: .ascii "Root directory empty.\r\n$"
skipmsg: .ascii "SKIP: no nonempty regular root file.\r\n$"
direrr: .ascii "FAIL: DOS directory error.\r\n$"
filemsg: .ascii "Reading DOS file (up to 128 KiB): $"
fileok: .ascii "PASS: DOS file read. Bytes = $"
kibmsg: .ascii " KiB + $"
tailmsg: .ascii " bytes; BIOS ticks: $"
tickmsg: .ascii "; additive checksum (decimal): $"
summsg: .ascii "\r\n$"
fileerr: .ascii "FAIL: DOS file open/read error.\r\n$"
passmsg: .ascii "TEST COMPLETE: EXECUTED TESTS PASS\r\n$"
filespec: .asciz "?:\\*.*"
path: .ascii "?:\\"
 .space 13
highmsg: .ascii "PASS: repeated read at logical sector $"
last_lba: .long 0
packet: .long 0
 .word 32
 .word 0,0
mount_ticks: .word 0
start_lba: .long 0
volume_sectors: .long 0
drive: .byte 0
entries: .word 0
handle: .word 0
total_k: .word 0
tail: .word 0
checksum: .word 0
tick: .word 0
elapsed: .word 0
dta: .space 43
.extern scratch
.set buf1,scratch
.set buf2,scratch+16384
