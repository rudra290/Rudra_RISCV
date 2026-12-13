// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module instr_mem #(
    parameter int DATA_WIDTH = 32, ADDR_WIDTH = 64, MEM_SIZE = cpu_pkg::PROGRAM_ROM_WORDS,
    parameter string PROGRAM_IMAGE = "Output/rv64i_test.hex"
) (
    input logic [ADDR_WIDTH-1:0] instr_addr,
    output logic [DATA_WIDTH-1:0] instr
);
    // Packed instruction bytes, with the lower-addressed halfword in bits 15:0.
    localparam int TOTAL_WORDS = MEM_SIZE + 2; // Two boot instructions follow the program region.
    logic [DATA_WIDTH-1:0] instr_ram [0:TOTAL_WORDS-1];

    initial begin
        $readmemh(PROGRAM_IMAGE, instr_ram, 0, MEM_SIZE-1);
        $readmemh("Output/boot.hex", instr_ram, MEM_SIZE, TOTAL_WORDS-1);
    end

    localparam INDEX_WIDTH = $clog2(TOTAL_WORDS);
    localparam HALF = DATA_WIDTH / 2;
    logic [ADDR_WIDTH-1:0] word_addr;
    logic [INDEX_WIDTH-1:0] low_index;
    logic [HALF-1:0] low_half, high_half;
    assign word_addr = instr_addr >> 2;
    // Each half of the existing ROM supplies one lane of the fetch window.
    assign low_index = word_addr[INDEX_WIDTH-1:0] + INDEX_WIDTH'(instr_addr[1]);
    localparam int CMP_WIDTH = ADDR_WIDTH > 32 ? ADDR_WIDTH : 32;
    assign high_half = (CMP_WIDTH'(word_addr) < CMP_WIDTH'(TOTAL_WORDS))
                     ? instr_ram[word_addr[INDEX_WIDTH-1:0]][DATA_WIDTH-1:HALF] : 'x;
    assign low_half = (CMP_WIDTH'(word_addr) < CMP_WIDTH'(TOTAL_WORDS) &&
                       !(instr_addr[1] && CMP_WIDTH'(word_addr) == CMP_WIDTH'(TOTAL_WORDS-1)))
                    ? instr_ram[low_index][HALF-1:0] : 'x;
    assign instr = instr_addr[1] ? {low_half, high_half} : {high_half, low_half};
endmodule
