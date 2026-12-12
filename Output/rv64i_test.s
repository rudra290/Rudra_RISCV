# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

# Exercise the existing integer instruction subset with XLEN=64.
            .text
            .option norvc
main:       addi    x1, x0, 127        # Register shifts use 127 modulo 64.
            addi    x2, x0, 16
            addi    x3, x0, -3
            addi    x4, x0, 0

            addi    x5, x3, 12
            slli    x6, x2, 59         # x6 = 1 << 63
            slti    x7, x6, -16
            sltiu   x8, x6, -16
            xori    x9, x6, 18
            srli    x10, x6, 63
            srai    x11, x6, 32
            ori     x12, x3, 3
            andi    x13, x3, 3

            add     x14, x6, x1
            sub     x15, x6, x1        # x15 = 0x7fffffffffffff81
            sll     x16, x3, x1        # x16 = 1 << 63
            slt     x17, x6, x1
            sltu    x18, x6, x1
            xor     x19, x6, x3
            srl     x20, x6, x1
            sra     x21, x6, x1
            or      x22, x6, x1
            and     x23, x6, x3

            lui     x24, 0x80000       # x24 = 0xffffffff80000000
            auipc   x25, 0x80000       # x25 = x24 + 0x60

            sb      x3, -63(x25)       # Store 0xfd at x24 + 33.
            sh      x3, -58(x25)       # Store 0xfffd at x24 + 38.
            sw      x15, -56(x25)      # Store 0xffffff81 at x24 + 40.
            lb      x26, 33(x24)
            lh      x27, 38(x24)
            lw      x28, 40(x24)       # Sign-extend bit 31.
            lbu     x29, 33(x24)
            lhu     x30, 38(x24)

            # Branch instructions
            addi    x4,  x0, 0                  #                               84
            addi    x6,  x0, -5                 #                               88
            addi    x7,  x0, 5                  #                               8C
target_1:   addi    x4,  x4, 1                  # x4 = A                        90
            addi    x6,  x6, 1                  # blt t0, t1, target            94
            blt     x6,  x7, target_1           # if t0 < t1 then target        98
            add     x6,  x0, x6                 # x6 = 5                        9C

            addi    x4,  x0, 0                  #                               A0
            addi    x8,  x0, -5                 #                               A4
            addi    x9,  x0, 5                  #                               A8
target_2:   addi    x4,  x4, 1                  # x4 = B                        AC
            addi    x9,  x9, -1                 # bge t0, t1, target            B0
            bge     x9,  x8, target_2           # if t0 >= t1 then target       B4
            add     x9,  x0, x9                 # x9 = -6                       B8

            addi    x4,  x0, 0                  #                               BC
            addi    x10, x16, -3                # 0x7ffffffffffffffd            C0
            addi    x11, x16, 1                 # 0x8000000000000001            C4
target_3:   addi    x4,  x4, 1                  # x4 = 4                        C8
            addi    x10, x10, 1                 #                               CC
            bltu    x10, x11, target_3          #                               D0
            add     x10, x0, x10                # x10 = 0x8000000000000001      D4

            addi    x4,  x0, 0                  #                               D8
            addi    x12, x0, 1                  #                               DC
            addi    x13, x0, 5                  #                               E0
target_4:   addi    x4,  x4, 1                  # x4 = 5                        E4
            addi    x13, x13, -1                #                               E8
            bgeu    x13, x12, target_4          #                               EC
            add     x13, x0, x13                # x13 = 0                       F0

            addi    x4,  x0, 0                  #                               F4
            addi    x14, x0, 5                  #                               F8
            addi    x15, x0, 0                  #                               FC
target_5:   addi    x4,  x4, 1                  # x4 = 5                        100
            addi    x15, x15, 1                 # bne t0, t1, target            104
            bne     x15, x14, target_5          # if t0 != t1 then target       108
            add     x15, x0 , x15               # x15 = 5                       10C

            addi    x4,  x0, 0                  #                               110
            addi    x16, x0, 2                  #                               114
            addi    x17, x0, 3                  #                               118
target_6:   addi    x4,  x4, 1                  # x4 = 2                        11C
            addi    x16, x16, 1                 # x16 = 3                       120
            beq     x16, x17, target_6          # beq t0, t1, target            124
            add     x16, x0, x16                # x16 = 4                       128


            # I-type indirect jump
            jalr    x31, x0, 309                # clear target bit 0, link = 0x130
            addi    x4 , x0, -1                 # shouldn't execute          130
            add     x31, x0, x31                # x31 = 130                     134

            # J-type direct jump
target_7:   jal     x4,  word_cases               # x4 = 13C                      138

            # The privileged bench runs each of these words in an isolated case.
            .option push
            .option arch, +h, +svinval, +smrnmi, +smctr
privileged_encodings:
            sret
            mret
            mnret
            wfi
            sctrclr

            # Translation fences and invalidations: address in x10, ID in x11.
            sfence.vma      x10, x11
            hfence.vvma     x10, x11
            hfence.gvma     x10, x11    # x10 holds the guest physical address >> 2.
            sinval.vma      x10, x11
            sfence.w.inval
            sfence.inval.ir
            hinval.vvma     x10, x11
            hinval.gvma     x10, x11    # Same address convention as hfence.gvma.

            # Guest memory loads and stores: address in x10, data in x12.
            hlv.b           x12, (x10)
            hlv.bu          x12, (x10)
            hlv.h           x12, (x10)
            hlv.hu          x12, (x10)
            hlv.w           x12, (x10)
            hlv.wu          x12, (x10)  # RV64 only
            hlv.d           x12, (x10)  # RV64 only
            hlvx.hu         x12, (x10)
            hlvx.wu         x12, (x10)
            hsv.b           x12, (x10)
            hsv.h           x12, (x10)
            hsv.w           x12, (x10)
            hsv.d           x12, (x10)  # RV64 only

            # RV64I word operations. x24 holds 0xffffffff80000000,
            # x2 holds 16, and x1 holds 127 (word shift count 31).
            .org 0x1b0
word_cases: addw    x5, x24, x24       # Discard the carry out of bit 31.
            addiw   x5, x24, -1
            addiw   x5, x5, 1          # Forward the previous result.
            addw    x5, x24, x2
            subw    x5, x24, x2
            addi    x6, x0, 32
            sllw    x5, x2, x6         # Word shift count 0.
            srlw    x5, x24, x1
            sraw    x5, x24, x1
            slliw   x5, x1, 25
            srliw   x5, x24, 4
            sraiw   x5, x24, 4
            sw      x2, 44(x24)        # High word for LD, low word at +40 is 0xffffff81.
            ld      x5, 40(x24)
            lwu     x5, 40(x24)
            sd      x24, -48(x25)      # Store 0xffffffff80000000 at x24 + 48.
            lwu     x5, 48(x24)
            lwu     x5, 52(x24)
            j       target_7           # Second JAL visit ends the integer bench.

            # Directed tests use the same image on a second CPU. The bench places
            # one word from privileged_encodings at this slot before releasing reset.
            # x5 is the continuation on ordinary completion. Trap returns bypass it.
            .org 0x200
priv_slot:  nop
            jalr    x0, x5, 0

            .org 0x210
priv_start: lw      x7, 0(x0)          # Per-case setup entry supplied by the bench.
            li      x10, 64            # Aligned guest address in the data RAM.
            li      x11, 1             # ASID/VMID for the translation instructions.
            li      x12, -86           # Store data and sentinel for an ignored load.
            lla     x5, priv_report
            lla     x6, priv_slot
            lla     x28, priv_trap
            csrw    mtvec, x28
            lla     x28, test_mnret
            beq     x7, x28, priv_dispatch  # MNRET needs reset NMIE=0.
            j       priv_prepare
priv_dispatch:
            jr      x7

            .org 0x280
test_guest: csrw    vsatp, x0          # Bare VS-stage and G-stage translation.
            csrw    hgatp, x0
            li      x28, 0x100         # SPVP=0 selects VU accesses.
            csrc    hstatus, x28
            jr      x6

            .org 0x2a0
test_mret:  lla     x28, mret_target
            csrw    mepc, x28
            li      x28, 0x31          # MPP=M, MPIE=1, MIE=0.
            slli    x28, x28, 7
            csrci   mstatus, 8
            csrs    mstatus, x28
            jr      x6
mret_target:
            csrr    x12, mstatus
            andi    x12, x12, 0x88     # MIE restored, MPIE set.
            j       priv_report

            .org 0x2e0
test_sret:  lla     x28, sret_target
            csrw    sepc, x28
            li      x28, 0x120         # SPP=S, SPIE=1, SIE=0.
            csrci   mstatus, 2
            csrs    mstatus, x28
            csrw    satp, x0
            jr      x6
sret_target:
            csrr    x12, sstatus
            andi    x12, x12, 0x122    # SPP cleared, SIE restored, SPIE set.
            j       priv_report

            .org 0x320
test_mnret: lla     x28, mnret_target
            csrw    mnepc, x28
            li      x28, 3
            slli    x28, x28, 11        # MNPP=M. NMIE is clear after reset.
            csrw    mnstatus, x28
            jr      x6
mnret_target:
            csrr    x12, mnstatus
            andi    x12, x12, 8        # MNRET re-enables resumable NMIs.
            j       priv_report

            .org 0x360
test_wfi:   csrci   mstatus, 8         # Globally disabled, individually enabled SSIP.
            csrsi   mie, 2
            csrsi   mip, 2
            lla     x5, wfi_resumed
            jr      x6
wfi_resumed:
            li      x28, 0
            li      x29, 0
            csrr    x28, mie
            csrr    x29, mip
            and     x12, x28, x29
            andi    x12, x12, 2
            j       priv_report

            .org 0x3a0
test_ctr:   csrw    mctrctl, x0        # Keep jumps from creating fresh records.
            li      x28, 0x200         # Logical record 0.
            csrw    siselect, x28
            li      x29, 0x41          # Source PC 0x40, valid bit set.
            csrw    sireg, x29
            li      x30, 0
            csrr    x30, sireg         # Prove there was a record to clear.
            lla     x5, ctr_cleared
            jr      x6
ctr_cleared:
            bne     x29, x30, priv_bad
            li      x12, -1
            csrr    x12, sireg
            j       priv_report

            .org 0x400
test_fence_m:
            jr      x6                 # Legal in M with translation disabled.

            .org 0x410
test_fence_u:
            csrw    satp, x0
            csrw    medeleg, x0
            csrw    mepc, x6
            li      x28, 3
            slli    x28, x28, 11
            csrc    mstatus, x28       # MPP=U, return directly to the test slot.
            mret
            jr      x6                 # Also exercise the word if MRET is ignored.

            .org 0x480
priv_trap:  csrr    x28, mepc
            bne     x28, x6, priv_bad  # Reject a trap in the setup code.
            csrr    x28, mstatus
            srli    x28, x28, 11
            andi    x28, x28, 3
            bnez    x28, priv_bad      # Exception must originate in U-mode.
            csrr    x12, mcause
            li      x29, 2
            bne     x12, x29, priv_bad
            ori     x12, x12, 0x400    # Tag the verified illegal-instruction trap.
            j       priv_report
priv_bad:   li      x12, -1
            j       priv_report

            .org 0x4c0
priv_report:
            addi    x31, x12, 0        # Bench samples the architectural write to x31.
priv_halt:  j       priv_halt

            # Set up optional platform state before executing lower-privilege code.
            # On cores without these CSRs, skip just the illegal CSR access.
priv_prepare:
            lla     x28, optional_csr_trap
            csrw    mtvec, x28
            li      x28, 1
            slli    x28, x28, 42       # Clear MDT on implementations with Smdbltrp.
            csrc    mstatus, x28
            csrsi   mnstatus, 8        # Direct synchronous exceptions to mtvec.
            li      x28, -1
            csrw    pmpaddr0, x28      # NAPOT covering the test ROM and RAM.
            li      x28, 0x1f
            csrw    pmpcfg0, x28
            lla     x28, priv_trap
            csrw    mtvec, x28
            j       priv_dispatch

optional_csr_trap:
            csrr    x29, mcause
            li      x30, 2
            bne     x29, x30, priv_bad
            csrr    x29, mepc
            addi    x29, x29, 4
            csrw    mepc, x29
            mret
            .option pop

            # Encoding samples for Docs/RVA22_Cheat_Sheet.md. The running benches
            # finish above. The RV64I program at main supplies the first 37 forms.
            .option push
            .option arch, rv64imafd_zicsr
            .option norelax
            .option nopic
card_rv64i:
            addw            a0, a1, a2
            subw            a0, a1, a2
            sllw            a0, a1, a2
            srlw            a0, a1, a2
            sraw            a0, a1, a2
            addiw           a0, a1, -13
            slliw           a0, a1, 31
            srliw           a0, a1, 31
            sraiw           a0, a1, 31
            ld              a0, 8(a1)
            lwu             a0, 8(a1)
            sd              a2, 8(a1)
            ecall
            ebreak
            fence           rw, w

            # M extension
card_m:
            mul             a0, a1, a2
            mulh            a0, a1, a2
            mulhsu          a0, a1, a2
            mulhu           a0, a1, a2
            div             a0, a1, a2
            divu            a0, a1, a2
            rem             a0, a1, a2
            remu            a0, a1, a2
            mulw            a0, a1, a2
            divw            a0, a1, a2
            divuw           a0, a1, a2
            remw            a0, a1, a2
            remuw           a0, a1, a2

            # A extension, word and doubleword widths
card_a:
            lr.w            a0, (a1)
            lr.d            a0, (a1)
            sc.w            a0, a2, (a1)
            sc.d            a0, a2, (a1)
            amoswap.w       a0, a2, (a1)
            amoswap.d       a0, a2, (a1)
            amoadd.w        a0, a2, (a1)
            amoadd.d        a0, a2, (a1)
            amoand.w        a0, a2, (a1)
            amoand.d        a0, a2, (a1)
            amoor.w         a0, a2, (a1)
            amoor.d         a0, a2, (a1)
            amoxor.w        a0, a2, (a1)
            amoxor.d        a0, a2, (a1)
            amomin.w        a0, a2, (a1)
            amomin.d        a0, a2, (a1)
            amomax.w        a0, a2, (a1)
            amomax.d        a0, a2, (a1)
            lr.w.aq         a0, (a1)
            sc.w.rl         a0, a2, (a1)
            amoadd.d.aqrl   a0, a2, (a1)

            # Single- and double-precision operations. Fused operations use four registers.
card_fp:
            flw             fa0, 8(a1)
            fld             fa0, 8(a1)
            fsw             fa2, 8(a1)
            fsd             fa2, 8(a1)
            fmadd.s         fa0, fa1, fa2, fa3, rne
            fmadd.d         fa0, fa1, fa2, fa3, rtz
            fmsub.s         fa0, fa1, fa2, fa3, rdn
            fmsub.d         fa0, fa1, fa2, fa3, rup
            fnmsub.s        fa0, fa1, fa2, fa3, rmm
            fnmsub.d        fa0, fa1, fa2, fa3, dyn
            fnmadd.s        fa0, fa1, fa2, fa3, rne
            fnmadd.d        fa0, fa1, fa2, fa3, rtz
            fadd.s          fa0, fa1, fa2, rdn
            fadd.d          fa0, fa1, fa2, rup
            fsub.s          fa0, fa1, fa2, rmm
            fsub.d          fa0, fa1, fa2, dyn
            fmul.s          fa0, fa1, fa2, rne
            fmul.d          fa0, fa1, fa2, rtz
            fdiv.s          fa0, fa1, fa2, rdn
            fdiv.d          fa0, fa1, fa2, rup
            fsqrt.s         fa0, fa1, rmm
            fsqrt.d         fa0, fa1, dyn
            fsgnj.s         fa0, fa1, fa2
            fsgnj.d         fa0, fa1, fa2
            fsgnjn.s        fa0, fa1, fa2
            fsgnjn.d        fa0, fa1, fa2
            fsgnjx.s        fa0, fa1, fa2
            fsgnjx.d        fa0, fa1, fa2
            fmin.s          fa0, fa1, fa2
            fmin.d          fa0, fa1, fa2
            fmax.s          fa0, fa1, fa2
            fmax.d          fa0, fa1, fa2
            fcvt.s.w        fa0, a1, rne
            fcvt.d.w        fa0, a1
            fcvt.s.wu       fa0, a1, rtz
            fcvt.d.wu       fa0, a1
            fcvt.s.l        fa0, a1, rdn
            fcvt.d.l        fa0, a1, rup
            fcvt.s.lu       fa0, a1, rmm
            fcvt.d.lu       fa0, a1, dyn
            fcvt.w.s        a0, fa1, rne
            fcvt.w.d        a0, fa1, rtz
            fcvt.wu.s       a0, fa1, rdn
            fcvt.wu.d       a0, fa1, rup
            fcvt.l.s        a0, fa1, rmm
            fcvt.l.d        a0, fa1, dyn
            fcvt.lu.s       a0, fa1, rne
            fcvt.lu.d       a0, fa1, rtz
            fmv.x.w         a0, fa1
            fmv.x.d         a0, fa1
            fmv.w.x         fa0, a1
            fmv.d.x         fa0, a1
            feq.s           a0, fa1, fa2
            feq.d           a0, fa1, fa2
            flt.s           a0, fa1, fa2
            flt.d           a0, fa1, fa2
            fle.s           a0, fa1, fa2
            fle.d           a0, fa1, fa2
            fclass.s        a0, fa1
            fclass.d        a0, fa1

            # Direct symbol references. Each AUIPC pair uses its own instruction address.
card_symbols:
            la              a0, card_data
            lb              a0, card_data
            lh              a0, card_data
            lw              a0, card_data
            ld              a0, card_data
            sb              a2, card_data, t1
            sh              a2, card_data, t1
            sw              a2, card_data, t1
            sd              a2, card_data, t1
            flw             fa0, card_data, t1
            fld             fa0, card_data, t1
            fsw             fa2, card_data, t1
            fsd             fa2, card_data, t1

            # The earlier test code already contains nop, li, bnez, j, and jr.
card_aliases:
            mv              a0, a1
            not             a0, a1
            neg             a0, a1
            negw            a0, a1
            sext.w          a0, a1
            seqz            a0, a1
            snez            a0, a1
            sltz            a0, a1
            sgtz            a0, a1
            fmv.s           fa0, fa1
            fmv.d           fa0, fa1
            fabs.s          fa0, fa1
            fabs.d          fa0, fa1
            fneg.s          fa0, fa1
            fneg.d          fa0, fa1
            beqz            a1, card_aliases
            blez            a1, card_aliases
            bgez            a1, card_aliases
            bltz            a1, card_aliases
            bgtz            a1, card_aliases
            bgt             a1, a2, card_aliases
            bgtu            a1, a2, card_aliases
            ble             a1, a2, card_aliases
            bleu            a1, a2, card_aliases
            jal             card_aliases
            jalr            a1
            call            card_aliases
            ret
            tail            card_aliases
            fence

            # C extension. Consecutive 16-bit instructions share a ROM word, low half first.
            .option rvc
card_compressed:
            c.addi4spn      a0, sp, 32
            c.lw            a0, 8(a1)
            c.ld            a0, 8(a1)
            c.sw            a2, 8(a1)
            c.sd            a2, 8(a1)
            c.nop
            c.addi          a0, -13
            c.addiw         a0, -13
            c.li            a0, -13
            c.addi16sp      sp, -32
            c.lui           a0, 1
            c.srli          a0, 63
            c.srai          a0, 63
            c.andi          a0, -13
            c.sub           a0, a2
            c.xor           a0, a2
            c.or            a0, a2
            c.and           a0, a2
            c.subw          a0, a2
            c.addw          a0, a2
            c.j             card_compressed
            c.beqz          a1, card_compressed
            c.bnez          a1, card_compressed
            c.slli          a0, 63
            c.lwsp          a0, 8(sp)
            c.ldsp          a0, 8(sp)
            c.jr            a1
            c.mv            a0, a2
            c.ebreak
            c.jalr          a1
            c.add           a0, a2
            c.swsp          a2, 8(sp)
            c.sdsp          a2, 8(sp)
            .balign 4
            .option pop

            .bss
            .balign 8
card_data:  .zero 8
