// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module datapath import cpu_pkg::*; #(
    parameter xword_t RESET_PC = '0, HART_ID = '0, bit ENABLE_BPU = 1'b1
) (
    input logic clk, reset,
    input decode_t ctrl,
    input alu_fn_t alu_fn,
    output instr_t decoded,
    output tl_pkg::tl_h2d_t i_req,
    input tl_pkg::tl_d2h_t i_rsp,
    output tl_pkg::tl_h2d_t d_req,
    input tl_pkg::tl_d2h_t d_rsp,
    output xword_t store_monitor,
    output xword_t Result, PCW, ALUResultW, WriteDataW,
    output logic fault_valid,
    output xword_t fault_pc, fault_cause, fault_tval,
    input irq_inputs_t irq
);
    fetch_t fetch_data;
    execute_t execute_data;
    memory_t memory_data;
    memory_fault_t memory_fault;
    logic fp_load_commit;
    writeback_t writeback_data;
    // Keep the registered writeback packet visible to the simulation monitors.
    /* verilator lint_off UNUSEDSIGNAL */
    writeback_t w;
    /* verilator lint_on UNUSEDSIGNAL */

    logic fetch_valid, validD, validM, validW, issueM, memory_ready, write_gpr, write_fpr;
    assign write_fpr = validW && w.wb.fp_write && !reset;
    assign write_gpr = validW && w.wb.reg_write && !reset;

    logic StallF, StallD, FlushD, FlushE, muldiv_wait, fp_wait;
    logic redirect, RegWriteM;
    logic [1:0] ForwardAE, ForwardBE, ForwardCE, ResultSrcE;
    reg_tag_t Rs1E, Rs2E, Rs3E, RdE, RdM, RdW;
    assign RdW = {w.wb.fp_write, w.wb.rd};
    xword_t branch_target, mem_forward;
    bpu_update_t bpu_update;

    fetch_stage #(.RESET_PC(RESET_PC), .ENABLE_BPU(ENABLE_BPU)) fetch (
        .clk, .reset, .StallF(StallF && !redirect), .redirect, .redirect_target(branch_target),
        .i_req, .i_rsp, .bpu_update, .fetch_valid, .fetch_data);

    decode_stage decode (
        .clk, .StallD, .FlushD(FlushD || reset), .fetch_valid, .validD, .fetch_data, .ctrl, .alu_fn,
        .RegWriteW(write_gpr || write_fpr), .RdW, .Result, .decoded, .execute_data);

    execute_stage #(.HART_ID(HART_ID)) execute (
        .clk, .reset, .irq, .FlushE(FlushE || reset), .validD, .memory_ready, .issueM, .muldiv_wait, .fp_wait,
        .fault_valid, .fault_pc, .fault_cause, .fault_tval, .execute_data,
        .ForwardAE, .ForwardBE, .ForwardCE, .Result, .mem_forward,
        .Rs1E, .Rs2E, .Rs3E, .RdE, .ResultSrcE, .redirect, .branch_target, .bpu_update,
        .memory_fault, .fp_load_commit, .memory_data);

    memory_stage memory (
        .clk, .reset, .issueM, .memory_ready, .validM, .memory_data, .d_req, .d_rsp,
        .memory_fault, .fp_load_commit, .RegWriteM, .RdM, .store_monitor, .mem_forward, .writeback_data);

    writeback wb (.clk, .reset, .validM, .validW, .writeback_data, .w, .PCW, .ALUResultW, .WriteDataW, .Result);

    hazards_unit hu (
        .Rs1D(execute_data.rs1), .Rs2D(execute_data.rs2), .Rs3D(execute_data.rs3),
        .Rs1E, .Rs2E, .Rs3E, .RdE,
        .PCSrc(redirect), .memory_ready, .muldiv_wait, .fp_wait, .ResultSrcE, .RdM, .RegWriteM, .RdW,
        .RegWriteW(write_gpr || write_fpr), .StallF, .StallD, .FlushD, .FlushE,
        .ForwardAE, .ForwardBE, .ForwardCE);
endmodule
