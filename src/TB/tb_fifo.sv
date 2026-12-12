// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module fifo_checker #(parameter int DEPTH = 1) (output bit done);
    typedef logic [15:0] item_t;
    item_t model[$], in_data, out_data;
    bit clk, flush, in_valid, out_ready;
    logic out_valid, in_ready;

    fifo #(.T(item_t), .DEPTH(DEPTH)) dut (.*);

    task automatic cycle(bit send, bit receive, bit clear);
        item_t expected;
        {in_valid, out_ready, flush} = {send, receive, clear};
        in_data++;
        #1;
        expected = model.size() != 0 ? model[0] : '0;
        if (out_valid !== (model.size() != 0) || out_data !== expected ||
            in_ready !== (model.size() < DEPTH || receive))
            $fatal(1, "FIFO depth %0d occupancy %0d head %h expected %h",
                   DEPTH, model.size(), out_data, expected);
        if (clear) model.delete();
        else begin
            if (receive && out_valid) void'(model.pop_front());
            if (send && in_ready) model.push_back(in_data);
        end
        clk = 1;
        #1;
        clk = 0;
    endtask

    initial begin
        in_data = '0;
        repeat (DEPTH+1) cycle(1, 0, 0);  // Fill, then attempt a blocked push.
        repeat (DEPTH*3) cycle(1, 1, 0);  // Replace at full occupancy and wrap.
        cycle(1, 1, 1);
        repeat (500) cycle(1'($urandom), 1'($urandom), $urandom_range(15) == 0);
        repeat (DEPTH+1) cycle(0, 1, 0);
        done = 1;
    end
endmodule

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
