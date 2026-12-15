# SPDX-License-Identifier: BSD-3-Clause
    .option norvc
    .text
    .globl _start
_start:
    la t0, machine
    csrw mtvec, t0
    la t0, supervisor
    csrw stvec, t0
    li t0, 0x100
    csrw medeleg, t0
    li t0, 0x800
    csrw mstatus, t0
    la t0, enter_s
    csrw mepc, t0
    mret
enter_s:
    la t0, enter_u
    csrw sepc, t0
    sret
enter_u:
    li a0, 0
    ecall
    j test_fail
supervisor:
    csrr a0, scause
    li t0, 8
    bne a0, t0, test_fail
    csrr a1, sepc
    ecall
    j test_fail
machine:
    csrr a2, mcause
    li t0, 9
    bne a2, t0, test_fail
    csrr a3, mepc
    j test_pass
