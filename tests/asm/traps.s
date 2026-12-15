# SPDX-License-Identifier: BSD-3-Clause
    .option norvc
    .text
    .globl _start
_start:
    la t0, handler
    csrw mtvec, t0
    li a0, 0
    sd zero, -8(sp)
    ld t1, -7(sp)
    sd zero, -6(sp)
    csrw mhartid, t0
    ecall
    li t0, 4
    bne t0, a0, test_fail
    j test_pass
    .balign 4
handler:
    csrr t2, mcause
    csrr t3, mtval
    csrr t4, mepc
    addi t4, t4, 4
    csrw mepc, t4
    addi a0, a0, 1
    mret
