// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_rv64f;
    bit clk;
    always #5 clk = !clk;
    bit [3:0] done;
    int count, compare_count;
    fp_compare_checks compare(.done(done[3]), .count(compare_count));
    fp_arith_checks arithmetic(.clk, .done(done[2]), .count);
    rv64f_checks #(.HAS_F(0)) absent(.clk, .done(done[0]));
    rv64f_checks #(.HAS_F(1)) present(.clk, .done(done[1]));

    string path, waveform;
    int report;
    initial begin
        if (!$value$plusargs("waveform=%s", waveform)) waveform = "Output/waveform.vcd";
        $dumpfile(waveform);
        $dumpvars(0, tb_rv64f);
        wait (&done);
        if (!$value$plusargs("report=%s", path)) path = "results.txt";
        report = $fopen(path, "w");
        if (report == 0) $fatal(1, "Could not open %s", path);
        $fdisplay(report, "RV64F: %0d arithmetic/conversion and %0d compare/classify vectors, FP state, transfers, hazards, traps and retry passed",
                  count, compare_count);
        $fclose(report);
        $finish;
    end
endmodule
