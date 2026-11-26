OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY {
    ROM (rx) : ORIGIN = 0x00010000, LENGTH = 4K
}

SECTIONS {
    .text : { KEEP(*(.text.boot)) *(.text .text.*) } > ROM
}
