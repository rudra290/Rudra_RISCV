// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
// Combinational doubleword memory fixture for bare-core tests.
module tb_tl_data import tl_pkg::*; (
    input tl_h2d_t req,
    output tl_d2h_t rsp,
    input logic [63:0] data,
    output logic store,
    output logic [63:0] address, value
);
    assign address = req.a.address;
    assign value = req.a.data;
    assign store = req.a_valid && req.d_ready && req.a.opcode == PutFullData;
    assign rsp.a_ready = req.d_ready;
    assign rsp.d_valid = req.a_valid;
    assign rsp.d = reply(req.a, data, 0);
endmodule
