# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

    .option norvc
    .section .text
    .global _start
# x31 reports results and flags. The bench interrupts the first divide and
# square root in execute and checks that each retry writes back only once.
_start:
    li       x5, 0x2000
    csrs     mstatus, x5
    li       x6, 0x180
    csrw     mtvec, x6
    csrsi    mie, 8
    csrsi    mstatus, 8
    li       x7, 0x4000
    li       x6, 0x3f800000
    fmv.w.x  f0, x6             # 1
    li       x6, 0x40400000
    fmv.w.x  f1, x6             # 3
    li       x6, 0x40000000
    fmv.w.x  f2, x6             # 2
    csrwi    frm, 3             # dynamic round up
    csrw     sstatus, x7        # Clean
    fdiv.s   f3, f0, f1, dyn
    fmul.s   f4, f3, f1, rne    # immediate dependent arithmetic
    fmv.x.w  x31, f3
    fmv.x.w  x31, f4
    csrrw    x31, fflags, zero
    csrw     sstatus, x7
    fsqrt.s  f5, f2, dyn
    fmv.x.w  x31, f5
    csrrw    x31, fflags, zero

    # A pending add must drain. Divide and square root then use its results.
    fadd.s   f6, f2, f2, rne
    fdiv.s   f7, f6, f0, rne
    fsqrt.s  f7, f7, rne
    fcvt.w.s x31, f7, rne
    fsw      f7, 0(zero)
    flw      f8, 0(zero)
    fdiv.s   f0, f0, f8, rne    # load-use, writable f0
    fmv.x.w  x31, f0
    csrr     x31, fflags

    fmv.w.x  f9, zero
    fdiv.s   f10, f0, f9, rne   # finite / zero
    fmv.x.w  x31, f10
    csrrw    x31, fflags, zero  # DZ
    fdiv.s   f11, f10, f9, rne  # infinity / zero raises no flags
    csrr     x31, fflags
    fdiv.s   f11, f9, f9, rne   # zero / zero
    fmv.x.w  x31, f11
    fsqrt.s  f12, f11, rne      # quiet NaN, preserve NV
    csrrw    x31, fflags, zero
    fsgnjn.s f13, f9, f9
    fsqrt.s  f13, f13, rne      # preserve negative zero
    fmv.x.w  x31, f13
    fsgnjn.s f14, f0, f0
    fsqrt.s  f14, f14, rne      # negative finite
    fmv.x.w  x31, f14
    csrrw    x31, fflags, zero

    li       x6, 1
    fmv.w.x  f15, x6            # least positive subnormal
    fdiv.s   f16, f15, f2, rne  # halfway to zero
    fmv.x.w  x31, f16
    fdiv.s   f17, f2, f15, rtz  # overflow to max finite
    fmv.x.w  x31, f17
    csrrw    x31, fflags, zero  # OF | UF | NX
    fsqrt.s  f18, f15, rne
    li       x5, 0x6000
    csrc     mstatus, x5        # drain before disabling
    csrr     x31, sstatus
    csrs     mstatus, x5
    fmv.x.w  x31, f18
    csrr     x31, fcsr
    j        .
    .org     0x180
    mret
