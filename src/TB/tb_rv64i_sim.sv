// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

// Standalone entry point for the integer checks also used by the combined bench.
module tb_rv64i_sim;
    logic done, passed;
    tb_rv64i suite(.done, .passed);
    string waveform_path, report_path;

    task automatic finish_run(input bit success, input string message);
        integer file_handle;
        file_handle = $fopen(report_path, "w");
        if (file_handle == 0) $fatal(1, "Could not open %s", report_path);
        $fdisplay(file_handle, "%s", message);
        $fclose(file_handle);
        if (!success) $fatal(1, "%s", message);
        $display("%s", message);
        $finish;
    endtask

    initial begin
        if (!$value$plusargs("report=%s", report_path))
            report_path = "results.txt";
        if (!$value$plusargs("waveform=%s", waveform_path))
            waveform_path = "Output/waveform.vcd";
        $dumpfile(waveform_path);
        $dumpvars(0, tb_rv64i_sim);
        wait (done);
        if (passed)
            finish_run(1, $sformatf("%0d/%0d integer execution checks passed", suite.score.checked, suite.EXPECTED_CHECKS));
        else
            finish_run(0, $sformatf("%0d checks completed, %0d mismatches, control-flow error=%0d",
                                   suite.score.checked, suite.score.errors, suite.flag));
    end

    initial begin
        #30000; // Allow stalls and cold redirect refills.
        finish_run(0, "integer execution checks timed out");
    end
endmodule
