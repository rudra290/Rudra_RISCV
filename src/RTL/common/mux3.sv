// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module mux3 #(parameter int WIDTH = 8) (
    input logic [WIDTH-1:0] d0, d1, d2,
    input logic [1:0] sel,
    output logic [WIDTH-1:0] y
);
    assign y = sel[1] ? d2: (sel[0] ? d1 : d0);
endmodule
