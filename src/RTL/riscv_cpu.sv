// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module riscv_cpu import cpu_pkg::*; #(
    parameter logic [63:0] RESET_PC = 64'h0,
    parameter xword_t HART_ID = '0,
    parameter bit ENABLE_BPU = 1'b1
) (
    input logic clk, reset,
    output tl_pkg::tl_h2d_t i_req,
    input tl_pkg::tl_d2h_t i_rsp,
    output logic MemWriteM,
    output logic [63:0] Mem_WrAddr, Mem_WrData,
    input logic [63:0] ReadData,
    output logic [63:0] Result,
    output funct3_t funct3,
    output logic [63:0] PCW, ALUResultW, WriteDataW,
    output logic fault_valid,
    output xword_t fault_pc, fault_cause, fault_tval,
    input irq_inputs_t irq
);

    decode_t ctrl;
    alu_fn_t alu_fn;
    instr_t decoded;

    controller c (.rs2(decoded.r.rs2), .op(decoded.r.opcode), .funct3(decoded.r.funct3),
                  .funct7(decoded.r.funct7), .ctrl, .alu_fn);
    datapath #(.RESET_PC(RESET_PC), .HART_ID(HART_ID), .ENABLE_BPU(ENABLE_BPU)) dp (.*);
endmodule
