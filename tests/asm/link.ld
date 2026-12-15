/* SPDX-License-Identifier: BSD-3-Clause */
ENTRY(_boot)
MEMORY {
    IMEM (rx) : ORIGIN = 0, LENGTH = 2K
    BOOT (rx) : ORIGIN = 0x800, LENGTH = 16
    DMEM (rw) : ORIGIN = 0x10000000, LENGTH = 256
}
PHDRS {
    text PT_LOAD FLAGS(5);
    boot PT_LOAD FLAGS(5);
    data PT_LOAD FLAGS(6);
}
SECTIONS {
    .text : { *(.text*) *(.rodata*) } > IMEM :text
    .boot : { KEEP(*(.boot)) } > BOOT :boot
    .data : { KEEP(*(.host)) *(.data*) *(.sdata*) } > DMEM :data
    .bss (NOLOAD) : { *(.bss*) *(.sbss*) *(COMMON) } > DMEM :data
    _stack_top = ORIGIN(DMEM) + LENGTH(DMEM);
    ASSERT(DEFINED(_start), "Test must export _start")
}
