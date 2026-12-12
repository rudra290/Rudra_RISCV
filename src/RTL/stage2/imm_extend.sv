// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module imm_extend (
    input logic [31:7]     instr,
    input logic [ 1:0]     immsrc,
    output logic [63:0] immext
);
    always_comb begin
        unique case (immsrc)
            // I−type
            2'b00:   immext = 64'($signed(instr[31:20]));
            // S−type (stores)
            2'b01:   immext = 64'($signed({instr[31:25], instr[11:7]}));
            // B−type (branches)
            2'b10:   immext = 64'($signed({instr[31], instr[7], instr[30:25], instr[11:8], 1'b0}));
            // J−type (jal)
            2'b11:   immext = 64'($signed({instr[31], instr[19:12], instr[20], instr[30:21], 1'b0}));
            default: immext = 'x; // undefined
        endcase
    end
endmodule
