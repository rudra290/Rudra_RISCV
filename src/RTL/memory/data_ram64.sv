// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module data_ram64 #(
    parameter int WORDS = 64 // Even number of 32-bit words
) (
    input logic clk,
    input logic [63:0] address, write_data,
    input logic [7:0] write_mask,
    output logic [63:0] data
);
    // The legacy map aliases data addresses modulo RAM capacity.
    localparam int W = $clog2(WORDS);
    logic [31:0] data_ram [0:WORDS-1];
    logic [W-1:0] index;
    assign index = W'((address >> 3) % (64'(WORDS)/2)) << 1;
    assign data = {data_ram[index+1'b1], data_ram[index]};
    always_ff @(posedge clk) begin
        for (int i = 0; i < 8; i++)
            if (write_mask[i])
                data_ram[index + W'(i/4)][(i%4)*8 +: 8] <= write_data[i*8 +: 8];
    end
endmodule
