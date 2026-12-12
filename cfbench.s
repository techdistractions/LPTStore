.intel_syntax noprefix
.code16
.arch i8086
.global bench_start
.text
bench_start:
 push cs
 pop ds
 push cs
 pop es
 cld
 mov ax,[2]
 mov bx,cs
 sub ax,bx
 cmp ax,0x1000
 jb early_fail
 mov ah,0x30
 int 0x21
 cmp al,6
 jne early_fail
 mov dx,offset critical
 mov ax,0x2524
 int 0x21
 mov ax,0x4400
 mov bx,1
 int 0x21
 jc stdout_disk
 test dl,0x80
 jz stdout_disk
 mov byte ptr [console_stdout],1
stdout_disk:
 mov dx,offset intro
 call say
 # Find C: DPB and confirm exact LPTSTORE device header, never write other drive.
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
 jne next_dpb
 cmp word ptr es:[di+13],0x4350
 jne next_dpb
 cmp word ptr es:[di+15],0x5246
 jne next_dpb
 cmp byte ptr es:[di+17],'1'
 jne next_dpb
 cmp word ptr es:[di+20],0x173a
 jne next_dpb
 pop bx
 pop es
 mov al,es:[bx]
 cmp al,2
 jb no_driver
 cmp al,25
 ja no_driver
 add al,'A'
 mov [filename],al
 jmp found_driver
next_dpb:
 pop bx
 pop es
 les bx,es:[bx+0x19]
 loop scan
 jmp no_driver
found_driver:
 push ds
 pop es
 mov di,offset changed
 xor ax,ax
 mov cx,512
 rep stosw
 mov dx,offset filename
 xor cx,cx
 mov ah,0x5b # create new exclusively, no existing file overwritten
 int 0x21
 jc error
 mov [handle],ax
 mov dx,offset swmsg
 call say
 mov word ptr [sector],0
 mov word ptr [size_kib],512
 call timer_start
seq_write:
 mov cx,32
 call fill
 mov dx,offset expected
 mov cx,16384
 call write_exact
 add word ptr [sector],32
 call seq_progress
 cmp word ptr [sector],1024
 jb seq_write
 call close_file
 call timer_stop
 call progress_end
 call ticks
 mov dx,offset srmsg
 call say
 call open_file
 mov word ptr [sector],0
 mov word ptr [size_kib],512
 call timer_start
seq_read:
 mov cx,32
 call fill
 mov dx,offset actual
 mov cx,16384
 call read_exact
 mov cx,16384
 call compare
 add word ptr [sector],32
 call seq_progress
 cmp word ptr [sector],1024
 jb seq_read
 call close_file
 call timer_stop
 call progress_end
 call ticks
 mov dx,offset rrmsg
 call say
 call open_file
 mov word ptr [sector],0
 mov word ptr [remaining],128
 mov word ptr [size_kib],64
 call timer_start
rand_read:
 call next_random
 call seek_sector
 mov cx,1
 call fill
 mov dx,offset actual
 mov cx,512
 call read_exact
 mov cx,512
 call compare
 dec word ptr [remaining]
 call random_progress
 cmp word ptr [remaining],0
 jnz rand_read
 call close_file
 call timer_stop
 call progress_end
 call ticks
 call latency
 mov dx,offset rwmsg
 call say
 call open_file
 mov word ptr [sector],0
 mov word ptr [remaining],128
 mov word ptr [size_kib],64
 call timer_start
rand_write:
 call next_random
 call seek_sector
 mov bx,[sector]
 mov byte ptr [changed+bx],1
 mov cx,1
 call fill
 mov dx,offset expected
 mov cx,512
 call write_exact
 dec word ptr [remaining]
 call random_progress
 cmp word ptr [remaining],0
 jnz rand_write
 call close_file
 call timer_stop
 call progress_end
 call ticks
 call latency
 mov dx,offset verifymsg
 call say
 call open_file
 mov word ptr [sector],0
verify_loop:
 mov cx,32
 call fill
 mov dx,offset actual
 mov cx,16384
 call read_exact
 mov cx,16384
 call compare
 add word ptr [sector],32
 call seq_progress
 cmp word ptr [sector],1024
 jb verify_loop
 call progress_end
 # Require EOF at exact expected length.
 mov bx,[handle]
 mov dx,offset actual
 mov cx,1
 mov ah,0x3f
 int 0x21
 jc error
 or ax,ax
 jnz mismatch
 call close_file
 mov dx,offset filename
 mov ah,0x41
 int 0x21
 jc error
 mov dx,offset passmsg
 call say
 mov ax,0x4c00
 int 0x21
no_driver:
 mov dx,offset nodrvmsg
 call say
 jmp exit_fail
early_fail:
 mov dx,offset earlymsg
 mov ah,9
 int 0x21
 jmp exit_fail
mismatch:
 mov dx,offset badmsg
 call say
 jmp cleanup_fail
short_io:
 mov dx,offset shortmsg
 call say
 jmp cleanup_fail
error:
 mov [errcode],ax
 mov dx,offset errmsg
 call say
 mov ax,[errcode]
 call decprint
 mov dx,offset crlf
 call say
cleanup_fail:
 cmp word ptr [handle],0xffff
 je exit_fail
 mov bx,[handle]
 mov ah,0x3e
 int 0x21
exit_fail:
 mov dx,offset failmsg
 call say
 mov ax,0x4c01
 int 0x21
# DOS critical error: fail, do not enter Abort/Retry/Ignore prompt.
critical:
 mov al,3
 iret
open_file:
 mov dx,offset filename
 mov ax,0x3d02
 int 0x21
 jc error
 mov [handle],ax
 ret
close_file:
 mov bx,[handle]
 mov ah,0x3e
 int 0x21
 jc error
 mov word ptr [handle],0xffff
 ret
write_exact:
 push cx
 mov bx,[handle]
 mov ah,0x40
 int 0x21
 pop cx
 jc error
 cmp ax,cx
 jne short_io
 ret
read_exact:
 push cx
 mov bx,[handle]
 mov ah,0x3f
 int 0x21
 pop cx
 jc error
 cmp ax,cx
 jne short_io
 ret
compare:
 push ds
 pop es
 mov si,offset expected
 mov di,offset actual
 repe cmpsb
 jne mismatch
 ret
# 512-byte sector pattern, varies with sector number and word position.
# Mark random-write sectors with high bit, so final full-file verify catches stale data.
fill:
 push ds
 pop es
 mov di,offset expected
 mov bx,[sector]
fill_sector:
 mov ax,bx
 cmp byte ptr [changed+bx],0
 je fill_original
 xor ax,0x8000
fill_original:
 push cx
 mov cx,256
fill_word:
 stosw
 add ax,0x9e37
 loop fill_word
 pop cx
 inc bx
 loop fill_sector
 ret
next_random:
 add word ptr [sector],73
 and word ptr [sector],1023
 ret
seek_sector:
 mov dx,[sector]
 xor cx,cx
 mov ax,9
seek_shift:
 shl dx,1
 rcl cx,1
 dec ax
 jnz seek_shift
 mov bx,[handle]
 mov ax,0x4200
 int 0x21
 jc error
 ret
# BIOS ticks at nominal 18.2065 Hz; short tests avoid midnight wrap.
timer_start:
 xor ah,ah
 int 0x1a
 mov [started],dx
 ret
timer_stop:
 xor ah,ah
 int 0x1a
 sub dx,[started]
 mov [elapsed],dx
 ret
ticks:
 mov dx,offset tickmsg
 call say
 mov ax,[elapsed]
 call decprint
 mov dx,offset crlf
 call say
 # Rate in tenths KiB/s using nominal BIOS frequency 18.2 Hz.
 mov bx,[elapsed]
 cmp bx,2
 jb rate_unknown
 mov ax,[size_kib]
 mov cx,182
 mul cx
 div bx
 xor dx,dx
 mov bx,10
 div bx
 push dx
 push ax
 mov dx,offset ratemsg
 call say
 pop ax
 call decprint
 mov dx,offset dotmsg
 call say
 pop ax
 call decprint
 mov dx,offset unitmsg
 call say
 ret
rate_unknown:
 mov dx,offset shorttime
 call say
 ret
latency:
 mov ax,[elapsed]
 mov bx,55
 mul bx
 mov bx,128
 div bx
 push ax
 mov dx,offset latencymsg
 call say
 pop ax
 call decprint
 mov dx,offset msmsg
 call say
 ret
seq_progress:
 test word ptr [sector],255
 jnz progress_ret
 jmp progress_dot
random_progress:
 test word ptr [remaining],31
 jnz progress_ret
progress_dot:
 mov dx,offset dotmsg
 mov cx,1
 jmp screen_only
progress_end:
 mov dx,offset crlf
 mov cx,2
screen_only:
 push ax
 push bx
 mov bx,2
 mov ah,0x40
 int 0x21
 pop bx
 pop ax
progress_ret:
 ret
decprint:
 mov di,offset number+5
 mov byte ptr [di],0
 mov bx,10
convert:
 xor dx,dx
 div bx
 add dl,'0'
 dec di
 mov [di],dl
 or ax,ax
 jnz convert
 mov dx,di
 jmp say
# Write each stage both to redirected STDOUT and screen (STDERR).
# Run through BENCHCF.BAT, not directly, to avoid duplicate screen output.
say:
 push ax
 push bx
 push cx
 push dx
 push si
 mov si,dx
 xor cx,cx
str_len:
 cmp byte ptr [si],0
 je str_done
 inc si
 inc cx
 jmp str_len
str_done:
 push cx
 push dx
 mov bx,1
 mov ah,0x40
 int 0x21
 pop dx
 pop cx
 cmp byte ptr [console_stdout],1
 je skip_mirror
 mov bx,2
 mov ah,0x40
 int 0x21
skip_mirror:
 # Commit log after each checkpoint. Ignore failure (console devices may reject).
 mov bx,1
 mov ah,0x68
 int 0x21
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 ret
intro: .asciz "LPTSTORE 0.0.3: DOS file benchmark; 512 KiB scratch file.\r\n"
swmsg: .asciz "Sequential write: 512 KiB (includes close/flush)...\r\n"
srmsg: .asciz "Sequential read: 512 KiB + integrity compare...\r\n"
rrmsg: .asciz "Random read: 128 x 512 bytes + verify...\r\n"
rwmsg: .asciz "Random write: 128 x 512 bytes (includes close/flush)...\r\n"
verifymsg: .asciz "Final full-file verification after random writes...\r\n"
ratemsg: .asciz "Throughput: "
dotmsg: .asciz "."
unitmsg: .asciz " KiB/s\r\n"
shorttime: .asciz "Throughput: timer resolution insufficient\r\n"
latencymsg: .asciz "Average random access: "
msmsg: .asciz " ms/op (approx.)\r\n"
tickmsg: .asciz "BIOS ticks (decimal): "
crlf: .asciz "\r\n"
passmsg: .asciz "PASS: all bytes verified; scratch file deleted.\r\n"
badmsg: .asciz "FAIL: data mismatch.\r\n"
shortmsg: .asciz "FAIL: short DOS I/O.\r\n"
errmsg: .asciz "FAIL: DOS error decimal "
nodrvmsg: .asciz "FAIL: LPTSTORE drive not installed.\r\n"
earlymsg: .ascii "Requires DOS 6.x and 64 KiB program memory.\r\n$"
failmsg: .asciz "Benchmark failed. Scratch file (if created) retained; do not rerun until investigated.\r\n"
filename: .asciz "?:\\LPTBENCH.$$$"
handle: .word 0xffff
sector: .word 0
remaining: .word 0
started: .word 0
elapsed: .word 0
size_kib: .word 0
errcode: .word 0
console_stdout: .byte 0
number: .space 6
# Buffers zero-filled by executable; use .bss to avoid floppy footprint.
.extern scratch
.set changed,scratch
.set expected,scratch+1024
.set actual,scratch+17408
