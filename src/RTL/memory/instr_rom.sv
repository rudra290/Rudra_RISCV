// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module instr_rom #(
    parameter string PROGRAM_IMAGE = "Output/rv64i_test.hex",
    parameter string BOOT_IMAGE = "Output/boot.hex"
) (
    input logic [63:0] address,
    output logic [63:0] data,
    output logic mapped
);
    localparam int WORDS = cpu_pkg::PROGRAM_ROM_WORDS;
    logic [31:0] instr_ram [0:WORDS+1];
    initial begin
        $readmemh(PROGRAM_IMAGE, instr_ram, 0, WORDS-1);
        $readmemh(BOOT_IMAGE, instr_ram, WORDS, WORDS+1);
    end
    localparam int W = $clog2(WORDS+2);
    assign mapped = address < cpu_pkg::BOOT_PC + 8;
    assign data = mapped ? {instr_ram[{address[W+1:3], 1'b1}],
                            instr_ram[{address[W+1:3], 1'b0}]} : '0;
endmodule
