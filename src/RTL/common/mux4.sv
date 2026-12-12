// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module mux4 #(parameter int WIDTH = 8) (
    input logic [WIDTH-1:0] d0, d1, d2, d3,
    input logic [1:0] sel,
    output logic [WIDTH-1:0] y
);
    assign y = sel[1] ? (sel[0] ? d3 : d2) : (sel[0] ? d1 : d0);
endmodule
