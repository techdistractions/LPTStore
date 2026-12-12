# LPTSTORE 0.0.4 qualification

2026-12-12: hardware tester confirmed that the DOS2X image loads multiple FAT12 partitions and works on the Sharp PC-7100. This confirms multi-volume mounting and reported operation, not a complete per-volume write-integrity or benchmark run. Exact partition count and sizes were not specified in this report.

Earlier 0.0.3 DOS2X FAT12 single-volume file creation, execution and deletion passed. The earlier MEMX reading was 671 KiB free on a 704 KiB machine (607 KiB normalised to 640 KiB, including MEMX overhead); not remeasured for 0.0.4.

Pending: DOS 6.22 multi-volume FAT16, extended partitions specifically, cold starts, multi-volume formatter, larger capacities and sustained integrity. Swap remains single-volume only under DOS 6.22.

Rebuilt DOS 6 driver, CFUTIL and DOS2 driver are byte-for-byte identical to the original 0.0.4 binary package. No code changes for this publication.
