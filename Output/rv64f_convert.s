# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

    .option norvc
    .section .text
    .global _start
# x31 reports results to the RV64F bench.
_start:
    li        x5, 0x2000
    csrs      mstatus, x5
    li        x6, -1
    lui       x7, 0x3fc00
    fmv.w.x   f0, x7            # 1.5
    csrwi     frm, 2            # dynamic round down

    # Eight independent conversions. x6 and f6 have different tags.
    fcvt.s.w  f6, x6, rne       # -1
    fcvt.w.s  x31, f0, dyn      # 1
    fcvt.s.wu f7, x6, rne       # 2^32
    fcvt.wu.s x31, f0, rne      # 2
    fcvt.s.l  f8, x6, rne       # -1
    fcvt.l.s  x31, f0, rtz      # 1
    fcvt.s.lu f9, x6, dyn       # largest float less than 2^64
    fcvt.lu.s x31, f0, rmm      # 2
    fmv.x.w   x31, f6
    fmv.x.w   x31, f7
    fmv.x.w   x31, f8
    fmv.x.w   x31, f9
    csrrw     x31, fflags, zero # NX

    li        x7, 0x4000
    csrw      sstatus, x7       # Clean
    fcvt.lu.s x31, f9, rne      # exact unsigned 64-bit result
    csrr      x31, mstatus      # still Clean
    fcvt.w.s  zero, f0, rne     # NX even with rd=x0
    csrr      x31, mstatus      # Dirty
    fcvt.wu.s x31, f7, rne      # 2^32 clips, sign-extend WU
    csrrw     x31, fflags, zero # NX | NV

    li        x6, 1
    slli      x6, x6, 63
    fcvt.s.l  f0, x6, rne       # -2^63
    fcvt.l.s  x8, f0, rne
    fcvt.s.lu f1, x8, rne       # +2^63
    fcvt.l.s  x31, f1, rne      # clips to INT64_MAX
    csrrw     x31, fflags, zero # NV

    li        x6, 7
    sw        x6, 0(zero)
    lw        x6, 0(zero)
    fcvt.s.w  f2, x6, rne
    fadd.s    f3, f2, f2, rne
    fcvt.w.s  x8, f3, rne
    addi      x31, x8, 1        # 15
    fsw       f3, 4(zero)
    flw       f4, 4(zero)
    fcvt.w.s  x31, f4, rne      # 14
    csrr      x31, fflags

    # Interrupt the second conversion. The older result must drain first.
    li        x6, 0x100
    csrw      mtvec, x6
    csrsi     mie, 8
    csrsi     mstatus, 8
    fcvt.l.s  x31, f0, rne      # INT64_MIN
    fcvt.w.s  x31, f1, rne      # INT32_MAX and NV only after retry
    csrr      x31, fflags
    j         .
    .org      0x100
    mret
