# Only assembled into standalone CFUTIL probe. No DOS mounted LPTSTORE unit.
fmt_main:
 call report_identity
 cmp byte ptr [format_mode],2
 je fmt_multi
 cmp byte ptr [format_mode],4
 je fmt_multi
 cmp byte ptr [format_mode],64
 je fmt_16bit
 mov ax,32768
 cmp byte ptr [format_mode],16
 jne fmt_near32
 # 16 MB nominal media can be slightly smaller than 16 MiB.
 cmp word ptr [capacity+2],0
 jne fmt_size
 mov ax,[capacity]
 cmp ax,2048
 jb fmt_small_exit
 sub ax,63
 cmp ax,32768
 jbe fmt_size
 mov ax,32768
 jmp fmt_size
fmt_near32:
 # Nominal 32 MB card: use all sectors after LBA63, capped below FAT12 limit.
 mov ax,65024
 cmp word ptr [capacity+2],0
 jne fmt_size
 mov ax,[capacity]
 cmp ax,60000
 jb fmt_small_exit
 sub ax,63
 cmp ax,65024
 jbe fmt_size
 mov ax,65024
fmt_size:
 xor dx,dx
 jmp fmt_common
fmt_16bit:
 # Use at most 0x003ff000 sectors (just below 2 GiB).
 # 256 sectors per FAT permit any legal FAT16 cluster count.
 mov ax,[capacity]
 mov dx,[capacity+2]
 or dx,dx
 jnz fmt16_large
 cmp ax,62500
 jb fmt_small_exit
fmt16_large:
 sub ax,63
 sbb dx,0
 cmp dx,0x003f
 ja fmt16_cap
 jb fmt16_size
 cmp ax,0xf000
 jbe fmt16_size
fmt16_cap:
 mov ax,0xf000
 mov dx,0x003f
fmt16_size:
 mov [fmt_total],ax
 mov [fmt_total+2],dx
 sub ax,545 # reserved 1 + FATs 512 + root 32
 sbb dx,0
 mov bx,4
fmt16_clusters:
 cmp dx,bx
 jae fmt16_double
 push ax
 push dx
 div bx
 cmp ax,65518
 pop dx
 pop ax
 jbe fmt16_clusters_ok
fmt16_double:
 shl bx,1
 cmp bx,64
 jbe fmt16_clusters
 jmp fmt_small_exit
fmt16_clusters_ok:
 mov [fmt_vbr+13],bl
 mov word ptr [fmt_vbr+22],256
 mov word ptr [fmt_vbr+26],128
 mov word ptr [fmt_heads],128
 mov word ptr [fmt_fat2],320
 mov word ptr [fmt_root_lba],576
 mov word ptr [fmt_end],608
 mov byte ptr [fmt_fat+3],0xff
 mov byte ptr [fmt_vbr+57],'1'
 mov byte ptr [fmt_vbr+58],'6'
 mov byte ptr [fmt_mbr+450],6
 mov ax,[fmt_total]
 mov dx,[fmt_total+2]
 or dx,dx
 jnz fmt_common
 mov byte ptr [fmt_mbr+450],4
fmt_common:
 mov [fmt_total],ax
 mov [fmt_total+2],dx
 mov [fmt_mbr+446+12],ax
 mov [fmt_mbr+446+14],dx
 or dx,dx
 jnz fmt_long_total
 mov [fmt_vbr+19],ax
 jmp fmt_total_ok
fmt_long_total:
 mov word ptr [fmt_vbr+19],0
 mov [fmt_vbr+32],ax
 mov [fmt_vbr+34],dx
fmt_total_ok:
 add ax,63
 adc dx,0
 cmp dx,[capacity+2]
 jb fmt_fit
 ja fmt_small_exit
 cmp ax,[capacity]
 ja fmt_small_exit
fmt_fit:
 # CHS end: divide 32-bit last LBA by sectors/cylinder first.
 sub ax,1
 sbb dx,0
 push ax
 push dx
 mov ax,[fmt_heads]
 mov bx,63
 mul bx
 mov bx,ax
 pop dx
 pop ax
 div bx
 mov cx,ax # cylinder <= 1023 for chosen geometries
 mov ax,dx
 xor dx,dx
 mov bx,63
 div bx
 mov [fmt_mbr+451],al
 inc dl
 mov al,ch
 and al,3
 mov cl,6
 shl al,cl
 or dl,al
 mov [fmt_mbr+452],dl
 # cylinder low byte recomputed without cl shift corruption
 mov ax,[fmt_total]
 mov dx,[fmt_total+2]
 add ax,62
 adc dx,0
 push ax
 push dx
 mov ax,[fmt_heads]
 mov bx,63
 mul bx
 mov bx,ax
 pop dx
 pop ax
 div bx
 mov [fmt_mbr+453],al
 cmp byte ptr [format_mode],64
 jne fmt_announce12
 mov dx,offset fmt_profile16
 jmp fmt_announce
fmt_announce12:
 mov dx,offset fmt_profile12
fmt_announce:
 call print
 mov dx,offset fmt_warning
 call print
 push es
 mov dx,offset fmt_input
 mov ah,0x0a
 int 0x21
 pop es
 push cs
 pop ds
 cmp byte ptr [fmt_input+1],5
 jne fmt_cancel
 cmp word ptr [fmt_input+2],0x5245
 jne fmt_cancel
 cmp word ptr [fmt_input+4],0x5341
 jne fmt_cancel
 cmp byte ptr [fmt_input+6],'E'
 jne fmt_cancel
 # Re-read MBR after confirmation; fail if anything changed.
 mov word ptr [lba],0
 mov word ptr [lba+2],0
 mov byte ptr [operation],4
 call read_one_fast
 jc fmt_error
 push es
 push ds
 pop es
 mov si,offset mbr
 mov di,offset buffer
 mov cx,256
 repe cmpsw
 pop es
 jne fmt_error
 mov dx,offset fmt_start
 call print
 # 1 reserved, two FATs, 32 root sectors. MBR last.
 mov word ptr [lba],63
fmt_loop:
 mov si,offset fmt_zero
 mov ax,[lba]
 cmp ax,63
 jne fmt_not_vbr
 mov si,offset fmt_vbr
fmt_not_vbr:
 cmp ax,64
 je fmt_fat_select
 cmp ax,[fmt_fat2]
 jne fmt_not_fat
fmt_fat_select:
 mov si,offset fmt_fat
fmt_not_fat:
 cmp ax,[fmt_root_lba]
 jne fmt_not_root
 mov si,offset fmt_root
fmt_not_root:
 call fmt_write_verify
 jc fmt_error
 inc word ptr [lba]
 test word ptr [lba],31
 jnz fmt_next
 mov dx,offset fmt_dot
 call print
fmt_next:
 mov ax,[lba]
 cmp ax,[fmt_end]
 jb fmt_loop
 call fmt_flush
 jc fmt_error
 mov dx,offset fmt_commit
 call print
 mov word ptr [lba],0
 mov si,offset fmt_mbr
 call fmt_write_verify
 jc fmt_error
 call fmt_flush
 jc fmt_error
 call disconnect
 mov dx,offset fmt_done
 call print
 mov ax,0x4c00
 int 0x21
fmt_small_exit:
 mov dx,offset fmt_small
 jmp fmt_abort
fmt_cancel:
 mov dx,offset fmt_cancelled
 jmp fmt_abort
fmt_error:
 mov dx,offset fmt_failed
fmt_abort:
 call disconnect
 call print
 mov ax,0x4c01
 int 0x21
fmt_flush:
 cmp byte ptr [can_flush],1
 jne flush_skip
 mov byte ptr [operation],8
 call flush_command
 call wait_done
 ret
flush_skip:
 clc
 ret
fmt_write_verify:
 mov [fmt_expected],si
 push es
 push ds
 pop es
 mov di,offset buffer
 mov cx,256
 rep movsw
 pop es
 mov byte ptr [operation],8
 mov byte ptr [batch],1
 call issue_read
 jc fmt_sector_fail
 call wait_drq
 jc fmt_sector_fail
 mov si,offset buffer
 call write_block
 call wait_done
 jc fmt_sector_fail
 mov byte ptr [operation],4
 call read_one_fast
 jc fmt_sector_fail
 push es
 push ds
 pop es
 mov si,[fmt_expected]
 mov di,offset buffer
 mov cx,256
 repe cmpsw
 pop es
 jne fmt_sector_fail
 clc
 ret
fmt_sector_fail:
 stc
 ret
fmt_expected: .word 0
fmt_total: .long 0
fmt_heads: .word 16
fmt_fat2: .word 76
fmt_root_lba: .word 88
fmt_end: .word 120
fmt_input: .byte 8,0
 .space 9
fmt_profile12: .ascii "Selected FAT12 profile (16 MiB or near 32 MB).\r\n$"
fmt_profile16: .ascii "Selected FAT16 profile (card capacity, capped near 2 GiB).\r\n$"
fmt_warning: .ascii "WARNING: ERASE partition table and create one new FAT volume.\r\nAll old files/partitions lost. Spare CF only. Do not swap now.\r\nType ERASE (uppercase) to proceed, ENTER cancels: $"
fmt_start: .ascii "\r\nWriting/verifying FAT metadata...\r\n$"
fmt_dot: .ascii ".$"
fmt_commit: .ascii "\r\nWriting/verifying partition table...\r\n$"
fmt_done: .ascii "PASS. Reboot normally to mount.\r\n$"
fmt_small: .ascii "Card too small for selected profile; unchanged.\r\n$"
fmt_cancelled: .ascii "\r\nCancelled; no writes.\r\n$"
fmt_failed: .ascii "\r\nFAILED: card may be partially formatted. Do not mount.\r\n$"
fmt_mbr:
 .byte 0xfa,0xf4,0xeb,0xfd
 .space 446-(.-fmt_mbr)
 .byte 0,1,1,0,1,0,0,0
 .long 63,0
 .space 48
 .word 0xaa55
fmt_vbr:
 .byte 0xeb,0x3c,0x90
 .ascii "LPTSTORE"
 .word 512
 .byte 16
 .word 1
 .byte 2
 .word 512,0
 .byte 0xf8
 .word 12,63,16
 .long 63,0
 .byte 0x80,0,0x29
 .long 0x4c505432
 .ascii "LPTSTORE   "
 .ascii "FAT12   "
 .byte 0xfa,0xf4,0xeb,0xfd
 .space 510-(.-fmt_vbr)
 .word 0xaa55
fmt_fat: .byte 0xf8,0xff,0xff
 .space 509
fmt_root: .ascii "LPTSTORE   "
 .byte 8
 .space 500
fmt_zero: .space 512

# Whole-card multi-FAT12 provisioning, explicit destructive confirmation.
# Split usable capacity into 2 or 4 equal volumes, capped at 16 MiB each.
fmt_multi:
 xor ax,ax
 mov al,[format_mode]
 mov [multi_n],al
 mov bx,ax
 mov ax,[capacity]
 mov dx,[capacity+2]
 sub ax,63
 sbb dx,0
 jc fmt_small_exit
 # Avoid DIV overflow on large cards: clamp available sectors to n*32768.
 push ax
 push dx
 mov ax,32768
 mul bx
 mov cx,dx
 mov di,ax
 pop dx
 pop ax
 cmp dx,cx
 ja multi_clamp
 jb multi_divide
 cmp ax,di
 jbe multi_divide
multi_clamp:
 mov ax,di
 mov dx,cx
multi_divide:
 div bx
 cmp ax,2048
 jb fmt_small_exit
 mov [multi_size],ax
 # Build entire MBR in RAM before asking for confirmation.
 mov byte ptr [multi_i],0
 mov word ptr [multi_base],63
 mov word ptr [multi_base+2],0
multi_table:
 xor ax,ax
 mov al,[multi_i]
 mov cl,4
 shl ax,cl
 mov si,offset fmt_mbr+446
 add si,ax
 mov byte ptr [si],0
 mov byte ptr [si+4],1
 mov ax,[multi_base]
 mov dx,[multi_base+2]
 mov [si+8],ax
 mov [si+10],dx
 mov bx,[multi_size]
 mov [si+12],bx
 mov word ptr [si+14],0
 push si
 inc si
 call multi_chs
 pop si
 mov ax,[multi_base]
 mov dx,[multi_base+2]
 add ax,[multi_size]
 adc dx,0
 mov [multi_base],ax
 mov [multi_base+2],dx
 sub ax,1
 sbb dx,0
 add si,5
 call multi_chs
 inc byte ptr [multi_i]
 mov al,[multi_i]
 cmp al,[multi_n]
 jb multi_table
 mov dx,offset multi_warning
 call print
 push es
 mov dx,offset fmt_input
 mov ah,0x0a
 int 0x21
 pop es
 push cs
 pop ds
 cmp byte ptr [fmt_input+1],5
 jne fmt_cancel
 cmp word ptr [fmt_input+2],0x5245
 jne fmt_cancel
 cmp word ptr [fmt_input+4],0x5341
 jne fmt_cancel
 cmp byte ptr [fmt_input+6],'E'
 jne fmt_cancel
 # Same card/session check as original single-volume formatter.
 mov word ptr [lba],0
 mov word ptr [lba+2],0
 mov byte ptr [operation],4
 call read_one_fast
 jc fmt_error
 push es
 push ds
 pop es
 mov si,offset mbr
 mov di,offset buffer
 mov cx,256
 repe cmpsw
 pop es
 jne fmt_error
 mov byte ptr [multi_i],0
 mov word ptr [multi_base],63
 mov word ptr [multi_base+2],0
multi_volume:
 mov ax,[multi_size]
 mov [fmt_vbr+19],ax
 mov ax,[multi_base]
 mov dx,[multi_base+2]
 mov [fmt_vbr+28],ax
 mov [fmt_vbr+30],dx
 mov [lba],ax
 mov [lba+2],dx
 xor ax,ax
 mov al,[multi_i]
 inc al
 mov [fmt_vbr+39],al # distinct serial low byte
 add al,'0'
 mov [multi_label_digit],al
 mov word ptr [fmt_vbr+43],0x504c
 mov word ptr [fmt_vbr+45],0x4354
 mov byte ptr [fmt_vbr+47],'F'
 mov [fmt_vbr+48],al # label LPTCF1..4 (6th char)
 mov word ptr [fmt_vbr+49],0x2020
 mov word ptr [fmt_vbr+51],0x2020
 mov byte ptr [fmt_vbr+53],32
 mov dx,offset multi_progress
 call print
 mov word ptr [multi_rel],0
multi_sector:
 mov ax,[multi_rel]
 mov si,offset fmt_zero
 or ax,ax
 jne multi_not_vbr
 mov si,offset fmt_vbr
multi_not_vbr:
 cmp ax,1
 je multi_fat
 cmp ax,13
 jne multi_not_fat
multi_fat:
 mov si,offset fmt_fat
multi_not_fat:
 cmp ax,25
 jne multi_not_root
 mov si,offset multi_root
multi_not_root:
 call fmt_write_verify
 jc fmt_error
 add word ptr [lba],1
 adc word ptr [lba+2],0
 inc word ptr [multi_rel]
 cmp word ptr [multi_rel],57
 jb multi_sector
 mov ax,[multi_size]
 add [multi_base],ax
 adc word ptr [multi_base+2],0
 inc byte ptr [multi_i]
 mov al,[multi_i]
 cmp al,[multi_n]
 jb multi_volume
 call fmt_flush
 jc fmt_error
 mov dx,offset fmt_commit
 call print
 mov word ptr [lba],0
 mov word ptr [lba+2],0
 mov si,offset fmt_mbr
 call fmt_write_verify
 jc fmt_error
 call fmt_flush
 jc fmt_error
 call disconnect
 mov dx,offset fmt_done
 call print
 mov ax,0x4c00
 int 0x21
# DX:AX = physical sector, SI points to three CHS bytes; 16 heads, 63 SPT.
multi_chs:
 mov bx,1008
 div bx
 mov cx,ax
 mov ax,dx
 xor dx,dx
 mov bx,63
 div bx
 mov [si],al
 inc dl
 mov al,ch
 and al,3
 push cx
 mov cl,6
 shl al,cl
 pop cx
 or dl,al
 mov [si+1],dl
 mov [si+2],cl
 ret
multi_n: .byte 0
multi_i: .byte 0
multi_size: .word 0
multi_base: .long 0
multi_rel: .word 0
multi_warning: .ascii "WARNING: erase ALL existing partitions; create 2 or 4 FAT12 volumes.\r\nSpare card only. Do not swap now. Type ERASE (uppercase): $"
multi_progress: .ascii "Writing/verifying next FAT12 volume...\r\n$"
multi_root: .ascii "LPTCF"
multi_label_digit: .ascii "1     "
 .byte 8
 .space 500
