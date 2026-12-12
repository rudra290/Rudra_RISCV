# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

    .option norvc
    .section .text
    .global _start
# x31 reports each observed value or flag word to the core scoreboard.
_start:
    li       x5, 0x2000
    csrs     mstatus, x5
    li       x6, 0x40000000
    fmv.w.x  f1, x6             # 2
    li       x6, 0x40400000
    fmv.w.x  f2, x6             # 3
    li       x6, 0x3f800000
    fmv.w.x  f0, x6             # 1, forwarded as rs3
    fmadd.s  f3, f1, f2, f0, rne
    fmsub.s  f4, f1, f2, f0, rne
    fnmsub.s f5, f1, f2, f0, rne
    fnmadd.s f6, f1, f2, f0, rne
    fmv.x.w  x31, f3            # 7
    fmv.x.w  x31, f4            # 5
    fmv.x.w  x31, f5            # -5
    fmv.x.w  x31, f6            # -7
    fsw      f3, 0(zero)
    flw      f0, 0(zero)
    fmadd.s  f7, f1, f2, f0, rne # load-use on rs3 only
    fmv.x.w  x31, f7            # 13
    fmul.s   f8, f1, f2, rne
    fmsub.s  f9, f1, f2, f8, rne # pending product as rs3
    fmv.x.w  x31, f9            # 0
    fmul.s   f10, f2, f2, rne
    fmul.s   f11, f1, f1, rne
    fsub.s   f12, f2, f1, rne
    fmadd.s  f13, f10, f11, f12, rne # operands arrive on three different cycles
    fmv.x.w  x31, f13           # 37

    li       x6, 0x3f800001
    fmv.w.x  f14, x6            # 1 + 2^-23
    li       x6, 0x3f7ffffe
    fmv.w.x  f15, x6            # 1 - 2^-23
    li       x6, 0x3f800000
    fmv.w.x  f16, x6
    fmsub.s  f17, f14, f15, f16, rne
    fmv.x.w  x31, f17           # -2^-46, exact
    csrr     x31, fflags
    fmul.s   f17, f14, f15, rne
    fsub.s   f17, f17, f16, rne
    fmv.x.w  x31, f17           # separate rounding loses the residual
    csrrw    x31, fflags, zero  # NX

    li       x6, 1
    fmv.w.x  f18, x6            # minimum positive subnormal
    li       x6, 0x3f000000
    fmv.w.x  f19, x6            # 0.5
    csrwi    frm, 3             # round toward positive infinity
    fmul.s   f20, f18, f19, dyn
    fmv.x.w  x31, f20           # 1 in units of 2^-149
    csrrw    x31, fflags, zero  # UF | NX
    fmadd.s  f21, f18, f19, f18, dyn
    fmv.x.w  x31, f21           # 2 in units of 2^-149
    csrrw    x31, fflags, zero  # UF | NX

    fmv.w.x  f22, zero
    li       x6, 0x7f800000
    fmv.w.x  f23, x6
    li       x6, 0x7fc00000
    fmv.w.x  f31, x6
    fmadd.s  f24, f22, f23, f31, rne
    fmv.x.w  x31, f24           # canonical NaN
    csrr     x31, fflags        # NV despite quiet NaN addend
    j        .
