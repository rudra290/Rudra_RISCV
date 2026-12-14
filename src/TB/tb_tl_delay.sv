// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
// Simulation-only memory responder. Each source has its own return timer
// so younger Get responses can overtake older ones.
module tb_tl_delay import tl_pkg::*; (
    input logic clk, reset,
    input int delay_cycles, // -1 random latency, -2 also throttle channel A
    input tl_h2d_t req,
    output tl_d2h_t rsp,
    input logic [63:0] data,
    input logic mapped
);
    d_t saved [8];
    int timer [8];
    logic [7:0] busy;
    logic grant;
    always_comb begin
        rsp.a_ready = !reset && (delay_cycles != -2 || grant);
        rsp.d_valid = delay_cycles == 0 && req.a_valid;
        rsp.d = reply(req.a, data, !mapped);
        for (int i = 0; i < 8; i++) begin
            if (busy[i] && timer[i] == 0) begin
                rsp.d_valid = 1;
                rsp.d = saved[i];
            end
        end
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            busy <= 0;
            grant <= 0;
        end else begin
            grant <= $urandom_range(2) != 0;
            for (int i = 0; i < 8; i++)
                if (busy[i] && timer[i] > 0) timer[i] <= timer[i]-1;
            if (req.a_valid && rsp.a_ready) begin
                assert (!busy[req.a.source]);
                assert (aligned(req.a.size, req.a.address[2:0]));
                assert (req.a.mask == lanes(req.a.size, req.a.address[2:0]));
                if (delay_cycles != 0) begin
                    busy[req.a.source] <= 1;
                    saved[req.a.source] <= reply(req.a, data, !mapped);
                    timer[req.a.source] <= delay_cycles < 0 ? $urandom_range(19) : delay_cycles-1;
                end
            end
            if (rsp.d_valid && req.d_ready) busy[rsp.d.source] <= 0;
        end
    end
endmodule
