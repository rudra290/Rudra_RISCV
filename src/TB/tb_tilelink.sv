// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_tilelink;
    bit [7:0] done;
    tb_tl_memory memory_test(done[0]);
    tb_tl_xbar crossbar_test(done[1]);
    tb_tl_align aligner_test(done[2]);
    tb_tl_fetch fetch_test(done[3]);
    tb_tl_lsu data_test(done[4]);
    tb_tl_faults fault_test(done[5]);
    tb_tl_latency latency_test(done[6]);

    tb_tl_unified unified_test(done[7]);

    string path, waveform;
    integer report;
    initial begin
        if (!$value$plusargs("waveform=%s", waveform)) waveform = "Output/waveform.vcd";
        $dumpfile(waveform);
        $dumpvars(0, tb_tilelink);
        wait (&done);
        if (!$value$plusargs("report=%s", path)) path = "results.txt";
        report = $fopen(path, "w");
        if (report == 0) $fatal(1, "Cannot open %s", path);
        $fdisplay(report, "TL-UL memory, crossbar, alignment, fetch, LSU, traps, unified map and CPU latency checks passed");
        $fclose(report);
        $finish;
    end
    initial #1200000 $fatal(1, "TileLink timeout, completed mask %b", done);
endmodule
