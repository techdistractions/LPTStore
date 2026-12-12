AS = as
LD = ld
all: LPTSTORE.SYS CFTEST.COM CFPROBE.COM CFBENCH.COM
lptstore.o: lptstore.s engine.inc
	$(AS) --32 -o $@ $<
cftest.o: cftest.s
	$(AS) --32 -o $@ $<
LPTSTORE.SYS: lptstore.o
	$(LD) -m elf_i386 -Ttext 0 --oformat binary -o $@ $<
CFTEST.COM: cftest.o
	$(LD) -m elf_i386 -Ttext 0x100 --oformat binary -o $@ $<
clean:
	rm -f cfctl.o CFCTL.COM lptstore.o cftest.o cfprobe.o cfbench.o LPTSTORE.SYS CFTEST.COM CFPROBE.COM CFBENCH.COM

cfprobe.o: lptstore.s engine.inc
	$(AS) --32 --defsym PROBE=1 -o $@ $<
CFPROBE.COM: cfprobe.o
	$(LD) -m elf_i386 -Ttext 0x100 --oformat binary -o $@ $<

cfbench.o: cfbench.s
	$(AS) --32 -o $@ $<
CFBENCH.COM: cfbench.o
	$(LD) -m elf_i386 -Ttext 0x100 --oformat binary -o $@ $<

all: CFCTL.COM
cfctl.o: cfctl.s
	$(AS) --32 -o $@ $<
CFCTL.COM: cfctl.o
	$(LD) -m elf_i386 -Ttext 0x100 --oformat binary -o $@ $<
