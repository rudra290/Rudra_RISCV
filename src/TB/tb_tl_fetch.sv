// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_tl_fetch (output bit done);
    import tl_pkg::*;
    bit clk, reset = 1, stall = 1, redirect;
    always #5 clk = !clk;
    tl_h2d_t req;
    tl_d2h_t rsp;
    logic valid;
    cpu_pkg::fetch_t item;
    fetch_stage dut (.clk, .reset, .StallF(stall), .redirect, .redirect_target(64'h102),
        .i_req(req), .i_rsp(rsp), .bpu_update('0), .fetch_valid(valid), .fetch_data(item));

    task automatic accept_read(input logic [63:0] addr, output a_t accepted);
        while (!req.a_valid) @(negedge clk);
        assert (req.a.address == addr && req.a.opcode == Get && req.a.mask == '1);
        accepted = req.a;
        rsp.a_ready = 1;
        @(negedge clk);
        rsp.a_ready = 0;
    endtask
    task automatic respond(input a_t a, input logic [63:0] data, input bit denied);
        rsp.d = reply(a, data, denied);
        rsp.d_valid = 1;
        @(negedge clk);
        assert (req.d_ready);
        rsp.d_valid = 0;
    endtask

    a_t first, wrong_path, reads[4];
    initial begin
        rsp = '0;
        @(negedge clk);
        reset = 0;
        @(negedge clk);
        accept_read(0, first);
        respond(first, 64'h0001_0001_0001_0001, 0);
        repeat (5) @(negedge clk);
        assert (valid && item.pc == 0 && dut.buffer.ring.count == 4);
        accept_read(8, wrong_path);
        redirect = 1;
        @(negedge clk);
        redirect = 0;
        stall = 0;
        assert (!valid);
        respond(wrong_path, 0, 1);
        accept_read('h100, first);
        respond(first, 64'h0001_12300093_0001, 0);
        @(negedge clk);
        assert (valid && item.pc == 'h102 && item.instr == 'h12300093 && !item.fetch_fault);
        @(negedge clk);
        assert (!item.fault_upper && item.pred == '0);
        assert (valid && item.pc == 'h106 && item.pc4 == 'h108);
        // All IDs in flight. Accept in order and respond in reverse.
        stall = 1;
        for (int j = 0; j < 4; j++) accept_read(64'h108 + 64'(j*8), reads[j]);
        assert (!req.a_valid);
        for (int j = 3; j >= 0; j--) respond(reads[j], 64'h00000013_00000013, 0);
        stall = 0;
        for (int j = 0; j < 8; j++) begin
            @(negedge clk);
            assert (valid && item.pc == 64'h108 + 64'(j*4) && item.instr == 32'h13);
        end
        for (int j = 0; j < 4; j++) accept_read(64'h128 + 64'(j*8), reads[j]);
        redirect = 1;
        repeat (2) @(negedge clk);
        redirect = 0;
        for (int j = 3; j >= 0; j--) begin
            respond(reads[j], 0, 1);
            assert (!valid);
        end
        accept_read('h100, first);
        respond(first, 64'h0001_12300093_0001, 0);
        @(negedge clk);
        assert (valid && item.pc == 'h102 && !item.fetch_fault);
        $display("PASS FIFO, reordered responses and redirects with all IDs pending");
        done = 1;
    end
    initial #2000 if (!done) $fatal(1, "Fetch timeout");
endmodule
