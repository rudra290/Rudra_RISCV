// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1 ns/1 ns

module tb #(parameter bit MODES_ONLY = 0) (output bit privilege_cases_done);
    string waveform_path;
    logic rv64i_done, rv64i_passed;
    tb_rv64i rv64i(rv64i_done, rv64i_passed);

    tb_machine machine_mode();
    tb_supervisor supervisor_mode();
    tb_h hypervisor();
    tb_svinval svinval();
    tb_smrnmi smrnmi();
    tb_smctr smctr();

    tb_privileged priv();

    task automatic finish_suite(input bit passed, input string message);
        integer file_handle;
        string path;
        if (!$value$plusargs("report=%s", path)) path = "results.txt";
        file_handle = $fopen(path, "w");
        if (file_handle == 0) $fatal(1, "Could not open results.txt");
        $fdisplay(file_handle, "%s", message);
        $fclose(file_handle);
        if (!passed) $fatal(1, "%s", message);
        $display("%s", message);
        $finish;
    endtask

    initial begin
        if (!$value$plusargs("waveform=%s", waveform_path))
            waveform_path = "Output/waveform.vcd";
        $dumpfile(waveform_path);
        $dumpvars(0, tb);

        machine_mode.run();
        supervisor_mode.run();
        if (MODES_ONLY) begin
            if (priv.checks != 5 || priv.failures != 0)
                finish_suite(0, $sformatf("%0d of %0d M/S/U privileged cases failed", priv.failures, priv.checks));
            privilege_cases_done = 1;
        end else begin
            hypervisor.run();
            svinval.run();
            smrnmi.run();
            smctr.run();

            wait (rv64i_done);
            if (rv64i_passed && priv.checks == 34 && priv.failures == 0)
                finish_suite(1, $sformatf("PASS: %0d RV64I checks and 34 privileged execution cases", rv64i.score.checked));
            else
                finish_suite(0, $sformatf("FAIL: RV64I passed=%b, privileged execution cases=%0d, failed=%0d",
                                         rv64i_passed, priv.checks, priv.failures));
        end
    end

    initial begin
        #200000; // 34 individually bounded cases plus the RV64I program.
        finish_suite(0, "FAIL: simulation timed out");
    end
endmodule
