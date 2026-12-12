# LPTSTORE 0.0.1

**Parallel Port Storage devices for 8088 PCs**

Small native DOS block-device driver for external parallel-port storage. Written in 8086 assembly; no ASPI stack or third-party DOS driver required.

## Supported hardware

Version 0.0.1 supports the Sharp PC-7100 with Vadem ROM 3.0B, parallel printer mode at 3BCh, and a Shuttle EPAT/EP1284 C7-based parallel CF adapter (Datafab MDCFE-SR). FAT12/FAT16 volume support relies on the host DOS kernel. The current target is MS-DOS 6.22. Generic XT LPT, portable parallel HDDs, Iomega ZIP and DOS2X integration are future work, not supported configurations. The CPU instruction set is 8086/8088-compatible; the hardware interface is currently Sharp-specific.

## Install

Copy `LPTSTORE.SYS` to a bootable DOS disk and add to `CONFIG.SYS`:

```ini
DEVICE=A:\LPTSTORE.SYS /RW
```

Boot with a supported card installed. The driver assigns a DOS drive letter. On a machine with only A: and B: floppy units this is normally C:. Use `DIR C:\` to check the volume. Remove `/RW` to mount read-only. Back up the card before testing. No partitioning or formatting is required for an already supported volume. The example configuration defaults to fixed mode, with the smaller resident footprint.

## Utilities

| Utility | Purpose |
|---|---|
| `CFTEST.COM` | Read-only DOS block-device diagnostic |
| `CFPROBE.COM` | Standalone hardware probe; not a mounted drive |
| `CFBENCH.COM` | File benchmark on C: (creates a 512 KiB scratch file, refuses an existing filename) |
| `CFCTL.COM` | Status and experimental manual media management on C: |
| `TESTCF.BAT` | Runs the read diagnostic; logs to A:\RESULTS.TXT |
| `BENCHCF.BAT` | Runs the write/read benchmark on a backed-up card; logs to A:\RESULTS.TXT |

The utilities expect DOS 6; the media-control utility requires DOS 6.22 specifically. The benchmark and control utility expect the LPTSTORE drive to be C:. The standalone probe is for diagnosing an unmounted device, not a live mounted drive.

## Experimental removable mode

Add `/REMOVABLE` after `/RW` in `CONFIG.SYS` to enable experimental media swapping. No Windows, SMARTDRV, SHARE, redirectors or TSR disk caches while swapping. Run CFCTL directly from A: with all CF applications and files closed. Do not swap during FCB applications, batch jobs or redirected I/O.

- `CFCTL` — status, model, firmware, whole MiB, access mode.
- `CFCTL /U` — flush DOS, disconnect, reserve C: offline.
- `CFCTL /M` — reprobe, request DOS media rebuild, mount read-only.
- `CFCTL /S` — unmount then prompt for replacement and remount on Enter.
- `CFCTL /RO` — flush and make the current card read-only.
- `CFCTL /RW` — flush and enable writes on the current card.

Switch off only the external reader after CFCTL reports unmounted. Replace the CF, switch the reader on, and press Enter. Never hot-plug a live CF. Check `DIR C:` before enabling writes. Do not remove media on a failed unmount; reboot after a failed DOS rebuild or I/O fault. C: remains assigned while offline. The open-file scan is not a guarantee for FCB applications or third-party caches. There is no automatic surprise-removal detection. Use backed-up test media only.

## Build

GNU Make and GNU binutils with ELF i386 support (`as`, `ld`) are required. No Python, proprietary assembler or compiler is required. On Windows, use a GNU toolchain targeting i386 ELF, or WSL. Override `AS` and `LD` on the make command line if necessary.

```sh
make
make clean
```

Outputs: `LPTSTORE.SYS`, `CFTEST.COM`, `CFPROBE.COM`, `CFBENCH.COM`, `CFCTL.COM`.

## Status

R15 demonstrated mounting and Windows 3.0 startup on the PC-7100. R16B is the preceding read/write baseline. R17 adds experimental manual media swapping; it has not been physically qualified for swapping. Version 0.0.1 has been assembled and linked, but requires its own hardware regression test. The private `SHPCFR1` signature and R17 control ABI are intentionally unchanged for tool compatibility. No generic XT compatibility claim is made yet.

## License

See `COPYING` (GNU GPL version 2). EPAT protocol sequences are based on Linux `epat.c` by Grant R. Guenther, GPL-2.0-or-later; original attribution is retained in `engine.inc`. No DOS system files, Shuttle binaries, or ROM images are distributed here.
