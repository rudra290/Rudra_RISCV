# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

    .option norvc
    .section .text
    .global _start
_start:
    la      t0, m_handler
    csrw    mtvec, t0
    la      t0, s_handler
    csrw    stvec, t0
    li      t0, 0x10c             # Delegate illegal, breakpoint and U ECALL.
    csrw    medeleg, t0
    li      t0, 0x222
    csrw    mideleg, t0
    li      t0, 0xaaa
    csrw    mie, t0
    csrsi   mip, 2                # Set SSIP while the bench holds external levels high.
    ecall                         # Global M interrupts still disabled.
    ebreak                        # M-origin traps always enter M.
    .org 0x40
    csrsi   mstatus, 8            # Next PC must be retried after MEI, MSI, MTI.
m_resume:
    li      t0, 0x800             # Return to S with MIE cleared.
    csrw    mstatus, t0
    la      t0, s_start
    csrw    mepc, t0
    mret
    j       fail
    .org 0x80
s_start:
    wfi                           # Legal in S even with SIE clear.
    sfence.vma
    csrsi   sstatus, 2
s_resume:
    ecall                         # SEI, SSI and STI must all precede this ECALL.
    csrr    zero, mstatus         # Horizontal illegal-instruction trap.
    wfi                           # Legal with no pending source. Must resume.
    la      t0, u_start
    csrw    sepc, t0
    csrw    sstatus, zero         # Return to U with SIE clear.
    sret
    j       fail
    .org 0xc0
u_start:
    addi    t2, zero, 7
    sw      t2, 0(zero)           # Bench asserts MTI here. Retry exactly once.
    wfi
    sfence.vma
    mret
    sret
    csrr    zero, sstatus
    .word   0x102000f3            # SRET with a nonzero rd is reserved.
    ecall
    ebreak
    sw      t2, 4(zero)           # End signature.
    j       .
fail:
    sw      zero, 8(zero)
    j       .

    .org 0x140
m_handler:
    csrr    t3, mcause
    blt     t3, zero, m_return    # Interrupts retry xepc. Exceptions skip it.
    csrr    t4, mepc
    addi    t4, t4, 4
    csrw    mepc, t4
m_return:
    mret
    .org 0x180
s_handler:
    csrr    t3, scause
    blt     t3, zero, s_irq
    csrr    t4, sepc
    addi    t4, t4, 4
    csrw    sepc, t4
    sret
s_irq:
    slli    t4, t3, 1
    addi    t4, t4, -2
    bnez    t4, s_return
    csrci   sip, 2                # Acknowledge supervisor software interrupt.
s_return:
    sret
