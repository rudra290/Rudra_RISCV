// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module memory_stage import cpu_pkg::*; (
    input logic clk, reset, issueM,
    output logic memory_ready, validM,
    input memory_t memory_data,
    input xword_t ReadData,
    output logic MemWriteM, RegWriteM,
    output funct3_t funct3,
    output reg_tag_t RdM,
    output xword_t Mem_WrAddr, Mem_WrData, mem_forward,
    output writeback_t writeback_data
);
    memory_t m;

    fifo #(.T(memory_t), .DEPTH(1)) execute_memory (
        .clk, .flush(reset), .in_valid(issueM), .in_ready(memory_ready), .in_data(memory_data),
        .out_ready(1'b1), .out_valid(validM), .out_data(m));

    assign {MemWriteM, funct3, Mem_WrAddr, Mem_WrData} =
           {validM && !reset && m.mem_write, m.funct3, m.wb.alu, m.wb.store_data};
    assign {RdM, RegWriteM} = {m.wb.fp_write, m.wb.rd, validM && (m.wb.reg_write || m.wb.fp_write)};

    // Loads become available in writeback. Other results bypass from memory.
    assign mem_forward = m.wb.result_src[1] ?
        (m.wb.result_src[0] ? m.wb.upper_result : m.wb.pc4) : m.wb.alu;

    assign writeback_data = '{wb: m.wb, load_data:
        (m.wb.fp_write && m.funct3 == 2) ? box_s(ReadData[31:0]) : ReadData};
endmodule
