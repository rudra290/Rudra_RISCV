// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module pl_riscv_cpu import cpu_pkg::*; #(
    parameter logic [63:0] RESET_PC = BOOT_PC,
    parameter xword_t HART_ID = '0,
    parameter bit ENABLE_BPU = 1'b1,
    parameter string PROGRAM_IMAGE = "Output/rv64i_test.hex"
) (
    input logic clk, reset,
    input logic Ext_MemWrite,
    input logic [63:0] Ext_WriteData, Ext_DataAdr,
    output logic MemWrite,
    output logic [63:0] WriteData, DataAdr, ReadData,
    output logic [63:0] PCW, Result, ALUResultW, WriteDataW,
    output logic fault_valid,
    output xword_t fault_pc, fault_cause, fault_tval,
    input irq_inputs_t irq
);
    tl_pkg::tl_h2d_t i_req;
    tl_pkg::tl_d2h_t i_rsp;
    logic [63:0] rom_data;
    logic rom_mapped;
    logic [7:0] unused_mask;
    logic [63:0] DataAdr_cpu, WriteData_cpu;
    funct3_t Store, funct3;
    logic        MemWrite_cpu;

    logic ext_store;
    assign ext_store = Ext_MemWrite && reset;

    riscv_cpu #(.RESET_PC(RESET_PC), .HART_ID(HART_ID), .ENABLE_BPU(ENABLE_BPU)) rvcpu (
        .MemWriteM(MemWrite_cpu), .Mem_WrAddr(DataAdr_cpu), .Mem_WrData(WriteData_cpu), .*);
    instr_rom #(.PROGRAM_IMAGE(PROGRAM_IMAGE)) instrmem (
        .address(i_req.a.address), .data(rom_data), .mapped(rom_mapped));
    tl_mem_slave #(.READ_ONLY(1)) imem (
        .clk, .reset, .req(i_req), .rsp(i_rsp), .mapped(rom_mapped), .data(rom_data), .write_mask(unused_mask));
    data_mem datamem (.clk, .wr_en(MemWrite), .funct3(Store), .wr_addr(DataAdr),
                      .wr_data(WriteData), .rd_data_mem(ReadData));

    assign Store = ext_store ? 3'b010 : funct3;
    assign MemWrite  = ext_store ? 1'b1 : MemWrite_cpu;
    assign WriteData = ext_store ? Ext_WriteData : WriteData_cpu;
    assign DataAdr   = reset ? Ext_DataAdr : DataAdr_cpu;
endmodule
