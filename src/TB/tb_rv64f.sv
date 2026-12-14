// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_rv64f #(parameter bit DOUBLE = 0);
    bit clk;
    always #5 clk = !clk;
    bit [2:0] done;
    int count, compare_count;
    fp_compare_checks #(.DOUBLE(DOUBLE)) compare(.done(done[2]), .count(compare_count));
    fp_arith_checks #(.DOUBLE(DOUBLE)) arithmetic(.clk, .done(done[1]), .count);
    rv64f_checks #(.DOUBLE(DOUBLE)) core(.clk, .done(done[0]));

    string path, waveform;
    int report;
    initial begin
        if (!$value$plusargs("waveform=%s", waveform)) waveform = "Output/waveform.vcd";
        $dumpfile(waveform);
        $dumpvars(0);
        wait (&done);
        if (!$value$plusargs("report=%s", path)) path = "results.txt";
        report = $fopen(path, "w");
        if (report == 0) $fatal(1, "Could not open %s", path);
        $fdisplay(report, "%0d arithmetic/conversion and %0d compare/classify vectors, FP state, transfers, hazards and traps passed",
                  count, compare_count);
        $fclose(report);
        $finish;
    end
endmodule
