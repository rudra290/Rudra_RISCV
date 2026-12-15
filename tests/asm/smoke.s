# SPDX-License-Identifier: BSD-3-Clause
    .option norvc
    .text
    .globl _start
_start:
    la a0, input
    ld t0, 0(a0)
    addi t1, t0, -1
    li t2, 4
1:  add t1, t1, t2
    addi t2, t2, -1
    bnez t2, 1b
    la a1, buffer
    ld t3, 0(a1)
    bnez t3, test_fail
    sb t1, 1(a1)
    sh t1, 2(a1)
    sw t1, 4(a1)
    lb a2, 1(a1)
    lhu a3, 2(a1)
    lw a4, 4(a1)
    sd t1, -8(sp)
    ld a5, -8(sp)
    bne a5, t1, test_fail
    j test_pass

    .data
    .balign 8
input: .dword 0x81234567abcdef77
    .bss
    .balign 8
buffer: .space 8
