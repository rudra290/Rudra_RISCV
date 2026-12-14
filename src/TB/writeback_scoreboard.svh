// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

class writeback_scoreboard;
    bit wrote_x3 [0:CASES-1];
    logic [63:0] writeback [0:CASES-1];
    int checked, failures;
    function new();
        checked = 0;
        failures = 0;
        wrote_x3 = '{default: 0};
    endfunction
    function void record(case_index_t slot, logic [63:0] value);
        wrote_x3[slot] = 1;
        writeback[slot] = value;
    endfunction
    function void check_result(input string mnemonic, input logic [63:0] expected);
        integer address;
        address = (FIRST_WORD + checked) * 4;
        if (!wrote_x3[checked]) begin
            $display("FAIL %s at PC %03h: no write to x3", mnemonic, address);
            failures = failures + 1;
        end else if (writeback[checked] !== expected) begin
            $display("FAIL %s at PC %03h: x3=%016h expected=%016h",
                     mnemonic, address, writeback[checked], expected);
            failures = failures + 1;
        end else
            $display("PASS %s at PC %03h", mnemonic, address);
        checked = checked + 1;
    endfunction
endclass
