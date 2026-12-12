# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

    .option norvc
    .section .text
    .global _start
# Each write to x31 is checked in rv64f_checks.sv.
_start:
    li      x5, 0x2000
    csrs    mstatus, x5
    lui     x6, 0x80000
    fmv.w.x f0, x6             # -0
    fmv.w.x f1, zero           # +0
    fmin.s  f2, f1, f0
    fmv.x.w x31, f2
    fmax.s  f2, f0, f1
    fclass.s x31, f2
    feq.s   x31, f0, f1
    flt.s   x31, f0, f1
    fle.s   x31, f1, f0

    lui     x6, 0xbf800
    fmv.w.x f3, x6             # -1
    fsw     f3, 0(zero)
    flw     f4, 0(zero)
    fmin.s  f0, f1, f4         # dependent load, write f0
    flt.s   x7, f0, f1
    addi    x31, x7, 40        # forwarded integer result
    fadd.s  f5, f0, f3, rne    # -2
    flt.s   x31, f5, f3        # wait for arithmetic
    fmax.s  f6, f5, f3
    feq.s   x31, f6, f3

    lui     x6, 0x7fc00
    fmv.w.x f7, x6             # quiet NaN
    lui     x6, 0x7f800
    addi    x6, x6, 1
    fmv.w.x f8, x6             # signaling NaN
    csrwi   fflags, 1          # preserve NX
    csrwi   frm, 7             # none of these instructions uses rounding
    li      x7, 0x4000
    csrw    sstatus, x7        # Clean
    fclass.s x31, f8
    feq.s   x31, f7, f0        # quiet comparison
    csrr    x31, fcsr
    csrr    x31, mstatus       # still Clean
    flt.s   zero, f7, f0       # accrue NV even with rd=x0
    csrr    x31, mstatus       # Dirty
    csrrw   x31, fflags, zero
    feq.s   x31, f8, f8
    csrrw   x31, fflags, zero
    fle.s   x31, f1, f7
    csrrw   x31, fflags, zero
    fmin.s  f9, f8, f3         # return -1, raise NV
    fmv.x.w x31, f9
    csrrw   x31, fflags, zero
    fmax.s  f9, f7, f7         # canonical quiet NaN
    fmv.x.w x31, f9
    csrr    x31, fcsr

    # The bench holds a software interrupt pending until FLT is interrupted.
    csrw    sstatus, x7        # Clean, fflags already clear
    li      x6, 0x100
    csrw    mtvec, x6
    csrsi   mie, 8
    csrsi   mstatus, 8
    flt.s   x31, f7, f0        # accrue NV only on retry
    csrr    x31, fflags
    j       .
    .org    0x100
    mret
