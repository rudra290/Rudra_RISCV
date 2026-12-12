// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

// Integer ALU and branch comparisons.
module alu import cpu_pkg::*; #(parameter int WIDTH = 64) (
    input logic [WIDTH-1:0] a, b,
    input alu_fn_t alu_ctrl,
    input logic word_op,
    output logic [WIDTH-1:0] alu_out,
    output logic zero, signed_less, unsigned_less
);
    logic [WIDTH-1:0] result;
    localparam SHAMT_BITS = $clog2(WIDTH);
    logic [SHAMT_BITS-1:0] shamt;
    logic signed [WIDTH-1:0] signed_shift_a;

    if (WIDTH > 32) begin : word_mode
        assign shamt = word_op ? SHAMT_BITS'(b[4:0]) : b[SHAMT_BITS-1:0];
        assign signed_shift_a = word_op ? WIDTH'($signed(a[31:0])) : a;
        assign alu_out = word_op ? WIDTH'($signed(result[31:0])) : result;
    end else begin : native_width
        assign shamt = b[SHAMT_BITS-1:0];
        assign signed_shift_a = a;
        assign alu_out = result;
    end

    assign signed_less = $signed(a) < $signed(b);
    assign unsigned_less = a < b;
    assign zero = (alu_out == 0);

    always_comb begin
        unique case (alu_ctrl)
            ALU_ADD: result = a + b;
            ALU_SUB: result = a - b;
            ALU_AND: result = a & b;
            ALU_OR: result = a | b;
            ALU_XOR: result = a ^ b;
            ALU_SLT: result = WIDTH'(signed_less);
            ALU_SLTU: result = WIDTH'(unsigned_less);
            ALU_SLL: result = a << shamt;
            ALU_SRL: result = a >> shamt;
            ALU_SRA: result = signed_shift_a >>> shamt;
            default: result = '0;
        endcase
    end
endmodule
