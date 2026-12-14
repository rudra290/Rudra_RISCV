// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_tl_xbar (output bit done);
    import tl_pkg::*;
    bit clk, reset = 1;
    always #5 clk = !clk;
    tl_h2d_t i_req, d_req, rom_req, ram_req;
    tl_d2h_t i_rsp, d_rsp, rom_rsp, ram_rsp;
    tl_interconnect #(.UNIFIED(1)) dut (.*);

    initial begin
        i_req = '0;
        d_req = '0;
        rom_rsp = '0;
        ram_rsp = '0;
        @(negedge clk);
        reset = 0;
        i_req.a_valid = 1;
        d_req.a_valid = 1;
        d_req.a.source = DATA_ID;
        rom_rsp.a_ready = 1;
        ram_rsp.a_ready = 1;
        #1;
        assert (i_rsp.a_ready && !d_rsp.a_ready && rom_req.a.source == 0);
        @(negedge clk);
        i_req.a.source = 1;
        #1;
        assert (!i_rsp.a_ready && d_rsp.a_ready && rom_req.a.source == DATA_ID);
        @(negedge clk);
        // Concurrent requests to different slaves and replies in reverse order.
        d_req.a.address = 64'h10000000;
        d_req.a.source = 5;
        ram_rsp.d_valid = 1;
        ram_rsp.d.source = 2;
        rom_rsp.d_valid = 1;
        rom_rsp.d.source = DATA_ID;
        i_req.d_ready = 1;
        #1;
        assert (rom_req.a_valid && ram_req.a_valid);
        assert (i_rsp.a_ready && d_rsp.a_ready && ram_req.a.source == 5 && rom_req.a.source == 1);
        assert (i_rsp.d_valid && d_rsp.d_valid && i_rsp.d.source == 2 && d_rsp.d.source == DATA_ID);
        assert (ram_req.d_ready && !rom_req.d_ready);
        @(negedge clk);
        ram_rsp.d.source = 5;
        d_req.d_ready = 1;
        #1;
        assert (rom_req.d_ready && !ram_req.d_ready);
        @(negedge clk);
        rom_rsp.d_valid = 0;
        #1;
        assert (ram_req.d_ready && d_rsp.d_valid && d_rsp.d.source == 5);
        $display("PASS crossbar arbitration and concurrent routing");
        done = 1;
    end
endmodule
