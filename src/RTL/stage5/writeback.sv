// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module writeback import cpu_pkg::*; (
    input logic clk, reset, validM,
    output logic validW,
    input writeback_t writeback_data,
    output writeback_t w,
    output xword_t PCW, ALUResultW, WriteDataW, Result
);
    logic unused_ready;

    fifo #(.T(writeback_t), .DEPTH(1)) memory_writeback (
        .clk, .flush(reset), .in_valid(validM), .in_ready(unused_ready), .in_data(writeback_data),
        .out_ready(1'b1), .out_valid(validW), .out_data(w));

    assign {PCW, ALUResultW, WriteDataW} = {w.wb.pc, w.wb.alu, w.wb.store_data};
    mux4 #(XLEN) resultmux (.d0(w.wb.alu), .d1(w.load_data), .d2(w.wb.pc4),
                            .d3(w.wb.upper_result), .sel(w.wb.result_src), .y(Result));
endmodule
