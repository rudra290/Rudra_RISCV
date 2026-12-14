// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
// Execute holds the operation until acceptance. Withdrawing request cancels it.
module fp_divsqrt import cpu_pkg::*; (
    input logic clk, reset, request, accept, sqrt_op, dbl,
    input fp_value_t a, b,
    output logic ready, sign, nan, inf, invalid, divide_zero,
    output fp_exp_t exponent,
    output logic [55:0] significand
);
    typedef enum logic [1:0] {IDLE, NORMALIZE, RUN, DONE} state_t;
    state_t state;
    logic [57:0] remainder;
    logic [53:0] operand;
    logic [54:0] digits;
    logic [5:0] steps;
    fp_exp_t divisor_exp;
    logic invalid_op, special;
    assign invalid_op = a.snan || (sqrt_op ? (a.sign && !a.zero && !a.nan) :
                        (b.snan || (a.zero && b.zero) || (a.inf && b.inf)));
    assign special = invalid_op || a.nan || a.zero || a.inf ||
                     (!sqrt_op && (b.nan || b.zero || b.inf));

    // Non-restoring radix 2. A negative remainder adds the divisor on the
    // next step. Root steps bring down a pair and subtract 4Q+1 or add 4Q+3.
    logic negative, subtract;
    logic [57:0] shifted, trial, next_rem;
    assign negative = remainder[57];
    assign ready = state == DONE;
    always_comb begin
        subtract = !negative;
        shifted = sqrt_op ? {remainder[55:0], operand[53:52]} : remainder << 1;
        trial = sqrt_op ? {1'b0, digits, negative, 1'b1} : {4'b0, operand};
        if (ready) begin
            // One final correction gives the exact sticky bit.
            subtract = 0;
            shifted = remainder;
            trial = negative ? (sqrt_op ? {2'b0, digits, 1'b1} : {4'b0, operand}) : '0;
        end
    end
    assign next_rem = shifted + (trial ^ {58{subtract}}) + 58'(subtract);
    assign significand = dbl ? {digits, |next_rem} : {digits[25:0], |next_rem, 29'b0};

    always_ff @(posedge clk) begin
        if (reset || !request) state <= IDLE;
        else case (state)
            IDLE: begin
                sign <= sqrt_op ? a.sign : a.sign ^ b.sign;
                invalid <= invalid_op;
                nan <= invalid_op || a.nan || (!sqrt_op && b.nan);
                inf <= a.inf || (!sqrt_op && b.zero);
                divide_zero <= !sqrt_op && b.zero && !(a.zero || a.inf || a.nan);
                digits <= '0;
                exponent <= a.exponent;
                divisor_exp <= b.exponent;
                remainder <= special ? '0 : {5'b0, a.sig};
                operand <= {1'b0, b.sig};
                state <= special ? DONE : NORMALIZE;
            end
            NORMALIZE: begin
                if (!remainder[52]) begin
                    remainder <= remainder << 1;
                    exponent <= exponent - 13'sd1;
                end
                if (!sqrt_op && !operand[52]) begin
                    operand <= operand << 1;
                    divisor_exp <= divisor_exp - 13'sd1;
                end
                if (remainder[52] && (sqrt_op || operand[52])) begin
                    steps <= dbl ? 54 : 25; // precision plus guard and round
                    state <= RUN;
                    if (sqrt_op) begin
                        operand <= exponent[0] ? {remainder[52:0], 1'b0} : {1'b0, remainder[52:0]};
                        exponent <= exponent >>> 1;
                        remainder <= '0;
                    end else begin
                        // Double the divisor to compensate for the first R << 1.
                        operand <= operand << 1;
                        if (remainder[52:0] < operand[52:0]) begin
                            remainder <= remainder << 1;
                            exponent <= exponent - divisor_exp - 13'sd1;
                        end else exponent <= exponent - divisor_exp;
                    end
                end
            end
            RUN: begin
                digits <= {digits[53:0], !next_rem[57]};
                if (sqrt_op) operand <= operand << 2;
                remainder <= next_rem;
                steps <= steps - 1'b1;
                if (steps == 0) state <= DONE;
            end
            DONE: if (accept) state <= IDLE;
            default: state <= IDLE;
        endcase
    end
endmodule
