// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module data_mem import cpu_pkg::*; #(
    parameter int DATA_WIDTH = 64, ADDR_WIDTH = 64, MEM_SIZE = 64
) (
    input logic clk,
    input logic wr_en,
    input funct3_t funct3,
    input logic [ADDR_WIDTH-1:0] wr_addr,
    input logic [DATA_WIDTH-1:0] wr_data,
    output logic [DATA_WIDTH-1:0] rd_data_mem
);
    // MEM_SIZE counts 32-bit words. Addresses wrap within this local RAM.
    logic [31:0] data_ram [0:MEM_SIZE-1];
    localparam INDEX_WIDTH = (MEM_SIZE > 1) ? $clog2(MEM_SIZE) : 1;
    logic [INDEX_WIDTH-1:0] index;
    // Use the full address for modulo, including non-power-of-two RAM depths.
    localparam int MOD_WIDTH = ADDR_WIDTH > 32 ? ADDR_WIDTH : 32;
    assign index = INDEX_WIDTH'((MOD_WIDTH'(wr_addr) >> 2) % MOD_WIDTH'(MEM_SIZE));
    localparam [INDEX_WIDTH-1:0] LAST_INDEX = INDEX_WIDTH'(MEM_SIZE - 1);
    logic [INDEX_WIDTH-1:0] next_index;
    assign next_index = (index == LAST_INDEX) ? 0 : index + 1'b1;
    logic [4:0] byte_bit;
    assign byte_bit = {wr_addr[1:0], 3'b000};
    logic [4:0] half_bit;
    assign half_bit = {wr_addr[1], 4'b0000};

    // Stream low word first to match ascending little-endian RAM addresses.
    logic [31:0] store_words [2];
    assign {<<32{store_words}} = 64'(wr_data);

    always_ff @(posedge clk) begin
        if (wr_en) begin
            unique case (funct3)
                3'b000: data_ram[index][byte_bit +: 8]  <= wr_data[7:0];  // SB
                3'b001: data_ram[index][half_bit +: 16] <= wr_data[15:0]; // SH
                3'b010: data_ram[index] <= store_words[0];                 // SW
                3'b011: begin // SD
                    data_ram[index]      <= store_words[0];
                    data_ram[next_index] <= store_words[1];
                end
                default: ;
            endcase
        end
    end

    logic [31:0] word_data;
    assign word_data = data_ram[index];
    logic [7:0] byte_data;
    assign byte_data = word_data[byte_bit +: 8];
    logic [15:0] half_data;
    assign half_data = word_data[half_bit +: 16];
    always_comb begin
        unique case (funct3)
            3'b000: rd_data_mem = DATA_WIDTH'($signed(byte_data));     // LB
            3'b001: rd_data_mem = DATA_WIDTH'($signed(half_data));  // LH
            3'b010: rd_data_mem = DATA_WIDTH'($signed(word_data));  // LW
            3'b011: rd_data_mem = DATA_WIDTH'({data_ram[next_index], word_data});  // LD
            3'b100: rd_data_mem = DATA_WIDTH'(byte_data);           // LBU
            3'b101: rd_data_mem = DATA_WIDTH'(half_data);          // LHU
            3'b110: rd_data_mem = DATA_WIDTH'(word_data);          // LWU
            default: rd_data_mem = '0;
        endcase
    end
endmodule
