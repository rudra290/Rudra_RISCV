`timescale 1ns/1ns
module datapath import cpu_pkg::*; #(
    parameter xword_t RESET_PC = '0
) (
    input logic clk, reset,
    input decode_t ctrl,
    input alu_fn_t alu_fn,
    output instr_t decoded,
    output logic MemWriteM,
    output xword_t PC,
    input logic [31:0] Instr,
    output xword_t Mem_WrAddr, Mem_WrData,
    input xword_t ReadData,
    output xword_t Result, PCW, ALUResultW, WriteDataW,
    output funct3_t funct3
);
    fetch_t fetch_data;
    execute_t execute_data;
    memory_t memory_data;
    writeback_t writeback_data;
    // Keep the registered writeback packet visible to the simulation monitors.
    /* verilator lint_off UNUSEDSIGNAL */
    writeback_t w;
    /* verilator lint_on UNUSEDSIGNAL */

    logic StallF, StallD, FlushD, FlushE;
    logic redirect, JalrE, RegWriteM;
    logic [1:0] ForwardAE, ForwardBE, ResultSrcE;
    reg_id_t Rs1E, Rs2E, RdE, RdM;
    xword_t branch_target, jalr_target, mem_forward;

    fetch_stage #(.RESET_PC(RESET_PC)) fetch (
        .clk, .reset, .StallF, .redirect, .JalrE, .branch_target, .jalr_target,
        .Instr, .PC, .fetch_data);

    decode_stage decode (
        .clk, .StallD, .FlushD, .fetch_data, .ctrl, .alu_fn,
        .RegWriteW(w.wb.reg_write), .RdW(w.wb.rd), .Result, .decoded, .execute_data);

    execute_stage execute (
        .clk, .FlushE, .execute_data, .ForwardAE, .ForwardBE, .Result, .mem_forward,
        .Rs1E, .Rs2E, .RdE, .ResultSrcE, .redirect, .JalrE, .branch_target, .jalr_target,
        .memory_data);

    memory_stage memory (
        .clk, .memory_data, .ReadData, .MemWriteM, .RegWriteM, .funct3, .RdM,
        .Mem_WrAddr, .Mem_WrData, .mem_forward, .writeback_data);

    writeback wb (.clk, .writeback_data, .w, .PCW, .ALUResultW, .WriteDataW, .Result);

    hazards_unit hu (
        .Rs1D(decoded.r.rs1), .Rs2D(decoded.r.rs2), .Rs1E, .Rs2E, .RdE,
        .PCSrc(redirect), .ResultSrcE, .RdM, .RegWriteM, .RdW(w.wb.rd),
        .RegWriteW(w.wb.reg_write), .JalrE, .StallF, .StallD, .FlushD, .FlushE,
        .ForwardAE, .ForwardBE);
endmodule
