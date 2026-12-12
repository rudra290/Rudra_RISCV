// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module reset_ff #(
    parameter int WIDTH = 64,
    parameter logic [WIDTH-1:0] RESET_VALUE = 0
) (
    input logic clk, rst, clr,
    input logic [WIDTH-1:0] d,
    // Power-up value is observable before the first clock.
    /* verilator lint_off PROCASSINIT */
    output logic [WIDTH-1:0] q = RESET_VALUE
    /* verilator lint_on PROCASSINIT */
);
    always_ff @(posedge clk) begin
        if (rst) q <= RESET_VALUE;
        else if (!clr) q <= d;
    end
endmodule
