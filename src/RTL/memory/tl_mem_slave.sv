// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
// Shared ROM/RAM adapter. Storage sees one byte-enable pulse per accepted Put.
module tl_mem_slave import tl_pkg::*; #(
    parameter bit READ_ONLY = 0,
    parameter int unsigned LATENCY = 1
) (
    input logic clk, reset,
    input tl_h2d_t req,
    output tl_d2h_t rsp,
    input logic mapped,
    input logic [63:0] data,
    output logic [7:0] write_mask
);
    logic [7:0] mask;
    logic denied;
    assign mask = lanes(req.a.size, req.a.address[2:0]);
    assign denied = !mapped || req.a.corrupt || req.a.param != 0 ||
                    !aligned(req.a.size, req.a.address[2:0]) ||
                    !(req.a.opcode inside {Get, PutFullData, PutPartialData}) ||
                    (READ_ONLY && req.a.opcode != Get) ||
                    (req.a.opcode == PutPartialData ? |(req.a.mask & ~mask) : req.a.mask != mask);
    assign write_mask = !reset && req.a_valid && rsp.a_ready && !denied &&
                        req.a.opcode != Get ? req.a.mask : '0;

    // Elastic stages retain responses during D backpressure. LATENCY=0
    // couples both handshakes and permits a same-cycle reply.
    if (LATENCY == 0) begin : combinational
        // Keep the same port list when no response registers are generated.
        logic unused_clk;
        assign unused_clk = clk;
    end
    logic valid [0:LATENCY], ready [0:LATENCY];
    d_t payload [0:LATENCY];
    assign valid[0] = req.a_valid && !reset;
    assign payload[0] = reply(req.a, denied || req.a.opcode != Get ? '0 : data, denied);
    assign rsp.a_ready = ready[0] && !reset;
    for (genvar i = 0; i < LATENCY; i++) begin : pipe
        fifo #(.T(d_t)) stage (
            .clk, .flush(reset), .in_valid(valid[i]), .in_ready(ready[i]), .in_data(payload[i]),
            .out_valid(valid[i+1]), .out_ready(ready[i+1]), .out_data(payload[i+1]));
    end
    assign ready[LATENCY] = req.d_ready;
    assign rsp.d_valid = valid[LATENCY] && !reset;
    assign rsp.d = payload[LATENCY];
endmodule
