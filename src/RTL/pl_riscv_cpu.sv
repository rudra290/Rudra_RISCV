// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module pl_riscv_cpu import cpu_pkg::*; #(
    parameter logic [63:0] RESET_PC = BOOT_PC,
    parameter xword_t HART_ID = '0,
    parameter bit ENABLE_BPU = 1'b1,
    parameter bit UNIFIED = 0,
    parameter int unsigned I_LATENCY = 1, D_LATENCY = 1,
    parameter string PROGRAM_IMAGE = UNIFIED ? "Output/unified_text.hex" : "Output/rv64i_test.hex"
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
    tl_pkg::tl_h2d_t i_req, d_req, rom_req, ram_req;
    tl_pkg::tl_d2h_t i_rsp, d_rsp, rom_rsp, ram_rsp;
    xword_t rom_data, ram_data, store_monitor;
    logic rom_mapped, ext_store;
    logic [7:0] unused_mask, ram_mask;

    riscv_cpu #(.RESET_PC(RESET_PC), .HART_ID(HART_ID), .ENABLE_BPU(ENABLE_BPU)) rvcpu (.*);
    tl_interconnect #(.UNIFIED(UNIFIED)) fabric (.*);

    instr_rom #(.UNIFIED(UNIFIED), .PROGRAM_IMAGE(PROGRAM_IMAGE)) instrmem (
        .address(rom_req.a.address), .data(rom_data), .mapped(rom_mapped));
    tl_mem_slave #(.READ_ONLY(1), .LATENCY(I_LATENCY)) imem (
        .clk, .reset, .req(rom_req), .rsp(rom_rsp), .mapped(rom_mapped),
        .data(rom_data), .write_mask(unused_mask));
    tl_mem_slave #(.LATENCY(D_LATENCY)) dmem (
        .clk, .reset, .req(ram_req), .rsp(ram_rsp), .mapped(!UNIFIED || in_ram(ram_req.a.address)),
        .data(ram_data), .write_mask(ram_mask));

    // Reset-only word loader bypasses the inactive TL ports.
    assign ext_store = reset && Ext_MemWrite && (!UNIFIED || in_ram(Ext_DataAdr));
    data_ram64 #(.WORDS(RAM_WORDS)) datamem (
        .clk, .address(reset ? Ext_DataAdr : ram_req.a.address),
        .write_data(ext_store ? {2{Ext_WriteData[31:0]}} : ram_req.a.data),
        .write_mask(ext_store ? (Ext_DataAdr[2] ? 8'hf0 : 8'h0f) : ram_mask), .data(ram_data));

    // Preserve the test wrapper's unshifted store trace on the A handshake.
    assign MemWrite = ext_store || (d_req.a_valid && d_rsp.a_ready && d_req.a.opcode != tl_pkg::Get);
    assign DataAdr = reset ? Ext_DataAdr : d_req.a.address;
    assign WriteData = ext_store ? Ext_WriteData : store_monitor;
    assign ReadData = reset ? ram_data : d_rsp.d.data;
endmodule
