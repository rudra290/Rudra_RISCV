// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module instr_rom #(
    parameter bit UNIFIED = 0,
    parameter string PROGRAM_IMAGE = "Output/rv64i_test.hex",
    parameter string BOOT_IMAGE = UNIFIED ? "Output/unified_boot.hex" : "Output/boot.hex"
) (
    input logic [63:0] address,
    output logic [63:0] data,
    output logic mapped
);
    localparam int WORDS = cpu_pkg::PROGRAM_ROM_WORDS;
    localparam int TOTAL = WORDS + (UNIFIED ? 4 : 2);
    logic [31:0] instr_ram [0:TOTAL-1];
    initial begin
`ifdef RUDRA_VERIFY
        string program_path, boot_path;
        if (!$value$plusargs("program=%s", program_path) || !$value$plusargs("boot=%s", boot_path))
            $fatal(1, "Missing verification images");
        $readmemh(program_path, instr_ram, 0, WORDS-1);
        $readmemh(boot_path, instr_ram, WORDS, TOTAL-1);
`else
        // Program images may be shorter than the ROM. Load the reserved
        // boot words last so the reset vector always comes from BOOT_IMAGE.
        $readmemh(PROGRAM_IMAGE, instr_ram);
        $readmemh(BOOT_IMAGE, instr_ram, WORDS, TOTAL-1);
`endif
    end
    localparam int W = $clog2(TOTAL);
    assign mapped = address < cpu_pkg::rom_limit(UNIFIED);
    assign data = mapped ? {instr_ram[{address[W+1:3], 1'b1}],
                            instr_ram[{address[W+1:3], 1'b0}]} : '0;
endmodule
