# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

# RV64M execution tests. Each instruction in m_cases writes its result to x3.
            .text
            .option norvc
            .option arch, +m
            .globl _start
_start:     addi x1, x0, -23
            addi x2, x0, 5
            addi x4, x0, -1
            addi x5, x0, 1
            slli x5, x5, 63         # INT64_MIN
            addi x6, x5, 1
            addi x7, x0, 3
            slli x7, x7, 31         # 0x0000000180000000 (INT32_MIN in the low word)
            addi x8, x0, 1
            slli x9, x8, 32         # Nonzero XLEN value, zero low word
            addi x8, x9, 1          # Nonzero upper word, low word of 1
            addi x10, x7, 11        # 0x000000018000000b
            addi x11, x0, -3
            jal  x0, m_cases

            .org 0x40
m_cases:    mul     x3, x6, x2
            mulh    x3, x4, x4      # Same bits interpreted three ways
            mulhsu  x3, x4, x4
            mulhu   x3, x4, x4
            mulhsu  x3, x11, x6     # Distinguishes the signed and unsigned operands
            mulhu   x3, x6, x6
            mulh    x3, x5, x11     # Positive high half from two negative inputs
            mulh    x3, x5, x2      # Negative signed high half
            div     x3, x1, x2
            rem     x3, x1, x2
            divu    x3, x6, x2
            remu    x3, x6, x2

            mulw    x3, x10, x8
            mulw    x3, x10, x2
            divw    x3, x10, x2
            remw    x3, x10, x2
            divuw   x3, x10, x8     # Unsigned quotient with bit 31 set
            remuw   x3, x10, x4     # Unsigned remainder with bit 31 set
            divuw   x3, x10, x2
            remuw   x3, x10, x2

            div     x3, x5, x4      # INT64_MIN / -1
            rem     x3, x5, x4
            divw    x3, x7, x4      # INT32_MIN / -1
            remw    x3, x7, x4

            div     x3, x1, x0
            divu    x3, x6, x0
            rem     x3, x1, x0
            remu    x3, x6, x0
            divw    x3, x10, x9     # The divisor's low word is zero
            divuw   x3, x10, x9
            remw    x3, x10, x9
            remuw   x3, x10, x9

            mul     x3, x1, x2
            div     x3, x3, x2      # Consume the immediately preceding MUL result
done:       jal     x0, done
