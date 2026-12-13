# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

    .text
    .option norvc
    .globl _start
_start:
    addi sp, zero, 0x100   # Stack grows down from the end of the 256-byte data RAM.
    jalr zero, 0(zero)    # Enter the selected test at address zero.
