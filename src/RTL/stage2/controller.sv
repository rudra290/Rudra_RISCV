// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module controller import cpu_pkg::*; #(parameter bit HAS_F = 1'b1) (
    input reg_id_t rs2,
    input opcode_t op,
    input funct3_t funct3,
    input funct7_t funct7,
    output decode_t ctrl,
    output alu_fn_t alu_fn
);
    logic [1:0] ALUOp;
    main_decoder #(.HAS_F(HAS_F)) md (.*);
    alu_decoder ad (.opb5(op[5]), .funct7b5(funct7[5]), .ALUOp,
                    .ALUControl(alu_fn), .funct3);
endmodule
