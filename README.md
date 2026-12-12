# LPTSTORE 0.0.4

**Parallel Port Storage Devices for 8088 PCs**

Experimental native DOS block-device driver, strict 8086 assembly, Sharp PC-7100 Vadem ROM 3.0B / printer port 3BCh / Datafab MDCFE-SR Shuttle EPAT C7 parallel CF. No ASPI or redirector. Generic XT, CFLPT and ZIP are planned, not supported yet.

## Install

Copy LPTSTORE.SYS and CFUTIL.COM to DOS 6.22. In CONFIG.SYS:

```
DEVICE=A:\LPTSTORE.SYS
LASTDRIVE=H
```

No parameters: fixed, read/write. `/RO`: fixed read-only. `/SUPSWAP`: optional single-volume removable support; combine with `/RO` as needed. Fixed mode enumerates up to four supported FAT12/FAT16 primary or logical partitions (primary table order, then forward EBR chain order). DOS assigns letters. Unpartitioned FAT media supported when no recognized partition table is found. Card bounds, primary table overlap, logical container limits and next EBR placement are checked. Every accepted VBR is compared through two transfer routines. The card must remain connected; an I/O fault takes all units offline. Boot with the card attached; if initialization fails, warm reboot. Use backed-up media.

Swap mode deliberately exposes only the first supported volume. Multi-volume runtime access-mode changes and swapping are refused; reboot with the appropriate option. No third-party disk caches, SHARE, Windows, FCB applications or redirectors during swapping. CFUTIL requires DOS 6.22. The DOS2X variant in dos2/ supports fixed FAT12 only (<=65535 volume sectors, <=4084 data clusters, <=16 sectors/cluster); use the matching boot image. It does not implement FAT16 in the DOS2 kernel. The DOS2 port does not parse options or support CFUTIL.

## CFUTIL (DOS 6.22)

| Command | Function |
|---|---|
| CFUTIL or /P | Card status and mounted drive letters with partition start LBA and volume sectors; /P without driver probes raw MBR |
| /M /U /S | Mount / unmount / swap (single-unit /SUPSWAP only) |
| /RO /RW | Change access (single unit only) |
| /B | 512 KiB file benchmark on first unit |
| /T | Read integrity and high-sector tests on first unit |
| /F16 | Create one FAT12 partition up to 16 MiB |
| /F32 | Create one FAT12 partition near 32 MB |
| /FAT16 | Create one FAT16 partition, nominal 32 MB to near 2 GiB |
| /F2 /F4 | Replace entire partition table with two/four equal FAT12 primary partitions, up to 16 MiB each |
| /? | Help |

Formatting is destructive and experimental. Use spare cards only. Boot DOS 6.22 with F5 to bypass CONFIG.SYS and AUTOEXEC.BAT. Run from A: with no other parallel storage driver or cache. Check the reported card identity. Type uppercase ERASE to confirm. The formatter overwrites filesystem metadata and the partition table, not every data sector. It reads back each metadata sector and commits the MBR last. /F2 and /F4 use 512-byte sectors, 8 KiB clusters, two 12-sector FATs, 512 root entries; first LBA 63, subsequent volumes contiguous. Each volume gets a distinct label LPTCF1..4. Surplus capacity is unused. Individual partition editing/deletion, formatting existing partitions in place, and CF boot system transfer are not implemented. No media swap while formatting. If an operation fails, do not mount the partially formatted card.

## Build

GNU Make and GNU binutils with ELF i386 support. `make` builds LPTSTORE.SYS and CFUTIL.COM. `make clean` removes outputs. `make -C dos2` builds DOS2X-specific LPTSTORE.SYS. No Python or proprietary assembler/compiler required. DOS/MEMX and boot images are not part of the public source build.

## Qualification

0.0.3 DOS2X FAT12 single-volume basic read/write, program execution and deletion passed on physical PC-7100. 0.0.4 multiple FAT12 partition mounting and operation under DOS2X on the physical Sharp PC-7100 confirmed by the hardware tester on 2026-12-12. No transfer-engine changes. Fixed mode releases unused volume records (33 bytes per additional volume). Multi-volume formatter, cold starts, mixed and large-card volumes, EBRs and swap still need hardware qualification. DOS 6.22 multi-volume FAT16 and per-volume write-integrity tests remain unverified. CFUTIL /B and /T remain first-volume tests. Native FAT16 on DOS2X is separate kernel work.

## Licence

GNU GPL v2, see COPYING. EPAT protocol sequences based on Linux epat.c by Grant R. Guenther, GPL-2.0-or-later; original attribution in engine.inc. No DOS system files, Shuttle binaries or ROM images in source/binary packages.
