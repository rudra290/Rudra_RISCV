# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

    .option norvc
    .section .text
    .global _start
_start:
    li      x5, -16
    csrrw   x5, mscratch, x5    # Overlapping rd/rs1. x5 gets reset value.
    sd      x5, 0(x0)
    li      x6, 3
    csrrs   x5, mscratch, x6
    addi    x5, x5, 1
    sd      x5, 8(x0)          # -15 from the bypassed old CSR value.
    csrrci  x7, mscratch, 1
    sd      x7, 16(x0)         # -13
    csrrsi  x8, mscratch, 31
    sd      x8, 24(x0)         # -14
    csrrc   x9, mscratch, x6
    sd      x9, 32(x0)         # -1
    csrrwi  x10, mscratch, 0
    sd      x10, 40(x0)        # -4
    csrr    x11, mscratch
    bne     x11, x0, fail
    ld      x5, 8(x0)
    csrw    sscratch, x5
    csrr    x5, sscratch
    sd      x5, 48(x0)         # Load -> CSR -> CSR -> store.
    beq     x5, x5, taken
    csrw    mhartid, x0        # Wrong path.
taken:
    la      x6, target
    jalr    x0, x6, 0
    csrw    mscratch, x5       # Wrong path.
target:
    csrr    x5, mscratch
    bne     x5, x0, fail
    csrrsi  x7, mhartid, 0
    sd      x7, 56(x0)
    csrrci  x7, mhartid, 0
    sd      x7, 64(x0)
    li      x31, 1
    sd      x31, 72(x0)        # End signature.
halt:
    j       halt
fail:
    sd      x0, 72(x0)
    j       halt

    # The bench maps each following segment to reset PC zero independently.
    .org 0x100
fault_order:
    li      x5, 42
    csrwi   mscratch, 7
    addi    x7, x5, 1
    sd      x7, 0(x0)
    csrrw   x7, mhartid, x5    # PC 0x10; older store is in M.
    sd      x0, 8(x0)
    csrwi   mscratch, 31
    j       halt

    .org 0x140
reserved_at_zero:
    .word   0x00004073
    .org 0x150
unknown_at_zero:
    csrr    x7, 0x777
    .org 0x160
zero_register_value:
    addi    x5, x0, 0
    csrrc   x0, mhartid, x5    # Nonzero register number creates write intent.
    .org 0x170
zero_register_number:
    csrw    mhartid, x0       # Swap always writes, even with both operands x0.

    .org 0x180
operand_fields:
    ld      x5, 0(x0)
    csrwi   mscratch, 5       # zimm matches load rd, with no GPR dependency.
    ld      x20, 0(x0)
    csrr    x5, mhartid       # Address bits 24:20 also match load rd.
    sd      x5, 0(x0)
    csrrw   x0, mscratch, x0  # Register form writes zero, suppresses read.
    csrr    x5, mscratch
    sd      x5, 8(x0)
    j       .
