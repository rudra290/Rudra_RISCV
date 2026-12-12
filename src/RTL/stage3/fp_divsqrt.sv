// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
// Radix-2 binary32 division and square root. Execute holds the operation
// until acceptance. Withdrawing request discards all partial work.
module fp_divsqrt (
    input logic clk, reset, request, accept, sqrt_op,
    input logic [31:0] a, b,
    output logic ready, sign, nan, inf, invalid, divide_zero,
    output logic signed [9:0] exponent,
    output logic [26:0] significand
);
    typedef enum logic [1:0] {IDLE, NORMALIZE, RUN, DONE} state_t;
    state_t state;
    logic [26:0] remainder;
    logic [24:0] operand;
    logic [25:0] digits;
    logic [4:0] steps;
    logic signed [9:0] divisor_exp;
    logic zero_a, zero_b, inf_a, inf_b, nan_a, nan_b, invalid_op;

    assign zero_a = a[30:0] == 0;
    assign zero_b = !sqrt_op && b[30:0] == 0;
    assign inf_a = a[30:0] == 31'h7f800000;
    assign inf_b = !sqrt_op && b[30:0] == 31'h7f800000;
    assign nan_a = a[30:0] > 31'h7f800000;
    assign nan_b = !sqrt_op && b[30:0] > 31'h7f800000;
    assign invalid_op = (nan_a && !a[22]) || (nan_b && !b[22]) ||
                        (sqrt_op && a[31] && !zero_a && !nan_a) ||
                        (zero_a && zero_b) || (inf_a && inf_b);

    // Each step appends one bit. Division tries the fixed divisor. Square
    // root brings down a radicand pair and tries (4 * partial_root + 1).
    logic [27:0] dividend, trial;
    logic [26:0] residue;
    logic signed [28:0] difference;
    assign dividend = sqrt_op ? {remainder[25:0], operand[24:23]} : {1'b0, remainder};
    assign trial = sqrt_op ? {1'b0, digits[24:0], 2'b01} : {3'b0, operand};
    assign difference = {1'b0, dividend} - {1'b0, trial};
    assign residue = difference < 0 ? dividend[26:0] : difference[26:0];
    assign ready = state == DONE;
    // 24 significant bits, guard, round and the exact nonzero remainder.
    assign significand = {digits, |remainder};

    always_ff @(posedge clk) begin
        if (reset || !request) state <= IDLE;
        else case (state)
            IDLE: begin
                sign <= sqrt_op ? a[31] : a[31] ^ b[31];
                invalid <= invalid_op;
                nan <= invalid_op || nan_a || nan_b;
                inf <= inf_a || zero_b;
                divide_zero <= zero_b && !(zero_a || inf_a || nan_a);
                digits <= '0;
                exponent <= a[30:23] == 0 ? 10'sd1 : $signed({2'b0, a[30:23]});
                divisor_exp <= b[30:23] == 0 ? 10'sd1 : $signed({2'b0, b[30:23]});
                if (invalid_op || nan_a || nan_b || zero_a || zero_b || inf_a || inf_b) begin
                    remainder <= '0;
                    state <= DONE;
                end else begin
                    remainder <= {3'b0, a[30:23] != 0, a[22:0]};
                    operand <= {1'b0, b[30:23] != 0, b[22:0]};
                    state <= NORMALIZE;
                end
            end
            NORMALIZE: begin
                // Reuse the working registers for subnormal inputs.
                if (!remainder[23]) begin
                    remainder <= remainder << 1;
                    exponent <= exponent - 10'sd1;
                end
                if (!sqrt_op && !operand[23]) begin
                    operand <= operand << 1;
                    divisor_exp <= divisor_exp - 10'sd1;
                end
                if (remainder[23] && (sqrt_op || operand[23])) begin
                    steps <= 25;
                    state <= RUN;
                    if (sqrt_op) begin
                        // An odd unbiased exponent doubles the radicand.
                        operand <= exponent[0] ? {1'b0, remainder[23:0]} : {remainder[23:0], 1'b0};
                        exponent <= (exponent + 10'sd127) >>> 1;
                        remainder <= '0;
                    end else if (remainder[23:0] < operand[23:0]) begin
                        remainder <= remainder << 1;
                        exponent <= exponent - divisor_exp + 10'sd126;
                    end else exponent <= exponent - divisor_exp + 10'sd127;
                end
            end
            RUN: begin
                digits <= {digits[24:0], !difference[28]};
                if (sqrt_op) operand <= operand << 2;
                remainder <= sqrt_op ? residue : {residue[25:0], 1'b0};
                steps <= steps - 1'b1;
                if (steps == 0) state <= DONE;
            end
            DONE: if (accept) state <= IDLE;
            default: state <= IDLE;
        endcase
    end
endmodule
