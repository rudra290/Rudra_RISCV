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
target_7:   jal     x4,  target_7               # x4 = 13C                      138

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
