// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
package tb_pkg;
    class rv64i_scoreboard;
        int checked, errors;
        function new();
            checked = 0;
            errors = 0;
        endfunction
        function void check(string mnemonic, logic [63:0] pc, logic matches_expected, bit count_check = 1);
            if (count_check) checked++;
            if (matches_expected === 1'b1)
                $display("PASS %s PC=%h", mnemonic, pc);
            else begin
                errors++;
                $display("FAIL %s PC=%h", mnemonic, pc);
            end
        endfunction
    endclass

    // Directed seed writes use the same word-aligned transaction as random stimuli.
    class seed_write;
        rand logic [63:0] address;
        rand logic [31:0] data;
        constraint word_aligned { address[1:0] == 0; }
        function new(logic [63:0] addr, logic [31:0] value);
            address = addr;
            data = value;
        endfunction
    endclass
endpackage
