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
setup:
    li      t0, 0x15d             # Delegate misalignment, illegal, breakpoint and U ECALL.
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
    li      t0, 0x2800            # Return to S with MIE cleared and FS Initial.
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
    li      t0, 0x2000
    csrw    sstatus, t0           # Clear SPP and SPIE, preserving FS Initial.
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
    flw     ft0, 2(zero)          # Delegated misaligned load and store.
    fsw     ft0, 6(zero)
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

    # Alternate entry for the same program with vectored trap delivery.
    .org 0x200
vectored_start:
    la      t0, m_vectors+1
    csrw    mtvec, t0
    la      t0, s_vectors+1
    csrw    stvec, t0
    j       setup

    # Bases near a carry boundary distinguish addition from bitwise OR.
    .org 0x2fc
m_vectors:
    j       m_handler             # Synchronous exception
    .org 0x2fc + 4*3
    j       m_handler             # MSI
    .org 0x2fc + 4*7
    j       m_handler             # MTI
    .org 0x2fc + 4*11
    j       m_handler             # MEI
    .org 0x33c
s_vectors:
    j       s_handler             # Synchronous exception
    j       s_handler             # SSI
    .org 0x33c + 4*5
    j       s_handler             # STI
    .org 0x33c + 4*9
    j       s_handler             # SEI
