// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

// Modified Booth multiply and restoring divide. Execute holds funct3 and word_op
// stable until acceptance; capture forwarded operands on the first edge.
module muldiv_unit import cpu_pkg::*; (
    input logic clk, request, accept,
    input funct3_t funct3,
    input logic word_op,
    input xword_t a, b,
    output logic done,
    output xword_t result
);
    typedef enum logic [1:0] {IDLE, RUN, DONE} state_t;
    state_t state;
    localparam funct3_t MUL = 0, MULH = 1, MULHU = 3, DIV = 4, REM = 6;
    localparam int COUNT_BITS = $clog2(XLEN);
    logic [COUNT_BITS-1:0] steps_left;
    xword_t lhs, rhs, lhs_mag, rhs_mag;
    logic lhs_negative, rhs_negative, negate;
    assign lhs_negative = (funct3 inside {DIV, REM}) &&
                          (word_op ? a[31] : a[XLEN-1]);
    assign rhs_negative = (funct3 inside {DIV, REM}) &&
                          (word_op ? b[31] : b[XLEN-1]);
    assign lhs = word_op ? {{(XLEN-32){lhs_negative}}, a[31:0]} : a;
    assign rhs = word_op ? {{(XLEN-32){rhs_negative}}, b[31:0]} : b;
    assign lhs_mag = lhs_negative ? -lhs : lhs;
    assign rhs_mag = rhs_negative ? -rhs : rhs;

    xword_t high, low, operand;
    // Four overlapping radix-4 digits consume one byte of low per cycle.
    // The extra accumulator bit keeps negative partial sums signed even
    // when the multiplicand is a full-width unsigned value.
    typedef logic signed [XLEN+8:0] partial_t;
    logic guard_bit, previous_bit, unsigned_correction;
    logic [8:0] window;
    partial_t multiplicand, partial [0:3], correction, accumulator, sum;
    logic [3:0] negative;
    // Keep the recoders quiet while division shifts the shared registers.
    assign window = state == RUN && !funct3[2] ? {low[7:0], previous_bit} : '0;
    assign multiplicand = partial_t'($signed({funct3 == MULH && operand[XLEN-1], operand}));
    assign accumulator = partial_t'($signed({guard_bit, high}));

    for (genvar i = 0; i < 4; i++) begin : gen_booth
        logic [2:0] digit;
        partial_t magnitude;
        assign digit = window[2*i +: 3];
        assign negative[i] = digit[2] && digit != 3'b111;
        always_comb begin
            case (digit)
                3'b001, 3'b010, 3'b101, 3'b110: magnitude = multiplicand;
                3'b011, 3'b100:                 magnitude = multiplicand <<< 1;
                default:                        magnitude = '0;
            endcase
        end
        // Invert before alignment. Add each two's-complement +1 in the
        // corresponding digit column instead of using four wide negators.
        assign partial[i] = (negative[i] ? ~magnitude : magnitude) <<< (2*i);
    end
    assign correction = partial_t'({negative[3], 1'b0, negative[2], 1'b0,
                                    negative[1], 1'b0, negative[0]});

    // Each compressor returns two aligned rows, with no carry propagation.
    function automatic logic [2*(XLEN+9)-1:0] compress(
        input partial_t x, y, z
    );
        partial_t carry;
        carry = (x & y) | ((x ^ y) & z);
        return {x ^ y ^ z, carry << 1};
    endfunction

    // Dadda row heights 6 -> 4 -> 3 -> 2, then one carry-propagate add.
    partial_t s4a, c4a, s4b, c4b, s3, c3, s2, c2;
    assign {s4a, c4a} = compress(partial[0], partial[1], accumulator);
    assign {s4b, c4b} = compress(partial[2], partial[3], correction);
    assign {s3, c3} = compress(s4a, c4a, s4b);
    assign {s2, c2} = compress(s3, c3, c4b);
    assign sum = s2 + c2;

    logic [XLEN:0] difference;
    // Clamp the shifting dividend during multiplication. The divisor input
    // already stays constant throughout RUN.
    assign difference = (funct3[2] ? {high, low[XLEN-1]} : '0) - {1'b0, operand};
    assign done = state == DONE;

    always_ff @(posedge clk) begin
        // Reset or trap entry withdraws the request and discards partial work.
        if (!request) state <= IDLE;
        else case (state)
            IDLE: begin
                if (!funct3[2]) begin
                    steps_left <= word_op ? COUNT_BITS'(3) : COUNT_BITS'(XLEN/8-1);
                    // Reuse the word inputs to clear unused upper bits for MULW.
                    operand <= rhs;
                    low <= lhs;
                    high <= '0;
                    guard_bit <= 0;
                    previous_bit <= 0;
                    unsigned_correction <= funct3 == MULHU && a[XLEN-1];
                    state <= RUN;
                end else if (rhs == 0) begin
                    low <= '1;     // quotient
                    high <= lhs;   // remainder
                    negate <= 0;
                    state <= DONE;
                end else begin
                    steps_left <= COUNT_BITS'(XLEN-1);
                    operand <= rhs_mag;
                    low <= lhs_mag;
                    high <= '0;
                    negate <= funct3 == REM ? lhs_negative : lhs_negative ^ rhs_negative;
                    state <= RUN;
                end
            end
            RUN: begin
                if (funct3[2]) begin
                    // Shift in a dividend bit, subtract if it fits, append the quotient bit.
                    high <= difference[XLEN] ? {high[XLEN-2:0], low[XLEN-1]} : difference[XLEN-1:0];
                    low <= {low[XLEN-2:0], !difference[XLEN]};
                end else begin
                    previous_bit <= low[7];
                    {guard_bit, high, low} <= {sum, low[XLEN-1:8]};
                end
                steps_left <= steps_left - 1'b1;
                if (steps_left == 0) state <= DONE;
            end
            DONE: if (accept) state <= IDLE;
            default: state <= IDLE;
        endcase
    end

    xword_t value;
    always_comb begin
        if (!funct3[2]) begin
            // Booth treats a as signed. For MULHU, restore b * 2^XLEN
            // when a's top bit was set. Low products need no correction.
            if (funct3 != MUL) value = unsigned_correction ? high + operand : high;
            else value = word_op ? low >> (XLEN-32) : low;
        end else begin
            value = funct3[2:1] == 2'b11 ? high : low;
            if (negate) value = -value;
        end
        result = word_op ? xword_t'($signed(value[31:0])) : value;
    end
endmodule
