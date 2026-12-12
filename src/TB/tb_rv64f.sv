`timescale 1ns/1ns
module tb_rv64f;
    bit clk;
    always #5 clk = !clk;
    bit [1:0] done;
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
        $fdisplay(report, "RV64F: partial extension: FS, FP CSRs, transfers, sign injection, hazards and traps passed");
        $fclose(report);
        $finish;
    end
endmodule
