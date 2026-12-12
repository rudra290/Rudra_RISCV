// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_rv64c;
    bit clk;
    logic reset = 1;
    always #5 clk = !clk;
    logic mem_write;
    logic [63:0] address, data;
    pl_riscv_cpu dut (.clk, .reset, .irq('0), .Ext_MemWrite(1'b0), .Ext_DataAdr('0),
                      .Ext_WriteData('0), .MemWrite(mem_write), .DataAdr(address),
                      .WriteData(data), .ReadData(), .PCW(), .Result(), .ALUResultW(),
                      .WriteDataW(), .fault_valid(), .fault_pc(), .fault_cause(), .fault_tval());

    localparam logic [63:0] ADDRESSES[5] = '{172, 184, 112, 136, 0};
    int stores, report;
    string path, waveform;
    initial begin
        if (!$value$plusargs("waveform=%s", waveform)) waveform = "Output/waveform.vcd";
        $dumpfile(waveform);
        $dumpvars(0, tb_rv64c);
        @(negedge clk);
        $readmemh("Output/rv64c_test.hex", dut.instrmem.instr_ram);
        reset = 0;
        repeat (400) begin
            @(negedge clk);
            if (mem_write) begin
                if (address !== ADDRESSES[stores] || data !== (stores == 4 ? 64'd1 : -64'd9))
                    $fatal(1, "Unexpected RV64C store %0d at %h with data %h", stores, address, data);
                stores++;
                if (stores == 5) break;
            end
        end
        if (stores != 5) $fatal(1, "RV64C program timed out after %0d stores", stores);
        if (!$value$plusargs("report=%s", path)) path = "results.txt";
        report = $fopen(path, "w");
        if (report == 0) $fatal(1, "Could not open %s", path);
        $fdisplay(report, "RV64C: mixed-width execution, link addresses and trap returns passed");
        $fclose(report);
        $display("PASS RV64C");
        $finish;
    end
endmodule
