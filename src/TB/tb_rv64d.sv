// SPDX-License-Identifier: BSD-3-Clause
`timescale 1ns/1ns

// Reuse the FP pipeline, comparison, trap and core test harness.
module tb_rv64d;
    tb_rv64f #(.DOUBLE(1)) checks();
endmodule
