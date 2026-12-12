// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module alu_decoder import cpu_pkg::*; (
    input logic opb5,
    input funct3_t funct3,
    input logic funct7b5,
    input logic [1:0] ALUOp,
    output alu_fn_t ALUControl
);
    always_comb begin
        unique case (ALUOp)
            2'b00: ALUControl = ALU_ADD; // Addition
            2'b01, 2'b11: ALUControl = ALU_SUB;
            default: begin // Other R-type or I-type ALU
                // Determine ALU control based on funct3
                unique case (funct3)
                    3'b000:  ALUControl = (funct7b5 & opb5) ? ALU_SUB : ALU_ADD;
                    3'b001:  ALUControl = ALU_SLL;
                    3'b010:  ALUControl = ALU_SLT;
                    3'b011:  ALUControl = ALU_SLTU;
                    3'b100:  ALUControl = ALU_XOR;
                    3'b101:  ALUControl = funct7b5 ? ALU_SRA : ALU_SRL;
                    3'b110:  ALUControl = ALU_OR;
                    3'b111:  ALUControl = ALU_AND;
                    default: ALUControl = alu_fn_t'('x);
                endcase
            end
        endcase
    end
endmodule
