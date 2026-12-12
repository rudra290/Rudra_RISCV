# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

    .option norvc
    .section .text
    .global _start
# Each x31 write reports one result to tb_rv64f, in program order.
_start:
    li      x5, 0x2000
    csrs    mstatus, x5        # Off -> Initial
    csrr    x31, fcsr          # no enable delay slot
    csrr    x31, sstatus       # read-only access keeps Initial
    li      x6, -1
    csrw    fcsr, x6
    csrr    x31, fcsr          # reserved bits read zero
    csrwi   frm, 3
    csrci   fflags, 5
    csrr    x31, fcsr          # 0x7a
    csrr    x31, frm
    csrr    x31, fflags
    csrr    x31, mstatus       # Dirty + SD
    li      x7, 0x4000
    csrw    sstatus, x7        # Clean
    csrr    x31, mstatus

    li      x8, 0xffffffffff800123  # signaling NaN payload
    fmv.w.x f0, x8
    fmv.x.w x31, f0            # f0 is writable, sign-extend bit 31
    csrr    x31, sstatus       # register write set Dirty
    li      x9, 36
    fsw     f0, -4(x9)
    flw     f9, -4(x9)
    fsw     f9, 4(x9)          # load-use on f9, unrelated base x9
    flw     f0, 4(x9)
    fmv.x.w x31, f0            # load-use on f0
    flw     f9, 4(x9)
    addi    x31, x9, 1         # no false x9 hazard

    fmv.w.x f1, zero
    fsgnj.s f2, f0, f1         # positive payload
    fsgnjn.s f3, f2, f1        # negative payload
    fsgnjx.s f4, f2, f3        # simultaneous W and M bypass
    fmv.x.w x31, f4
    fmv.x.w x31, f2
    fmv.x.w x31, f3
    csrr    x31, fcsr          # bit operations leave flags unchanged

    li      x10, 0x6000
    csrc    mstatus, x10
    csrr    x31, sstatus       # Off, SD cleared
    csrs    sstatus, x7
    fmv.x.w x31, f0            # toggling FS preserves state
    csrr    x31, fcsr
    csrr    x31, mstatus       # reads keep Clean
    la      x11, user
    csrw    mepc, x11
    mret                       # reset MPP was U
user:
    csrwi   fflags, 1
    csrr    x31, fcsr
    fmv.x.w x31, f0
    j       .
