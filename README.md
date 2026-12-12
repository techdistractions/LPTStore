# LPTSTORE 0.0.3 (experimental)

**Parallel Port Storage Devices for 8088 PCs**

Native DOS block-device driver for parallel-port storage, written in strict 8086 assembly. Current hardware: Sharp PC-7100 (Vadem ROM 3.0B, parallel printer mode at 3BCh), Datafab MDCFE-SR / Shuttle EPAT C7 CF adapter. DOS 6.22. No ASPI, redirector or third-party driver required. Generic XT hardware, other protocols and DOS2X are not supported yet.

## Installation

Copy LPTSTORE.SYS and CFUTIL.COM to a DOS 6.22 boot disk. Example CONFIG.SYS:

```
DEVICE=A:\LPTSTORE.SYS
```

In fixed mode, boot with a backed-up card inserted. The driver selects the first supported FAT12/16 primary or logical partition (or a superfloppy). It allocates one DOS drive letter. `CFUTIL` shows the letter, status, model and capacity. No parameters means fixed read/write with the smaller resident footprint. `/RO` enables read-only protection. `/SUPSWAP` retains optional removable-media code; combine with `/RO` if required. `/RW` is no longer necessary; replace old `/REMOVABLE` settings with `/SUPSWAP`. Removable mode is experimental; no card at boot should reserve a letter but that path has not been hardware tested. The qualification disk includes SWAP.CFG and FIXED.CFG; copy the desired file to CONFIG.SYS and reboot.

## CFUTIL

| Command | Function |
|---|---|
| `CFUTIL` | Status and card identity |
| `CFUTIL /M` | Mount; rebuild DOS media state before restoring configured access |
| `CFUTIL /U` | Flush, disconnect and reserve letter offline |
| `CFUTIL /S` | Interactive safe swap |
| `CFUTIL /RO` | Set read-only |
| `CFUTIL /RW` | Set read/write |
| `CFUTIL /B` | 512 KiB sequential and random file benchmark; creates exclusive scratch file, verifies and deletes on success |
| `CFUTIL /T` | Read-only volume test, repeated sector reads at 32/64 MiB boundaries if present and final sector, directory/file read |
| `CFUTIL /P` | Read-only partition/volume information; mounted volume test or offline raw MBR probe |
| `CFUTIL /F16` | Destructive partition + quick format, FAT12 up to 16 MiB |
| `CFUTIL /F32` | Destructive partition + quick format, near 32 MB FAT12, 8 KiB clusters |
| `CFUTIL /FAT16` | Destructive partition + quick format, FAT16, nominal 32 MB to near 2 GiB |
| `CFUTIL /?` | Help |

`QUALIFY` runs /T and /B, saving A:\RESULTS.TXT. Benchmark latency is within a 512 KiB file, not full-card random access. Repeated sector reads exercise addressing but are not independent proof that no LBA aliases exist. Only back-up/test cards should be used for write qualification.

### Swap procedure

Close Windows, applications and all CF files. Disable SMARTDRV, SHARE, redirectors, TSR caches and FCB applications before swapping. Boot with `/SUPSWAP`. From the A: prompt run `CFUTIL /S`. Only after it reports safely unmounted switch off the external reader, change cards, switch the reader on, then press Enter. Never remove a live card. The DOS drive letter is reserved even when offline. If the rebuild fails, reboot before use. DOS 6.22 internal DPB/SFT structures are used; open-file checks cannot guarantee safety for FCB apps or third-party caches. No surprise-removal handling. Other DOS versions are not supported by CFUTIL.

### Partitioning and formatting (spare cards only)

Reboot with F5 to bypass CONFIG.SYS and AUTOEXEC.BAT; run from A: with no other parallel storage driver or cache. CFUTIL refuses formatting if LPTSTORE is installed (including offline). Choose /F16, /F32 or /FAT16 explicitly. Check displayed device identity. Type uppercase ERASE to proceed. Do not swap during the operation. Existing partition table and filesystem metadata are overwritten. This is a quick format, not secure erasure or a surface test. Metadata is read back and cache flushed if advertised. MBR is written last. Reboot normally to mount. Formatting is unqualified on hardware; a failure may leave the card unusable until reformatted. No multi-partition editor or bootable CF system transfer is implemented.

FAT12 profiles use 512-byte sectors, 16 sectors/cluster, two 12-sector FATs, 512 root entries, one reserved sector, start LBA63. /F32 caps at 65,024 sectors (31.75 MiB) and accepts nominal 32 MB cards with at least 60,000 sectors. FAT16 profile uses two 256-sector FATs, 4–64 sectors/cluster, one reserved sector and 512 root entries, maximum 0x3ff000 sectors. Host DOS determines FAT compatibility. Actual card capacities and different geometry must be qualified; target 16 MB–2 GB.

## Build

GNU Make and GNU binutils with ELF i386 support (as, ld). No Python or proprietary compiler needed. On Windows use WSL or i386 ELF GNU toolchain. `make` builds LPTSTORE.SYS and CFUTIL.COM. `make clean` removes build outputs. CFUTIL links the shared driver probe and three command modules into a single COM; its 33 KiB transient scratch space is shared. It requires 64 KiB free program memory. MEMX and DOS system files are not part of the source build.

## Status

0.0.3 is experimental, derived from 0.0.2. Default access is now read/write, swap support is opt-in, and CFUTIL /RO and /RW work in fixed mode. Remount validates the volume using the configured access mode before restoring writes. R15 physically demonstrated CF access and Windows 3.0 startup. The write and removable paths in this release, offline startup, new formatting, large-card access and the combined COM have not been hardware qualified. Fixed resident size is approximately 5.5 KiB; optional swap mode approximately 9.9 KiB (full initializer retained). No change to the R10B read engine or write handshake. Reducing removable resident footprint and generic XT support remain outstanding.

## Planned device support

- Original parallel Iomega ZIP 100: PPA transport, SCSI command backend; next development target.
- ZIP Plus and newer parallel drives: IMM transport; separate qualification.
- CFLPT 8-bit adapter: protocol and unidirectional LPT compatibility to be established from hardware or vendor documentation.
- Generic XT parallel port: separate I/O backend, with Sharp PC-7100 MMIO acceleration retained.

The ZIP backend will share the DOS block-device, partition discovery and media-state code, but not the ATA command engine. Initial work will use read-only INQUIRY, TEST UNIT READY, REQUEST SENSE, READ CAPACITY and READ commands, followed by controlled write and eject qualification. Only selected backend code should remain resident. See Linux `drivers/scsi/ppa.c` and `drivers/scsi/imm.c` for transport references; no ZIP support is present in 0.0.3.

## Licence

GNU GPL v2, see COPYING. EPAT protocol sequences based on Linux epat.c by Grant R. Guenther, GPL-2.0-or-later. Original attribution retained in engine.inc. No DOS system files, Shuttle binaries or ROM images in source/binary ZIP packages.
