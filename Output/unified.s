# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause
    .option norvc
    .section .boot, "ax"
    lui sp, %hi(_stack_top)
    addi sp, sp, %lo(_stack_top)
    jalr zero, 0(zero)
    nop

    .text
    .globl _start
_start:
    ld t0, %lo(constant)(zero)  # Data master reads the instruction ROM.
    sd t0, -8(sp)
    ld t1, -8(sp)
    addi t2, sp, -256
    addi t1, t1, 1
    sd t1, 8(t2)
stop:
    j stop
    nop
    .balign 8
constant:
    .dword 41
