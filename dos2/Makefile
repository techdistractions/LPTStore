AS = as
LD = ld
all: LPTSTORE.SYS
LPTSTORE.SYS: lptstore.s engine.inc
	$(AS) --32 -o lptstore.o lptstore.s
	$(LD) -m elf_i386 -Ttext 0 --oformat binary -o $@ lptstore.o
clean:
	rm -f lptstore.o LPTSTORE.SYS
