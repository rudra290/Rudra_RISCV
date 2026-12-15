# SPDX-License-Identifier: BSD-3-Clause
    .option norvc
    .section .boot, "ax"
    .globl _boot
_boot:
    lui sp, %hi(_stack_top)
    addi sp, sp, %lo(_stack_top)
    j _start
    nop

    .section .host, "aw"
    .balign 8
    .globl tohost, fromhost
tohost:   .dword 0
fromhost: .dword 0

    .text
    .globl test_pass, test_fail
test_fail:
    li t6, 3
    j finish
test_pass:
    li t6, 1
finish:
    la t5, tohost
    sd t6, 0(t5)
1:  j 1b
