# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

    .option norvc
    .section .text
    .global _start
# x31 reports results and accrued flags to the core-level scoreboard.
_start:
    li      x5, 0x2000
    csrs    mstatus, x5
    li      x6, 0x3f800000
    fmv.w.x f0, x6            # 1.0
    li      x6, 0x33800000
    fmv.w.x f1, x6            # half an ulp at 1.0
    li      x6, 0x7f7fffff
    fmv.w.x f2, x6            # largest finite
    li      x6, 0x7f800000
    fmv.w.x f3, x6            # infinity
    csrwi   frm, 3             # dynamic round-up
    csrw    sstatus, x5        # mark Initial before arithmetic
    fadd.s  f4, f0, f1, dyn
    fadd.s  f5, f0, f1, rne
    fsub.s  f6, f4, f5, rne   # simultaneous W/M dependencies
    fsw     f6, 0(zero)        # 2^-23
    flw     f7, 0(zero)
    fadd.s  f8, f7, f0, rne
    fmv.x.w x31, f8            # 0x3f800001
    csrr    x31, fcsr          # RUP and NX
    csrr    x31, mstatus       # Dirty and SD
    fadd.s  f9, f2, f2, rtz
    fsub.s  f10, f3, f3, rne
    csrrw   x31, fflags, zero  # NV | OF | NX, then clear
    csrr    x31, fflags
    fmv.x.w x31, f9            # saturated
    fmv.x.w x31, f10           # canonical NaN

    csrwi   frm, 2
    fsub.s  f0, f0, f0, dyn
    fmv.x.w x31, f0            # negative zero
    fadd.s  f11, f2, f1, rne
    fadd.s  f11, f1, f1, rne
    fsub.s  f12, f11, f1, rne # wait for youngest writer
    fmv.x.w x31, f12
    fadd.s  f13, f1, f1, rne
    csrw    sstatus, zero      # must wait for f13
    csrr    x31, sstatus       # Off
    csrs    mstatus, x5
    fadd.s  f14, f13, f13, rne
    fmv.x.w x31, f14           # retained across disable
    j       .
