// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_tl_align (output bit done);
    bit clk, flush = 1, ready, word_valid, word_fault;
    logic consume, valid, fault, second_half;
    logic [1:0] offset;
    logic [63:0] word_data;
    logic [31:0] instr;
    always #5 clk = !clk;
    instruction_aligner dut (.*);
    initial begin
        @(negedge clk);
        flush = 0;
        offset = 2;
        word_valid = 1;
        ready = 1;
        word_data = 64'h0093_0001_00000013;
        #1;
        assert (valid && !consume && instr == 1);
        offset = 3;
        #1;
        assert (!valid && consume);
        @(negedge clk);
        ready = 0;
        word_data = 64'h12340013_0001_abc0;
        repeat (3) begin
            @(negedge clk);
            assert (valid && second_half && !consume && instr == 32'habc00093);
        end
        ready = 1;
        @(negedge clk);
        offset = 2;
        #1;
        assert (valid && !second_half && consume && instr == 32'h12340013);
        offset = 3;
        word_fault = 1;
        #1;
        assert (valid && fault);
        $display("PASS instruction alignment and split stalls");
        done = 1;
    end
endmodule
