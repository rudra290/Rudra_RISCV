# SPDX-License-Identifier: BSD-3-Clause
# Report each result through x31. Start at PC zero after the normal boot.
    .option norvc
    .text
    .globl _start
_start:
    li t0, 0x2000
    csrs mstatus, t0
    li t0, 1
    fcvt.d.w f0, t0
    fadd.d f1, f0, f0
    li s0, 64
    fsd f1, -8(s0)
    fld f2, -8(s0)
    fmadd.d f3, f1, f1, f2     # load-use hazard on rs3
    fcvt.l.d x31, f3           # 6
    fcvt.d.l f4, x31
    fdiv.d f5, f4, f1
    fmul.d f6, f5, f5
    fsqrt.d f7, f6
    fmv.x.d x31, f7            # 3.0
    feq.d x31, f5, f7          # 1

    fcvt.s.d f8, f7
    fmv.x.d x31, f8            # boxed 3.0f
    fcvt.d.s f9, f8
    fmv.x.d x31, f9            # 3.0
    li t0, 0x7f800001
    fmv.d.x f10, t0            # malformed box with low-word sNaN
    fcvt.d.s f11, f10
    fmv.x.d x31, f11           # canonical quiet NaN
    frflags x31                # no invalid exception
    fmv.x.w x31, f10           # raw low word
    fsw f10, 8(s0)
    flw f12, 8(s0)
    fmv.x.d x31, f12           # valid box, payload unchanged
    fclass.s x31, f12          # signaling NaN

    li t0, 0x7ff0000000000042
    fmv.d.x f13, t0
    fsgnjn.d f14, f13, f13
    fmv.x.d x31, f14           # negative signaling NaN
    fclass.d x31, f14
    fmin.d f15, f0, f14
    fmv.x.d x31, f15           # 1.0
    feq.d zero, f13, f0
    frflags x31                # NV
    fmv.d.x f16, zero
    fdiv.d f17, f0, f16
    frflags x31                # NV | DZ
    fsflags zero, zero
    fsrmi zero, 3
    li t0, 0x3ca0000000000000  # half a double ulp at 1
    fmv.d.x f18, t0
    fadd.d f19, f0, f18, dyn
    fmv.x.d x31, f19           # 1 + 2^-52
    frcsr x31                  # RUP | NX

    .option rvc
    c.fsd f9, 16(s0)
    c.fld f8, 16(s0)
    c.fsdsp f8, 24(sp)
    c.fldsp f0, 24(sp)
    .option norvc
    fmv.x.d x31, f0            # 3.0
stop:
    j stop
