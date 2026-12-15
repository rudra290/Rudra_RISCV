# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

    .option norvc
    .section .text
    .global _start
_start:
    addi    s4, sp, -128
    li      x5, -16
    csrrw   x5, mscratch, x5    # Overlapping rd/rs1. x5 gets reset value.
    sd      x5, 0(s4)
    li      x6, 3
    csrrs   x5, mscratch, x6
    addi    x5, x5, 1
    sd      x5, 8(s4)          # -15 from the bypassed old CSR value.
    csrrci  x7, mscratch, 1
    sd      x7, 16(s4)         # -13
    csrrsi  x8, mscratch, 31
    sd      x8, 24(s4)         # -14
    csrrc   x9, mscratch, x6
    sd      x9, 32(s4)         # -1
    csrrwi  x10, mscratch, 0
    sd      x10, 40(s4)        # -4
    csrr    x11, mscratch
    bne     x11, x0, test_fail
    ld      x5, 8(s4)
    csrw    sscratch, x5
    csrr    x5, sscratch
    sd      x5, 48(s4)         # Load -> CSR -> CSR -> store.
    beq     x5, x5, taken
    csrw    mhartid, x0        # Wrong path.
taken:
    la      x6, target
    jalr    x0, x6, 0
    csrw    mscratch, x5       # Wrong path.
target:
    csrr    x5, mscratch
    bne     x5, x0, test_fail
    csrrsi  x7, mhartid, 0
    sd      x7, 56(s4)
    csrrci  x7, mhartid, 0
    sd      x7, 64(s4)
    j test_pass
