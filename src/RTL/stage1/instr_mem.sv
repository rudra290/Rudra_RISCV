// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module instr_mem #(parameter int DATA_WIDTH = 32, ADDR_WIDTH = 64, MEM_SIZE = 512) (
    input logic [ADDR_WIDTH-1:0] instr_addr,
    output logic [DATA_WIDTH-1:0] instr
);
    // Packed instruction bytes, with the lower-addressed halfword in bits 15:0.
    logic [DATA_WIDTH-1:0] instr_ram [0:MEM_SIZE-1];

    initial begin
        $readmemh("Output/rv64i_test.hex", instr_ram);
    end

    localparam INDEX_WIDTH = (MEM_SIZE > 1) ? $clog2(MEM_SIZE) : 1;
    localparam HALF = DATA_WIDTH / 2;
    logic [ADDR_WIDTH-1:0] word_addr;
    logic [INDEX_WIDTH-1:0] low_index;
    logic [HALF-1:0] low_half, high_half;
    assign word_addr = instr_addr >> 2;
    // Each half of the existing ROM supplies one lane of the fetch window.
    assign low_index = word_addr[INDEX_WIDTH-1:0] + INDEX_WIDTH'(instr_addr[1]);
    localparam int CMP_WIDTH = ADDR_WIDTH > 32 ? ADDR_WIDTH : 32;
    assign high_half = (CMP_WIDTH'(word_addr) < CMP_WIDTH'(MEM_SIZE))
                     ? instr_ram[word_addr[INDEX_WIDTH-1:0]][DATA_WIDTH-1:HALF] : 'x;
    assign low_half = (CMP_WIDTH'(word_addr) < CMP_WIDTH'(MEM_SIZE) &&
                       !(instr_addr[1] && CMP_WIDTH'(word_addr) == CMP_WIDTH'(MEM_SIZE-1)))
                    ? instr_ram[low_index][HALF-1:0] : 'x;
    assign instr = instr_addr[1] ? {low_half, high_half} : {high_half, low_half};
endmodule
