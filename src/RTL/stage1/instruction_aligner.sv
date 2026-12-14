// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module instruction_aligner (
    input logic clk, flush,
    input logic [1:0] offset, // halfword index of the instruction PC
    input logic word_valid, word_fault,
    input logic [63:0] word_data,
    output logic consume,
    input logic ready,
    output logic valid, fault, second_half,
    output logic [31:0] instr
);
    logic [15:0] saved;
    logic [31:0] window;
    logic split, compressed;
    assign window = 32'(word_data >> {offset, 4'b0});
    assign compressed = window[1:0] != 3;
    assign split = !second_half && offset == 3 && !compressed && !word_fault;
    assign valid = word_valid && !split;
    assign fault = word_fault;
    assign instr = word_fault ? 32'h00000013 :
                   second_half ? {word_data[15:0], saved} :
                   compressed ? {16'b0, window[15:0]} : window;
    // PC remains at the low half while the next beat is fetched.
    assign consume = word_valid && !second_half &&
                     (split || (ready && (offset == 3 || (offset == 2 && !compressed))));
    always_ff @(posedge clk) begin
        if (flush) second_half <= 0;
        else if (word_valid && split) begin
            saved <= window[15:0];
            second_half <= 1;
        end else if (valid && ready) second_half <= 0;
    end
endmodule
