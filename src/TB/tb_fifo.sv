// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_fifo;
    logic [3:0] done;
    string report_path;
    integer report;
    fifo_checker #(1) single_entry(done[0]);
    fifo_checker #(2) two_entries(done[1]);
    fifo_checker #(3) three_entries(done[2]);
    fifo_checker #(8) eight_entries(done[3]);
    initial begin
        wait (&done);
        if (!$value$plusargs("report=%s", report_path))
            report_path = "results.txt";
        report = $fopen(report_path, "w");
        if (report == 0) $fatal(1, "Could not open %s", report_path);
        $fdisplay(report, "depths 1, 2, 3, 8 passed");
        $fclose(report);
        $display("PASS FIFO depths 1, 2, 3, 8");
        $finish;
    end
endmodule
