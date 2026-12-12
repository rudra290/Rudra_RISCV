# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

# RV64C integer execution and halfword fetch, running from address zero.
.text
.option norelax
.option rvc
.globl _start
_start:
    c.nop
    .option norvc
    addi sp, zero, 128          # 32-bit instruction at PC 2 spans two ROM words.
    la t0, handler
    csrw mtvec, t0
    li s3, 0                    # Trap count
    .option rvc
    c.addi4spn s0, sp, 32
    c.li s1, -9
    c.sw s1, 12(s0)
    c.lw a0, 12(s0)
    bne a0, s1, fail
    c.sd s1, 24(s0)
    c.ld a0, 24(s0)
    bne a0, s1, fail
    c.addi16sp sp, -32
    c.swsp s1, 16(sp)
    c.lwsp a0, 16(sp)
    bne a0, s1, fail
    c.sdsp s1, 40(sp)
    c.ldsp a0, 40(sp)
    bne a0, s1, fail
    li t0, 96
    bne sp, t0, fail
    li t0, 160
    bne s0, t0, fail

    c.lui a0, 1
    c.addi a0, -1
    c.slli a0, 52               # All 12 high bits set
    c.srai a0, 63
    c.srli a0, 60               # 15
    c.andi a0, -3               # 13
    c.li a1, 3
    c.sub a0, a1                # 10
    c.xor a0, a1                # 9
    c.or a0, a1                 # 11
    c.and a0, a1                # 3
    c.addiw a0, -4              # -1
    c.slli a0, 32
    c.subw a0, a1               # -3
    c.addw a0, a1               # 0
    c.bnez a0, fail
    c.mv a0, a1
    c.add a0, a1
    li t0, 6
    bne a0, t0, fail
countdown:
    c.addi a0, -1
    c.bnez a0, countdown
    c.beqz a0, call_setup
    c.j fail
call_setup:
    la t0, subroutine
    c.jalr t0
returned:
    la t0, returned
    bne ra, t0, fail
    c.j exceptions
subroutine:
    c.jr ra

    .balign 4
exceptions:
    c.nop
    c.ebreak                    # Trap PC has bit 1 set.
    .2byte 0x4002               # Reserved C.LWSP x0. Return to PC with bit 1 set.
    li t0, 2
    bne s3, t0, fail
    li t0, 1
    sd t0, 0(zero)
stop:
    c.j stop
fail:
    sd zero, 0(zero)
    c.j stop

    .balign 4
handler:
    csrr t0, mcause
    csrr t1, mtval
    csrr t2, mepc
    bnez s3, illegal
    li t3, 3
    bne t0, t3, fail
    bne t1, t2, fail
    andi t3, t2, 2
    beqz t3, fail
    c.j resume
illegal:
    li t3, 2
    bne t0, t3, fail
    li t3, 0x4002
    bne t1, t3, fail
resume:
    c.addi s3, 1
    c.addi t2, 2
    csrw mepc, t2
    mret
