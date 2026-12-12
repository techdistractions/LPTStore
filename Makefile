AS = as
LD = ld
all: LPTSTORE.SYS CFUTIL.COM
lptstore.o: lptstore.s engine.inc
	$(AS) --32 -o $@ $<
probe.o: lptstore.s engine.inc format.inc
	$(AS) --32 --defsym PROBE=1 -o $@ $<
%.o: %.s
	$(AS) --32 -o $@ $<
LPTSTORE.SYS: lptstore.o
	$(LD) -m elf_i386 -Ttext 0 --oformat binary -o $@ $<
CFUTIL.COM: cfutil.o cfctl.o cfbench.o cftest.o probe.o
	$(LD) -m elf_i386 -Ttext 0x100 --oformat binary -o $@ $^
clean:
	rm -f *.o LPTSTORE.SYS CFUTIL.COM
