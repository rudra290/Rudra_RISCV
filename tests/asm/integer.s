# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

# Exercise the existing integer instruction subset with XLEN=64.
            .text
            .option norvc
            .globl _start
_start:       addi    x1, x0, 127        # Register shifts use 127 modulo 64.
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
            lui     x25, 0x10000       # Unified RAM base

            sb      x3, 33(x25)       # Store 0xfd at x25 + 33.
            sh      x3, 38(x25)       # Store 0xfffd at x25 + 38.
            sw      x15, 40(x25)      # Store 0xffffff81 at x25 + 40.
            lb      x26, 33(x25)
            lh      x27, 38(x25)
            lw      x28, 40(x25)       # Sign-extend bit 31.
            lbu     x29, 33(x25)
            lhu     x30, 38(x25)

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
            sw      x2, 44(x25)        # High word for LD, low word at +40 is 0xffffff81.
            ld      x5, 40(x25)
            lwu     x5, 40(x25)
            sd      x24, 48(x25)      # Store 0xffffffff80000000 at x25 + 48.
            lwu     x5, 48(x25)
            lwu     x5, 52(x25)
            auipc   x25, 0x80000
            j       test_pass
