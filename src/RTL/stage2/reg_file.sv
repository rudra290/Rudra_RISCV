// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

// Falling-edge writes make results visible in decode before the next rising edge.
module reg_file #(parameter int DATA_WIDTH = 64, parameter bit HARDWIRE_ZERO = 1) (
    input logic clk,
    input logic wr_en,
    input logic word_read,
    input logic [4:0] rd_addr1, rd_addr2, rd_addr3, wr_addr,
    input logic [DATA_WIDTH-1:0] wr_data,
    output logic [DATA_WIDTH-1:0] rd_data1, rd_data2, rd_data3
);
    // Only x0 has a specified power-up value.
    /* verilator lint_off PROCASSINIT */
    logic [DATA_WIDTH-1:0] reg_file_arr [32] = '{0: '0, default: 'x};
    /* verilator lint_on PROCASSINIT */

    // register file write logic (synchronous)
    always_ff @(negedge clk) begin
        if (wr_en && (!HARDWIRE_ZERO || wr_addr != 0)) reg_file_arr[wr_addr] <= wr_data;
    end

    // register file read logic (combinational)
    localparam [DATA_WIDTH-1:0] WORD_MASK = DATA_WIDTH'(32'hffff_ffff);
    logic [DATA_WIDTH-1:0] raw_rd1;
    assign raw_rd1 = (!HARDWIRE_ZERO || rd_addr1 != 0) ? reg_file_arr[rd_addr1] : 0;
    logic [DATA_WIDTH-1:0] raw_rd2;
    assign raw_rd2 = (!HARDWIRE_ZERO || rd_addr2 != 0) ? reg_file_arr[rd_addr2] : 0;
    assign rd_data1 = word_read ? (raw_rd1 & WORD_MASK) : raw_rd1;
    assign rd_data2 = word_read ? (raw_rd2 & WORD_MASK) : raw_rd2;
    // The third port is used only for an R4 floating-point addend.
    assign rd_data3 = reg_file_arr[rd_addr3];
endmodule
