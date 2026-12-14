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
    output tl_pkg::tl_h2d_t i_req,
    input tl_pkg::tl_d2h_t i_rsp,
    input bpu_update_t bpu_update,
    output logic fetch_valid,
    output fetch_t fetch_data
);
    xword_t PC, pc4, target;
    bpu_pred_t pred;
    logic word_valid, word_fault, consume, valid, ready, restart, fault, second_half;
    logic [63:0] word_data;
    logic [31:0] instr;
    fetch_t assembled;

    branch_predictor #(.ENABLE_BPU(ENABLE_BPU)) bpu (
        .clk, .reset, .pc(PC), .pred, .update(bpu_update)
    );
    tl_ifetch_master #(.RESET_PC(RESET_PC)) reader (
        .clk, .reset, .restart, .target, .i_req, .i_rsp,
        .word_valid, .word_fault, .word_data, .consume);
    instruction_aligner aligner (
        .clk, .flush(reset || restart), .offset(PC[2:1]), .word_valid, .word_fault,
        .word_data, .consume, .ready, .valid, .fault, .second_half, .instr);

    // A prediction changes only the read stream. Execute redirects also
    // squash all younger instructions, including a simultaneous enqueue.
    assign restart = redirect || (valid && ready && pred.pred_taken);
    assign target = redirect ? redirect_target : pred.pred_target;
    assign pc4 = PC + (instr[1:0] == 2'b11 ? XLEN'(4) : XLEN'(2));
    always_ff @(posedge clk) begin
        if (reset) PC <= RESET_PC;
        else if (restart) PC <= target;
        else if (valid && ready) PC <= pc4;
    end

    assign assembled = '{instr: instr, pc: PC, pc4: pc4, pred: pred,
                         fetch_fault: fault, fault_upper: fault && second_half};
    fifo #(.T(fetch_t), .DEPTH(4)) buffer (
        .clk, .flush(reset || redirect), .in_valid(valid), .in_ready(ready), .in_data(assembled),
        .out_ready(!StallF), .out_valid(fetch_valid), .out_data(fetch_data));
endmodule
