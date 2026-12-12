// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module fetch_stage import cpu_pkg::*; #(
    parameter xword_t RESET_PC = '0
) (
    input logic clk, reset, StallF,
    input logic redirect, JalrE,
    input xword_t branch_target, jalr_target,
    input logic [31:0] Instr,
    output xword_t PC,
    output fetch_t fetch_data
);
    xword_t pc_next, pc4;

    // The pipeline's pc4 field carries the fall-through address and link value.
    assign pc4 = PC + (Instr[1:0] == 2'b11 ? XLEN'(4) : XLEN'(2));
    assign pc_next = JalrE ? jalr_target : redirect ? branch_target : pc4;
    reset_ff #(.WIDTH(XLEN), .RESET_VALUE(RESET_PC)) pcreg
        (.clk, .rst(reset), .clr(StallF), .d(pc_next), .q(PC));

    assign fetch_data = '{instr: Instr, pc: PC, pc4: pc4};
endmodule
