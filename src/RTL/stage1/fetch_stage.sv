// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module fetch_stage import cpu_pkg::*; #(
    parameter xword_t RESET_PC = '0,
    parameter bit ENABLE_BPU = 1'b1
) (
    input logic clk, reset, StallF,
    input logic redirect,
    input xword_t redirect_target,
    input logic [31:0] Instr,
    input bpu_update_t bpu_update,
    output xword_t PC,
    output fetch_t fetch_data
);
    xword_t pc_next, pc4;
    bpu_pred_t pred;

    branch_predictor #(.ENABLE_BPU(ENABLE_BPU)) bpu (
        .clk, .reset, .pc(PC), .pred, .update(bpu_update)
    );

    // The pipeline's pc4 field carries the fall-through address and link value.
    assign pc4 = PC + (Instr[1:0] == 2'b11 ? XLEN'(4) : XLEN'(2));
    assign pc_next = redirect ? redirect_target : (pred.pred_taken ? pred.pred_target : pc4);
    reset_ff #(.WIDTH(XLEN), .RESET_VALUE(RESET_PC)) pcreg
        (.clk, .rst(reset), .clr(StallF), .d(pc_next), .q(PC));

    assign fetch_data = '{instr: Instr, pc: PC, pc4: pc4, pred: pred};
endmodule
