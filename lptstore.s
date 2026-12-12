.intel_syntax noprefix
.code16
.arch i8086
.ifdef PROBE
.global probe_start
.else
.global _start
.endif
.text
.ifdef PROBE
probe_start:
 jmp probe_entry
.else
_start:
.endif
 .long -1
 .word 0x0802             # 32-bit sector addresses; open/close/removable calls
 .word strategy, entry
unit_count: .byte 1
 .ascii "SHPCFR1"        # signature at header+11, unit count at +10
 .word info              # R12 private read-only metadata pointer
 .word 0x173a            # R17 private control ABI signature
strategy:
 mov cs:[req],bx
 mov cs:[req+2],es
 retf
entry:
 pushf
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push bp
 push ds
 push es
 push cs
 pop ds
 cld
 les bx,[req]
 mov al,es:[bx+2]
 or al,al
 jz init_dispatch
 mov dl,es:[bx+1]
 cmp dl,[unit_count]
 jae badunit
 # Keep legacy private operations restricted to unit zero.
 cmp al,0x80
 jb unit_selected
 cmp al,0x87
 je unit_selected
 or dl,dl
 jnz badunit
unit_selected:
 xor dh,dh
 mov si,dx
 shl si,1
 mov si,[bpbptr+si]
 mov [selected_bpb],si
 cmp al,0x80
 jae private_dispatch
 cmp al,1
 je media
 cmp al,2
 je buildbpb
 cmp al,4
 je read_dispatch
 cmp al,8
 je write_dispatch
 cmp al,9
 je write_dispatch
 cmp al,13
 je device_open
 cmp al,14
 je device_close
 cmp al,15
 je fixed
 cmp al,10
 je success
 cmp al,11
 je success
 mov ax,0x8103
 jmp finish
init_dispatch:
 call init
 jmp finish
badunit:
 mov ax,0x8101
 jmp finish
media:
 cmp byte ptr [online],1
 jne not_ready
 mov al,1
 cmp byte ptr [changed],0
 je media_result
 mov al,0xff
 mov byte ptr [media_seen],1
media_result:
 mov es:[bx+14],al
 jmp success
buildbpb:
 cmp byte ptr [online],1
 jne not_ready
 mov ax,[selected_bpb]
 mov es:[bx+18],ax
 mov word ptr es:[bx+20],cs
 cmp byte ptr [pending],1
 jne bpb_clear
 cmp byte ptr [media_seen],1
 jne success
bpb_clear:
 mov byte ptr [changed],0
 jmp success
fixed:
 cmp byte ptr [removable],1
 je success
 mov ax,0x0300
 jmp finish
device_open:
 cmp byte ptr [online],1
 jne not_ready
 inc word ptr [opens]
 jmp success
device_close:
 cmp word ptr [opens],0
 je success
 dec word ptr [opens]
 jmp success
not_ready:
 mov ax,0x8102
 jmp finish
# Private requests invoked directly from CFUTIL, never via DOS IOCTL.
# DS=CS; request byte 13 = state (0=offline fault,1=online,2=safely unmounted,
# 3=mount awaiting DOS rebuild), byte 14=RW, byte 15=removable.
private_dispatch:
 cmp byte ptr es:[bx],30
 jb private_bad
 cmp word ptr es:[bx+24],0x173a
 jne private_bad
 cmp al,0x80
 je private_status
 cmp al,0x87
 je private_volume
 cmp al,0x83
 je private_ro
 cmp al,0x84
 je private_rw
 cmp byte ptr [removable],1
 jne private_bad
 cmp al,0x81
 je private_unmount
 cmp al,0x82
 je private_mount
 cmp al,0x85
 je private_commit
 cmp al,0x86
 je private_abort
private_bad:
 mov ax,0x8103
 jmp finish
private_volume:
 cmp byte ptr [online],1
 jne not_ready
 mov si,offset part
 cmp byte ptr [removable],1
 je private_volume_fields
 mov si,[selected_bpb]
 sub si,8
private_volume_fields:
 mov ax,[si]
 mov es:[bx+16],ax
 mov ax,[si+2]
 mov es:[bx+18],ax
 mov ax,[si+4]
 mov es:[bx+20],ax
 mov ax,[si+6]
 mov es:[bx+22],ax
 jmp success
private_status:
 mov al,[online]
 cmp byte ptr [safe_off],1
 jne status_pending
 mov al,2
status_pending:
 cmp byte ptr [pending],1
 jne status_store
 mov al,3
status_store:
 mov es:[bx+13],al
 mov al,[rw_enabled]
 mov es:[bx+14],al
 mov al,[removable]
 mov es:[bx+15],al
 mov word ptr es:[bx+16],offset id_model
 mov word ptr es:[bx+18],offset id_fw
 mov ax,[capacity]
 mov es:[bx+20],ax
 mov ax,[capacity+2]
 mov es:[bx+22],ax
 jmp success
private_unmount:
 cmp byte ptr [online],1
 jne not_ready
 cmp word ptr [opens],0
 jne private_busy
 cmp byte ptr [pending],0
 jne private_busy
 mov ax,0xb000
 mov es,ax
 # ATA command completion already checked per batch. Flush cache if advertised.
 mov byte ptr [operation],8
 call wait_ready
 jc private_fault
 cmp byte ptr [can_flush],1
 jne private_disconnect
 call flush_command
 call wait_done
 jc private_fault
private_disconnect:
 call disconnect
 mov byte ptr [online],0
 mov byte ptr [safe_off],1
 mov byte ptr [changed],1
 jmp success
private_fault:
 mov byte ptr [online],0
 mov byte ptr [safe_off],0
 call disconnect
 jmp not_ready
private_busy:
 mov ax,0x810c
 jmp finish
private_mount:
 cmp byte ptr [safe_off],1
 jne private_busy
 mov byte ptr [safe_off],0
 mov byte ptr [runtime_mount],1
 mov al,[mount_rw]
 mov [rw_enabled],al
 call init
 mov byte ptr [runtime_mount],0
 test ax,0x8000
 jnz private_mount_fail
 mov byte ptr [changed],1
 mov byte ptr [media_seen],0
 mov byte ptr [rw_enabled],0
 mov byte ptr [pending],1
 jmp success
private_mount_fail:
 mov byte ptr [rw_enabled],0
 mov byte ptr [safe_off],1
 jmp finish
private_commit:
 cmp byte ptr [online],1
 jne not_ready
 cmp byte ptr [pending],1
 jne private_busy
 cmp byte ptr [changed],0
 jne private_busy
 cmp byte ptr [media_seen],1
 jne private_busy
 mov byte ptr [pending],0
 mov al,[mount_rw]
 mov [rw_enabled],al
 jmp success
private_abort:
 cmp byte ptr [pending],1
 jne private_busy
 mov ax,0xb000
 mov es,ax
 call disconnect
 mov byte ptr [online],0
 mov byte ptr [pending],0
 mov byte ptr [safe_off],0
 jmp success
private_ro:
 cmp byte ptr [unit_count],1
 jne private_busy
 cmp byte ptr [online],1
 jne not_ready
 cmp word ptr [opens],0
 jne private_busy
 mov byte ptr [rw_enabled],0
 mov byte ptr [mount_rw],0
 jmp success
private_rw:
 cmp byte ptr [unit_count],1
 jne private_busy
 cmp byte ptr [online],1
 jne not_ready
 cmp byte ptr [pending],0
 jne private_busy
 cmp word ptr [opens],0
 jne private_busy
 mov byte ptr [rw_enabled],1
 mov byte ptr [mount_rw],1
 jmp success
write_reject:
 mov word ptr es:[bx+18],0
 mov ax,0x8100
 jmp finish
write_dispatch:
 .ifdef PROBE
 jmp write_reject
 .endif
 cmp byte ptr [rw_enabled],1
 jne write_reject
 cmp byte ptr [pending],0
 jne write_reject
 cmp byte ptr [online],1
 jne offline_read
 mov [operation],al
 call request_read
 jmp finish
read_dispatch:
 cmp byte ptr [online],1
 jne offline_read
 mov byte ptr [operation],4
 call request_read
 jmp finish
offline_read:
 mov word ptr es:[bx+18],0
 jmp not_ready
success:
 mov ax,0x0100
finish:
 les bx,[req]
 mov es:[bx+3],ax
 pop es
 pop ds
 pop bp
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 popf
 retf
# Shared EPAT implementation, retained R10B cache/handshake.
.include "engine.inc"
flush_command:
 WI 7,0xe7
 ret
# Acquire during initialization only; dedicated storage port while mounted.
# Issue ATA READ SECTORS for count in batch; full 28-bit physical LBA.
issue_read:
 D 0x7e
 C 1
 mov al,[lba+3]
 and al,0x0f
 or al,0xe0
 call w0
 C 4
 call wait_ready
 jc issue_exit
 D 0x7a
 C 1
 mov al,[batch]
 call w0
 C 4
 D 0x7b
 C 1
 mov al,[lba]
 call w0
 C 4
 D 0x7c
 C 1
 mov al,[lba+1]
 call w0
 C 4
 D 0x7d
 C 1
 mov al,[lba+2]
 call w0
 C 4
 cmp byte ptr [operation],4
 je issue_read_cmd
 WI 7,0x30
 jmp issue_exit_ok
issue_read_cmd:
 WI 7,0x20
issue_exit_ok:
 clc
issue_exit:
 ret
# one sector into internal buffer (init only)
read_one:
 mov byte ptr [batch],1
 call issue_read
 jc one_exit
 call wait_drq
 jc one_exit
 mov di,offset buffer
 call read_block # proven baseline for mount only
 call wait_done
one_exit:
 ret
# DOS read: validate volume-relative range, normalize caller pointer,
# transfer batches <=32 sectors using a 512-byte resident bounce buffer.
request_read:
 mov ax,es:[bx+18]
 mov [left],ax
 mov word ptr [done],0
 mov word ptr es:[bx+18],0
 or ax,ax
 jnz nonzero
 mov ax,0x0100
 ret
nonzero:
 mov ax,es:[bx+20]
 xor dx,dx
 cmp ax,0xffff
 jne short_lba
 cmp byte ptr es:[bx],30
 jb range_error
 mov ax,es:[bx+26]
 mov dx,es:[bx+28]
short_lba:
 mov [lba],ax
 mov [lba+2],dx
 add ax,[left]
 adc dx,0
 jc range_error
 mov si,offset volsize
 cmp byte ptr [removable],1
 je range_fields
 mov si,[selected_bpb]
 sub si,8 # record: physical start (4), size (4), BPB (25)
 add si,4
range_fields:
 cmp dx,[si+2]
 ja range_error
 jb range_ok
 cmp ax,[si]
 ja range_error
range_ok:
 mov ax,[lba]
 mov dx,[lba+2]
 add ax,[si-4]
 adc dx,[si-2]
 jc range_error
 mov [lba],ax
 mov [lba+2],dx
 mov ax,es:[bx+14]
 mov dx,ax
 and dx,15
 mov [dest],dx
 mov cl,4
 shr ax,cl
 add ax,es:[bx+16]
 mov [dest+2],ax
 cmp byte ptr [online],1
 jne offline_error
 mov ax,0xb000
 mov es,ax
next_batch:
 mov ax,[done]
 mov [batch_done_base],ax
 mov ax,[left]
 cmp ax,32
 jbe batch_ok
 mov ax,32
batch_ok:
 cmp byte ptr [operation],9
 jne batch_selected
 mov al,1 # write-verify: complete each sector before reread
batch_selected:
 mov [batch],al
 call issue_read
 jc read_error
next_sector:
 call wait_drq
 jc read_error
 cmp byte ptr [operation],4
 jne write_sector
 mov di,offset buffer
 call read_cached
 # copy bounce buffer to normalized far destination
 push es
 les di,[dest]
 mov si,offset buffer
 mov cx,256
 rep movsw
 pop es
 jmp sector_complete
write_sector:
 # copy caller data into resident buffer (source pointer normalized).
 push ds
 push es
 push cs
 pop es
 lds si,[dest]
 mov di,offset buffer
 mov cx,256
 rep movsw
 pop es
 pop ds
 mov si,offset buffer
 call write_block
 # ATA must accept this sector before counting it as transferred.
 cmp byte ptr [batch],1
 jne sector_complete
 call wait_done
 jc read_error
 cmp byte ptr [operation],9
 jne sector_complete
 # Re-read physical sector, then compare with original caller bytes.
 mov byte ptr [operation],4
 call issue_read
 mov byte ptr [operation],9
 jc read_error
 call wait_drq
 jc read_error
 mov di,offset buffer
 call read_cached
 call wait_done
 jc read_error
 push es
 les di,[dest]
 mov si,offset buffer
 mov cx,256
 repe cmpsw
 pop es
 jne verify_error
sector_complete:
 add word ptr [dest+2],32
 add word ptr [lba],1
 adc word ptr [lba+2],0
 inc word ptr [done]
 dec word ptr [left]
 dec byte ptr [batch]
 jnz next_sector
 call wait_done
 jc read_error
 cmp word ptr [left],0
 jne next_batch
 mov ax,0x0100
 jmp count_return
verify_error:
 mov ax,[batch_done_base]
 mov [done],ax
 mov byte ptr [online],0
 call disconnect
 mov ax,0x8104
 jmp count_return
read_error:
 # Conservative write count on failed batch: only prior completed batches.
 cmp byte ptr [operation],4
 je io_mark_offline
 mov ax,[batch_done_base]
 mov [done],ax
io_mark_offline:
 mov byte ptr [online],0
 call disconnect
offline_error:
 mov ax,0x810b # read fault; subsequent requests require reboot
 cmp byte ptr [operation],4
 je count_return
 mov ax,0x810a # write fault
count_return:
 les bx,[req]
 mov dx,[done]
 mov es:[bx+18],dx
 ret
range_error:
 mov ax,0x8108
 ret
# data resident
req: .long 0
native: .byte 1
operation: .byte 4
rw_enabled: .byte 0
online: .byte 0
removable: .byte 0
changed: .byte 0
media_seen: .byte 0
safe_off: .byte 0
pending: .byte 0
runtime_mount: .byte 0
mount_rw: .byte 0
hardware_ok: .byte 0
can_flush: .byte 0
opens: .word 0
saved: .word 0
status: .byte 0
stage: .byte 0
bridge_ver: .byte 0
lba: .long 0
info:
part: .long 0
volsize: .long 0
capacity: .long 0
init_ticks: .word 0
left: .word 0
done: .word 0
batch_done_base: .word 0
batch: .byte 0
dest: .long 0
selected_bpb: .word bpb
bpbptr: .word bpb,bpb,bpb,bpb
bpb: .space 25
buffer: .space 512
id_msg: .ascii "CF model: "
id_model: .space 40,32
 .ascii "\r\nFirmware: "
id_fw: .space 8,32
 .ascii "\r\nCapacity: $"
id_size: .space 10,32
id_size_end: .ascii " MiB (whole)\r\n$"
# Variable-size resident volume records; unused records released in fixed mode.
# 33 bytes each: start LBA, sector count, original BPB.
volume_records: .space 4*33
resident_end:
# Initialization only, discarded by DOS.
acquire:
 mov ax,0xb000
 mov es,ax
 mov ax,es:[0x1fb8]
 mov [saved],ax
 # Detect the bridge in a separate session, then disconnect before
 # running the EP1284 (C7/C8) protocol's complete connection sequence.
 call connect
 call version
 mov [bridge_ver],al
 call disconnect
 cmp byte ptr [bridge_ver],0xc7
 jne acq_bad
 cmp byte ptr [attempt],3
 je legacy_profile
 # Linux pata_parport/epat.c epatc8 connect, also for EP1284 C7.
 xor al,al
 call cpp
 mov al,0x40
 call cpp
 mov al,0xe0
 call cpp
 D 0
 C 1
 C 4
 WR 8,0x12
 WR 0xc,0x14
 WR 0x12,0x10
 WR 0xe,0xf
 WR 0xf,4
 WR 0xe,0xd
 WR 0xf,0
 mov al,0xe0
 call cpp
 D 0
 C 1
 C 4
 cmp byte ptr [attempt],2
 jne acq_good
 # ATA device control SRST (cont=1, reg=6 -> 0x16).
 # No ATA media commands during reset. Two BIOS ticks with bounds.
 WR 0x16,4
 call settle
 WR 0x16,0
 call settle
 jmp acq_good
legacy_profile:
 call connect
acq_good:
 clc
 ret
acq_bad:
 stc
 ret
settle:
 push ax
 push cx
 push dx
 push si
 call bios_ticks
 mov si,dx
 mov cx,0xffff
settle_loop:
 push cx
 call bios_ticks
 pop cx
 sub dx,si
 cmp dx,2
 jae settle_done
 loop settle_loop
settle_done:
 pop si
 pop dx
 pop cx
 pop ax
 ret
connect:
 xor al,al
 call cpp
 mov al,0xe0
 call cpp
 D 0
 C 1
 C 4
 WR 8,0x10
 WR 0xc,0x14
 WR 0xa,0x38
 WR 0x12,0x10
 ret
parse_options:
 mov byte ptr [rw_enabled],1
 # INIT request +18 is CONFIG.SYS command-line far pointer.
 les bx,[req]
 les di,es:[bx+18]
 mov ax,es
 or ax,di
 jz rw_parse_done
 mov cx,125
rw_scan:
 mov al,es:[di]
 cmp al,0
 je rw_parse_done
 cmp al,13
 je rw_parse_done
 cmp al,10
 je rw_parse_done
 cmp al,'/'
 jne rw_next
 mov ax,es:[di+1]
 and ax,0xdfdf
 cmp ax,0x4f52
 jne rw_next
 mov al,es:[di+3]
 cmp al,32
 je rw_yes
 cmp al,9
 je rw_yes
 cmp al,13
 je rw_yes
 cmp al,10
 je rw_yes
 or al,al
 jne rw_next
rw_yes:
 mov byte ptr [rw_enabled],0
 jmp rw_parse_done
rw_next:
 inc di
 loop rw_scan
rw_parse_done:
 les bx,[req]
 les di,es:[bx+18]
 mov ax,es
 or ax,di
 jz removable_done
 mov cx,115
removable_scan:
 mov al,es:[di]
 cmp al,0
 je removable_done
 cmp al,13
 je removable_done
 cmp al,10
 je removable_done
 cmp al,'/'
 jne removable_next
 push cx
 push di
 inc di
 mov si,offset removable_word
 mov cx,7
removable_match:
 mov al,es:[di]
 and al,0xdf
 cmp al,[si]
 jne removable_nomatch
 inc di
 inc si
 loop removable_match
 mov al,es:[di]
 cmp al,32
 je removable_yes
 cmp al,9
 je removable_yes
 cmp al,13
 je removable_yes
 cmp al,10
 je removable_yes
 or al,al
 jne removable_nomatch
removable_yes:
 mov byte ptr [removable],1
 pop di
 pop cx
 jmp removable_done
removable_nomatch:
 pop di
 pop cx
removable_next:
 inc di
 loop removable_scan
removable_done:
 ret
removable_word: .ascii "SUPSWAP"
init:
 sti # match standalone probe interrupt state; entry restores caller flags
 .ifndef PROBE
 cmp byte ptr [runtime_mount],1
 je init_skip_parse
 call parse_options
 mov al,[rw_enabled]
 mov [mount_rw],al
init_skip_parse:
 .endif
 mov dx,offset initmsg
 call print
 mov ax,0xf000
 mov es,ax
 cmp word ptr es:[0x8212],0xb000
 jne rom_error
 cmp word ptr es:[0x9163],0x20a0
 jne rom_error
 cmp word ptr es:[0x9165],0x3469
 jne rom_error
 cmp word ptr es:[0x9299],0x1e8b
 jne rom_error
 cmp word ptr es:[0x929d],0x1e89
 jne rom_error
 cmp word ptr es:[0x929f],0x6940
 jne rom_error
 xor ax,ax
 mov es,ax
 cmp word ptr es:[0x408],0x3bc
 jne rom_error
 mov ax,0xb000
 mov es,ax
 test byte ptr es:[0x1fb4],0x40
 jnz rom_error
 mov byte ptr [hardware_ok],1
 call bios_ticks
 mov [init_ticks],dx
 mov byte ptr [attempt],0
 mov byte ptr [reject_why],0
retry_probe:
 mov byte ptr [found_count],0
 mov byte ptr [operation],4
 inc byte ptr [attempt]
 mov byte ptr [trace_step],1
 mov byte ptr [stage],0
 mov byte ptr [status],0
 mov byte ptr [bridge_ver],0
 mov word ptr [id_caps],0
 mov word ptr [id_cap],0
 mov word ptr [id_cap+2],0
 call acquire
 jc init_io_error
 mov byte ptr [trace_step],2
 WI 6,0xa0
 call settle
 call wait_ready
 jc init_io_error
 mov byte ptr [trace_step],3
 WI 7,0xec
 call wait_drq
 jc init_io_error
 mov di,offset buffer
 call read_block
 mov byte ptr [trace_step],4
 call wait_done
 jc init_io_error
 mov byte ptr [trace_step],5
 # Save ATA IDENTIFY strings before reading sectors.
 mov si,offset buffer+54
 mov di,offset id_model
 mov cx,20
 call id_string
 mov si,offset buffer+46
 mov di,offset id_fw
 mov cx,4
 call id_string
 mov byte ptr [can_flush],0
 mov ax,[buffer+166] # ATA IDENTIFY word 83, validity + FLUSH CACHE
 and ax,0xd000
 cmp ax,0x5000
 jne no_flush_cap
 mov byte ptr [can_flush],1
no_flush_cap:
 mov ax,[buffer+98]
 mov [id_caps],ax
 mov ax,[buffer+120]
 mov [id_cap],ax
 mov ax,[buffer+122]
 mov [id_cap+2],ax
 test word ptr [buffer+98],0x0200
 jz init_io_error
 mov ax,[buffer+120]
 mov dx,[buffer+122]
 mov [capacity],ax
 mov [capacity+2],dx
 or ax,dx
 jz init_io_error
 cmp dx,0x1000
 jae init_io_error
 mov word ptr [lba],0
 mov word ptr [lba+2],0
 mov byte ptr [trace_step],6
 call read_one
 jc init_io_error
 # Preserve baseline before cross-checking the known R10B cached path.
 call save_mbr
 call read_one_fast
 jc init_io_error
 push es
 push ds
 pop es
 mov si,offset mbr
 mov di,offset buffer
 mov cx,256
 repe cmpsw
 pop es
 je initial_agree
 mov byte ptr [why],15
 # Capture fast sample alongside baseline MBR if they disagree.
 push es
 push ds
 pop es
 mov si,offset buffer
 mov di,offset rejected
 mov cx,256
 rep movsw
 pop es
 mov byte ptr [reject_why],15
 jmp layout_error
initial_agree:
 .ifdef PROBE
 cmp byte ptr [format_mode],0
 je probe_normal
 call save_mbr
 jmp fmt_main
probe_normal:
 .endif
 # Preserve MBR for candidate enumeration and diagnostics.
 call save_mbr
 mov byte ptr [why],1
 cmp word ptr [mbr+510],0xaa55
 jne layout_error
 call check_mbr_ranges
 jc layout_error
 mov word ptr [scanptr],offset mbr+446
 mov byte ptr [scanleft],4
primary_loop:
 mov si,[scanptr]
 call is_fat
 jnc primary_next
 xor ax,ax
 mov dx,ax
 call load_candidate
 jc primary_next
 call check_candidate
 jc primary_next
 mov byte ptr [trace_step],7
 call read_one
 jc init_io_error
 call validate
 jc primary_next
 call accept_volume
 jc layout_error
 call enough_volumes
 jc mount_valid
primary_next:
 add word ptr [scanptr],16
 dec byte ptr [scanleft]
 jnz primary_loop
 # Extended partitions: bounded forward EBR chains.
 mov word ptr [scanptr],offset mbr+446
 mov byte ptr [scanleft],4
extended_scan:
 mov si,[scanptr]
 mov al,[si+4]
 call is_extended
 jnc extended_next
 xor ax,ax
 mov dx,ax
 call load_candidate
 jc extended_next
 call check_candidate
 jc extended_next
 mov ax,[part]
 mov dx,[part+2]
 mov [extbase],ax
 mov [extbase+2],dx
 mov [ebr],ax
 mov [ebr+2],dx
 add ax,[partlen]
 adc dx,[partlen+2]
 mov [extend],ax
 mov [extend+2],dx
 mov byte ptr [ebrleft],16
ebr_loop:
 mov ax,[ebr]
 mov dx,[ebr+2]
 mov [lba],ax
 mov [lba+2],dx
 mov byte ptr [trace_step],8
 call read_one
 jc init_io_error
 mov byte ptr [why],2
 cmp word ptr [buffer+510],0xaa55
 jne extended_next
 push es
 push ds
 pop es
 mov si,offset buffer+446
 mov di,offset ebrtab
 mov cx,32
 rep movsb
 pop es
 mov si,offset ebrtab
 call is_fat
 jnc ebr_link
 mov ax,[ebr]
 mov dx,[ebr+2]
 call load_candidate
 jc ebr_link
 call check_candidate
 jc ebr_link
 # logical volume must be within extended container
 mov ax,[part]
 mov dx,[part+2]
 cmp dx,[extbase+2]
 jb ebr_link
 ja ebr_lower_ok
 cmp ax,[extbase]
 jb ebr_link
ebr_lower_ok:
 # A logical partition must begin strictly after its own EBR.
 cmp dx,[ebr+2]
 jb ebr_link
 ja logical_after_ebr
 cmp ax,[ebr]
 jbe ebr_link
logical_after_ebr:
 add ax,[partlen]
 adc dx,[partlen+2]
 cmp dx,[extend+2]
 ja ebr_link
 jb ebr_upper_ok
 cmp ax,[extend]
 ja ebr_link
ebr_upper_ok:
 mov byte ptr [trace_step],9
 call read_one
 jc init_io_error
 call validate
 jc ebr_link
 # The next EBR, if present, must lie outside the current partition.
 call check_logical_link
 jc layout_error
 call accept_volume
 jc layout_error
 call enough_volumes
 jc mount_valid
ebr_link:
 mov si,offset ebrtab+16
 mov al,[si+4]
 call is_extended
 jnc extended_next
 mov ax,[extbase]
 mov dx,[extbase+2]
 call load_candidate
 jc extended_next
 call check_candidate
 jc extended_next
 mov ax,[part]
 mov dx,[part+2]
 cmp dx,[extbase+2]
 jb extended_next
 ja ebr_link_lower
 cmp ax,[extbase]
 jb extended_next
ebr_link_lower:
 cmp dx,[extend+2]
 ja extended_next
 jb ebr_link_upper
 cmp ax,[extend]
 jae extended_next
ebr_link_upper:
 # No backward links, and chain bounded independently.
 cmp dx,[ebr+2]
 jb extended_next
 ja ebr_forward
 cmp ax,[ebr]
 jbe extended_next
ebr_forward:
 mov [ebr],ax
 mov [ebr+2],dx
 dec byte ptr [ebrleft]
 jnz ebr_loop
extended_next:
 add word ptr [scanptr],16
 dec byte ptr [scanleft]
 jnz extended_scan
 cmp byte ptr [found_count],0
 jne mount_valid
 cmp byte ptr [mbr_has_part],0
 jne layout_error
 # Fall back to unpartitioned FAT, using original LBA 0 data.
 mov byte ptr [trace_step],10
 push es
 push ds
 pop es
 mov si,offset mbr
 mov di,offset buffer
 mov cx,256
 rep movsw
 pop es
 xor ax,ax
 mov [part],ax
 mov [part+2],ax
 mov [lba],ax
 mov [lba+2],ax
 mov ax,[capacity]
 mov dx,[capacity+2]
 mov [partlen],ax
 mov [partlen+2],dx
 call validate
 jc layout_error
 call accept_volume
 jc layout_error
 jmp mount_valid
# Carry set for recognized partition types (not hidden or FAT32).
is_fat:
 mov al,[si+4]
 cmp al,1
 je type_yes
 cmp al,4
 je type_yes
 cmp al,6
 je type_yes
 cmp al,0x0e
 je type_yes
 clc
 ret
is_extended:
 cmp al,5
 je type_yes
 cmp al,0x0f
 je type_yes
 cmp al,0x85
 je type_yes
 clc
 ret
type_yes:
 stc
 ret
# AX:DX base (low:high), SI partition entry. Reject overflow/zero offset.
load_candidate:
 mov bl,[si]
 test bl,0x7f
 jnz candidate_bad
 mov bx,[si+8]
 mov cx,[si+10]
 or bx,cx
 jz candidate_bad
 add ax,[si+8]
 adc dx,[si+10]
 jc candidate_bad
 mov [part],ax
 mov [part+2],dx
 mov [lba],ax
 mov [lba+2],dx
 mov ax,[si+12]
 mov dx,[si+14]
 mov [partlen],ax
 mov [partlen+2],dx
 clc
 ret
check_candidate:
 mov byte ptr [why],3
 mov ax,[partlen]
 mov dx,[partlen+2]
 or ax,dx
 jz candidate_bad
 mov ax,[partlen]
 add ax,[part]
 adc dx,[part+2]
 jc candidate_bad
 cmp dx,[capacity+2]
 ja candidate_bad
 jb candidate_good
 cmp ax,[capacity]
 ja candidate_bad
candidate_good:
 clc
 ret
candidate_bad:
 stc
 ret
read_one_fast:
 mov byte ptr [batch],1
 call issue_read
 jc fast_one_exit
 call wait_drq
 jc fast_one_exit
 mov di,offset buffer
 call read_cached
 call wait_done
fast_one_exit:
 ret
save_mbr:
 push es
 push ds
 pop es
 mov si,offset buffer
 mov di,offset mbr
 mov cx,256
 rep movsw
 pop es
 ret
validate:
 mov byte ptr [why],4
 cmp word ptr [buffer+510],0xaa55
 jne validation_bad
 mov byte ptr [why],5
 cmp word ptr [buffer+11],512
 jne validation_bad
 mov byte ptr [why],6
 mov al,[buffer+13]
 or al,al
 jz validation_bad
 cmp al,64
 ja validation_bad
 mov ah,al
 dec al
 test al,ah
 jnz validation_bad
 mov byte ptr [why],7
 cmp word ptr [buffer+14],0
 je validation_bad
 mov byte ptr [why],8
 mov al,[buffer+16]
 cmp al,1
 jb validation_bad
 cmp al,2
 ja validation_bad
 mov byte ptr [why],9
 cmp word ptr [buffer+17],0
 je validation_bad
 mov byte ptr [why],10
 cmp word ptr [buffer+22],0
 je validation_bad
 mov byte ptr [why],11
 mov al,[buffer+21]
 cmp al,0xf0
 je media_ok
 cmp al,0xf8
 jb validation_bad
media_ok:
 mov byte ptr [why],12
 mov ax,[buffer+19]
 xor dx,dx
 or ax,ax
 jnz total_ok
 mov ax,[buffer+32]
 mov dx,[buffer+34]
total_ok:
 mov [volsize],ax
 mov [volsize+2],dx
 or ax,dx
 jz validation_bad
 cmp dx,[partlen+2]
 ja validation_bad
 jb size_ok
 cmp ax,[partlen]
 ja validation_bad
size_ok:
 mov byte ptr [why],13
 # compute data-sector count; FAT12/FAT16 cluster count <65525.
 mov ax,[buffer+17]
 add ax,15
 jc validation_bad
 mov cl,4
 shr ax,cl
 mov bx,ax
 xor ax,ax
 mov al,[buffer+16]
 mul word ptr [buffer+22]
 add ax,bx
 adc dx,0
 add ax,[buffer+14]
 adc dx,0
 mov bx,[volsize]
 mov cx,[volsize+2]
 sub bx,ax
 sbb cx,dx
 jc validation_bad
 mov ax,bx
 mov dx,cx
 xor bx,bx
 mov bl,[buffer+13]
 cmp dx,bx
 jae validation_bad
 div bx
 or ax,ax
 jz validation_bad
 cmp ax,65525
 jae validation_bad
 mov byte ptr [why],14
 # Verify that FAT contains enough entries for the data clusters.
 add ax,2
 mov cx,ax
 cmp ax,4087
 jae fat16_check
 # FAT12: ceil(3*entries/2) bytes.
 mov bx,3
 mul bx
 add ax,1
 adc dx,0
 shr dx,1
 rcr ax,1
 jmp fat_size_check
fat16_check:
 xor dx,dx
 shl ax,1
 rcl dx,1
fat_size_check:
 # ceil(bytes/512) <= sectors per FAT.
 add ax,511
 adc dx,0
 mov bx,512
 div bx
 cmp ax,[buffer+22]
 ja validation_bad
 clc
 ret
validation_bad:
 # Keep a rejected partition BPB in preference to the fallback MBR.
 cmp byte ptr [trace_step],10
 jne remember_rejection
 cmp byte ptr [reject_why],0
 jne rejected_done
remember_rejection:
 # retain most recent failed candidate for standalone diagnostics
 push es
 push ds
 pop es
 mov si,offset buffer
 mov di,offset rejected
 mov cx,256
 rep movsw
 pop es
 mov ax,[lba]
 mov dx,[lba+2]
 mov [reject_lba],ax
 mov [reject_lba+2],dx
 mov al,[why]
 mov [reject_why],al
rejected_done:
 stc
 ret
# Fixed media enumerates four volumes. Swap mode deliberately remains single-unit.
enough_volumes:
 cmp byte ptr [removable],1
 je enough_yes
 cmp byte ptr [found_count],4
 jae enough_yes
 clc
 ret
enough_yes:
 stc
 ret
# Refuse malformed or overlapping primary partition table entries before mounting.
# Each nonempty entry must have a nonzero start, length, and fit on the card.
# Superfloppy FAT boot code is not interpreted as a table unless a FAT/extended type exists.
check_mbr_ranges:
 mov byte ptr [mbr_has_part],0
 mov si,offset mbr+446
 mov cx,4
mbr_find_type:
 call is_fat
 jc mbr_check_start
 mov al,[si+4]
 call is_extended
 jc mbr_check_start
 add si,16
 loop mbr_find_type
 clc
 ret
mbr_check_start:
 mov byte ptr [mbr_has_part],1
 mov si,offset mbr+446
mbr_outer:
 cmp byte ptr [si+4],0
 je mbr_outer_next
 mov ax,[si+8]
 mov dx,[si+10]
 mov bx,ax
 or bx,dx
 jz mbr_bad
 mov [range_start],ax
 mov [range_start+2],dx
 mov bx,[si+12]
 or bx,[si+14]
 jz mbr_bad
 add ax,[si+12]
 adc dx,[si+14]
 jc mbr_bad
 cmp dx,[capacity+2]
 ja mbr_bad
 jb mbr_end_ok
 cmp ax,[capacity]
 ja mbr_bad
mbr_end_ok:
 mov [range_end],ax
 mov [range_end+2],dx
 mov di,si
 add di,16
mbr_inner:
 cmp di,offset mbr+510
 jae mbr_outer_next
 cmp byte ptr [di+4],0
 je mbr_inner_next
 # Disjoint if other.start >= this.end or other.end <= this.start.
 mov ax,[di+8]
 mov dx,[di+10]
 cmp dx,[range_end+2]
 ja mbr_inner_next
 jb mbr_compare_end
 cmp ax,[range_end]
 jae mbr_inner_next
mbr_compare_end:
 add ax,[di+12]
 adc dx,[di+14]
 jc mbr_bad
 cmp dx,[range_start+2]
 jb mbr_inner_next
 ja mbr_bad
 cmp ax,[range_start]
 ja mbr_bad
mbr_inner_next:
 add di,16
 jmp mbr_inner
mbr_outer_next:
 add si,16
 cmp si,offset mbr+510
 jb mbr_outer
 clc
 ret
mbr_bad:
 stc
 ret
check_logical_link:
 mov al,[ebrtab+20]
 call is_extended
 jnc logical_link_ok
 mov ax,[extbase]
 mov dx,[extbase+2]
 add ax,[ebrtab+24]
 adc dx,[ebrtab+26]
 jc logical_link_bad
 mov bx,[part]
 mov cx,[part+2]
 add bx,[partlen]
 adc cx,[partlen+2]
 jc logical_link_bad
 cmp dx,cx
 jb logical_link_bad
 ja logical_link_ok
 cmp ax,bx
 jb logical_link_bad
logical_link_ok:
 clc
 ret
logical_link_bad:
 stc
 ret
accept_volume:
 # Cross-check each selected VBR via independent transfer paths before exposure.
 push es
 push ds
 pop es
 mov si,offset buffer
 mov di,offset rejected
 mov cx,256
 rep movsw
 pop es
 call read_one_fast
 jc accept_bad
 push es
 push ds
 pop es
 mov si,offset rejected
 mov di,offset buffer
 mov cx,256
 repe cmpsw
 pop es
 jne accept_bad
 # Record only accepted, bounded volumes. Preserve shared hardware state.
 xor ax,ax
 mov al,[found_count]
 mov bx,33
 mul bx
 mov di,offset volume_records
 add di,ax
 mov ax,[part]
 mov [di],ax
 mov ax,[part+2]
 mov [di+2],ax
 mov ax,[volsize]
 mov [di+4],ax
 mov ax,[volsize+2]
 mov [di+6],ax
 add di,8
 xor bx,bx
 mov bl,[found_count]
 shl bx,1
 mov [bpbptr+bx],di
 push es
 push ds
 pop es
 mov si,offset buffer+11
 mov cx,25
 rep movsb
 pop es
 inc byte ptr [found_count]
 clc
 ret
accept_bad:
 mov byte ptr [why],15
 stc
 ret
mount_valid:
 # Keep the legacy metadata and single-volume swap ABI for unit zero.
 mov ax,[volume_records]
 mov [part],ax
 mov ax,[volume_records+2]
 mov [part+2],ax
 mov ax,[volume_records+4]
 mov [volsize],ax
 mov ax,[volume_records+6]
 mov [volsize+2],ax
 push es
 push ds
 pop es
 mov si,offset volume_records+8
 mov di,offset bpb
 mov cx,25
 rep movsb
 pop es
 cmp byte ptr [removable],1
 jne multi_ready
 mov word ptr [bpbptr],offset bpb
multi_ready:
 mov al,[found_count]
 mov [unit_count],al
 call report_identity
 call report_trace
 mov byte ptr [online],1
 .ifdef PROBE
 mov dx,offset mbrmsg
 call print
 mov si,offset mbr
 call dump_sector
 mov byte ptr [online],0
 call disconnect
 .endif
 call bios_ticks
 sub dx,[init_ticks]
 mov [init_ticks],dx
 cmp byte ptr [runtime_mount],1
 je remount_return
 les bx,[req]
 mov al,[unit_count]
 mov es:[bx+13],al
 xor ah,ah
 mov cx,33
 mul cx
 add ax,offset volume_records
 cmp byte ptr [removable],1
 jne init_end_selected
 mov ax,offset full_end
init_end_selected:
 mov es:[bx+14],ax
 mov word ptr es:[bx+16],cs
 mov word ptr es:[bx+18],offset bpbptr
 mov word ptr es:[bx+20],cs
 mov al,es:[bx+22]
 add al,'A'
 mov [letter],al
 mov dx,offset mounted
 call print
 cmp byte ptr [rw_enabled],1
 jne mounted_ro
 mov dx,offset rwmsg
 jmp mounted_mode
mounted_ro:
 mov dx,offset romode
mounted_mode:
 call print
 mov al,[unit_count]
 add al,'0'
 mov [count_digit],al
 mov dx,offset count_msg
 call print
remount_return:
 mov ax,0x0100
 ret
layout_error:
 call report_layout
 call report_trace
 call disconnect
 mov dx,offset laymsg
 jmp init_fail
init_io_error:
 call report_trace
 call disconnect
 cmp byte ptr [attempt],3
 jae io_final
 mov dx,offset retrymsg
 call print
 # Wait up to 18 BIOS ticks with an independent iteration bound.
 call bios_ticks
 mov [retry_tick],dx
 mov si,0xffff
retry_delay:
 call bios_ticks
 sub dx,[retry_tick]
 cmp dx,18
 jae retry_now
 dec si
 jnz retry_delay
retry_now:
 jmp retry_probe
io_final:
 mov dx,offset iomsg
 jmp init_fail
rom_error:
 mov dx,offset rommsg
init_fail:
 call print
 cmp byte ptr [runtime_mount],1
 je remount_fail_return
 .ifndef PROBE
 cmp byte ptr [removable],1
 jne init_no_unit
 cmp byte ptr [hardware_ok],1
 jne init_no_unit
 # Reserve a DOS unit with a harmless placeholder BPB; all media I/O fails
 # until explicit mount. Never advertise placeholder as online.
 push ds
 pop es
 mov si,offset offline_bpb
 mov di,offset bpb
 mov cx,25
 rep movsb
 mov byte ptr [online],0
 mov byte ptr [unit_count],1
 mov word ptr [bpbptr],offset bpb
 mov byte ptr [safe_off],1
 mov byte ptr [rw_enabled],0
 mov byte ptr [changed],1
 les bx,[req]
 mov byte ptr es:[bx+13],1
 mov word ptr es:[bx+14],offset full_end
 mov word ptr es:[bx+16],cs
 mov word ptr es:[bx+18],offset bpbptr
 mov word ptr es:[bx+20],cs
 mov dx,offset reservedmsg
 call print
 mov ax,0x0100
 ret
init_no_unit:
 .endif
 les bx,[req]
 mov byte ptr es:[bx+13],0
 mov word ptr es:[bx+14],0
 mov word ptr es:[bx+16],cs
 mov word ptr es:[bx+18],0
 mov word ptr es:[bx+20],0
remount_fail_return:
 mov ax,0x810c
 ret
bios_ticks:
 push ax
 push bx
 push si
 push di
 push bp
 push ds
 push es
 xor ah,ah
 int 0x1a
 pop es
 pop ds
 pop bp
 pop di
 pop si
 pop bx
 pop ax
 ret
print:
 pushf
 push ax
 push bx
 push cx
 push dx
 push si
 push di
 push bp
 push ds
 push es
 mov ah,9
 int 0x21
 pop es
 pop ds
 pop bp
 pop di
 pop si
 pop dx
 pop cx
 pop bx
 pop ax
 popf
 ret
# ATA IDENTIFY text words have bytes in reverse order; sanitize DOS terminators.
id_string:
 lodsw
 xchg al,ah
 call id_char
 mov al,ah
 call id_char
 loop id_string
 ret
id_char:
 cmp al,32
 jb id_blank
 cmp al,126
 ja id_blank
 cmp al,36
 jne id_store
id_blank:
 mov al,' '
id_store:
 mov [di],al
 inc di
 ret
report_identity:
 mov dx,offset id_msg
 call print
 # Whole MiB = total 512-byte sectors / 2048; 32-bit unsigned.
 mov ax,[capacity]
 mov dx,[capacity+2]
 mov cx,11
id_shift:
 shr dx,1
 rcr ax,1
 loop id_shift
 # Divide 32-bit value by ten, high word first. Build DOS string backwards.
 mov di,offset id_size_end
 mov bx,10
id_digit:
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
 jnz id_digit
 or dx,dx
 jnz id_digit
 mov dx,di
 call print
 ret
# Compact hex diagnostics for the boot screen and identical COM probe.
report_trace:
 mov al,[attempt]
 mov di,offset trace_attempt
 call hexpair
 mov al,[trace_step]
 mov di,offset trace_step_out
 call hexpair
 mov al,[bridge_ver]
 mov di,offset trace_ver
 call hexpair
 mov al,[stage]
 mov di,offset trace_poll
 call hexpair
 mov al,[status]
 mov di,offset trace_status
 call hexpair
 mov al,[id_caps+1]
 mov di,offset trace_caps
 call hexpair
 mov al,[id_caps]
 call hexpair
 mov al,[id_cap+3]
 mov di,offset trace_cap
 call hexpair
 mov al,[id_cap+2]
 call hexpair
 mov al,[id_cap+1]
 call hexpair
 mov al,[id_cap]
 call hexpair
 mov dx,offset trace_msg
 jmp print
hexpair:
 push ax
 mov cl,4
 shr al,cl
 call hex_digit
 pop ax
 and al,15
 call hex_digit
 ret
hex_digit:
 and al,15
 add al,'0'
 cmp al,'9'
 jbe hex_store
 add al,7
hex_store:
 mov [di],al
 inc di
 ret
# Summary is safe at CONFIG.SYS; full dumps only in the standalone COM.
report_layout:
 mov di,offset layout_reason
 mov al,[why]
 call hexpair
 mov di,offset layout_sig
 mov al,[mbr+511]
 call hexpair
 mov al,[mbr+510]
 call hexpair
 mov di,offset layout_pt
 mov al,[mbr+450]
 call hexpair
 mov al,[mbr+466]
 call hexpair
 mov al,[mbr+482]
 call hexpair
 mov al,[mbr+498]
 call hexpair
 mov dx,offset layout_msg
 call print
 .ifdef PROBE
 mov dx,offset mbrmsg
 call print
 mov si,offset mbr
 call dump_sector
 mov dx,offset badmsg
 call print
 mov di,offset bad_lba
 mov al,[reject_lba+3]
 call hexpair
 mov al,[reject_lba+2]
 call hexpair
 mov al,[reject_lba+1]
 call hexpair
 mov al,[reject_lba]
 call hexpair
 mov di,offset bad_reason
 mov al,[reject_why]
 call hexpair
 mov dx,offset bad_info
 call print
 mov si,offset rejected
 call dump_sector
 .endif
 ret
.ifdef PROBE
dump_sector:
 mov bp,32
 dump_row:
 mov di,offset dump_line
 mov bx,16
 dump_byte:
 lodsb
 call hexpair
 inc di
 dec bx
 jnz dump_byte
 mov dx,offset dump_line
 call print
 dec bp
 jnz dump_row
 ret
dump_line: .ascii "00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 \r\n$"
mbrmsg: .ascii "LBA 0 sector (512 bytes):\r\n$"
badmsg: .ascii "Last rejected BPB (512 bytes):\r\n$"
bad_info: .ascii "LBA="
bad_lba: .ascii "00000000 reason="
bad_reason: .ascii "00\r\n$"
.endif
layout_msg: .ascii "Layout reason="
layout_reason: .ascii "00 MBR signature="
layout_sig: .ascii "0000 types="
layout_pt: .ascii "00000000\r\n$"
why: .byte 0
reject_why: .byte 0
reject_lba: .long 0
scanptr: .word 0
scanleft: .byte 0
ebrleft: .byte 0
extbase: .long 0
extend: .long 0
ebr: .long 0
ebrtab: .space 32
mbr: .space 512
rejected: .space 512
attempt: .byte 0
trace_step: .byte 0
id_caps: .word 0
id_cap: .long 0
retry_tick: .word 0
trace_msg: .ascii "Probe attempt="
trace_attempt: .ascii "00 step="
trace_step_out: .ascii "00 bridge="
trace_ver: .ascii "00 poll="
trace_poll: .ascii "00 ATA="
trace_status: .ascii "00 caps="
trace_caps: .ascii "0000 sectors="
trace_cap: .ascii "00000000\r\n$"
retrymsg: .ascii "LPTSTORE: trying next startup profile...\r\n$"

mbr_has_part: .byte 0
found_count: .byte 0
range_start: .long 0
range_end: .long 0
count_msg: .ascii "LPTSTORE: volumes mounted: "
count_digit: .ascii "0\r\n$"
partlen: .long 0
initmsg: .ascii "LPTSTORE 0.0.4: probing CF...\r\n$"
mounted: 
 .ifdef PROBE
 .ascii "LPTSTORE: standalone probe OK, simulated drive "
 .else
 .ascii "LPTSTORE: mounted "
 .endif
letter: .ascii "?: $"
rwmsg: .ascii "(read/write)\r\n$"
romode: .ascii "(read-only)\r\n$"
laymsg: .ascii "LPTSTORE: unsupported FAT12/16 layout.\r\n$"
iomsg: .ascii "LPTSTORE: bridge/ATA error.\r\n$"
rommsg: .ascii "LPTSTORE: incompatible Sharp ROM/port; no drive installed.\r\n$"

offline_bpb:
 .word 512
 .byte 2
 .word 1
 .byte 2
 .word 112,720
 .byte 0xfd
 .word 2,9,2
 .long 0,0
reservedmsg: .ascii "LPTSTORE: drive reserved offline; CFUTIL /M to mount.\r\n$"
full_end:
.ifdef PROBE
probe_entry:
 push cs
 pop ds
 cld
 mov word ptr [req],offset probe_req
 mov word ptr [req+2],cs
 call init
 test ax,0x8000
 jnz probe_failed
 mov ax,0x4c00
 int 0x21
probe_failed:
 mov ax,0x4c01
 int 0x21
probe_req: .byte 30,0,0
 .space 19
 .byte 2
 .space 7
.global format_mode
format_mode: .byte 0
.include "format.inc"
.endif
