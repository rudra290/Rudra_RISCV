/* SPDX-License-Identifier: BSD-3-Clause */
ENTRY(_start)
MEMORY {
    IMEM (rx) : ORIGIN = 0, LENGTH = 2K
    DMEM (rwx) : ORIGIN = 0x10000000, LENGTH = 256
    BOOT (rx) : ORIGIN = 0x800, LENGTH = 16
}
SECTIONS {
    .text : { *(.text*) *(.rodata*) } > IMEM
    .boot : { *(.boot) } > BOOT
    .data : { *(.data*) *(.sdata*) } > DMEM
    .bss (NOLOAD) : { *(.bss*) *(.sbss*) *(COMMON) } > DMEM
    _stack_top = ORIGIN(DMEM) + LENGTH(DMEM);
}
