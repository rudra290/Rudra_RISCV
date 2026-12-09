`timescale 1ns/1ns

// Radix-2 multiply and restoring divide. Execute holds funct3 and word_op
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
    localparam funct3_t MUL = 0, MULH = 1, MULHSU = 2, DIV = 4, REM = 6;
    localparam int COUNT_BITS = $clog2(XLEN);
    logic [COUNT_BITS-1:0] steps_left;
    xword_t lhs, rhs, lhs_mag, rhs_mag;
    logic lhs_negative, rhs_negative, negate;
    assign lhs_negative = (funct3 inside {MULH, MULHSU, DIV, REM}) &&
                          (word_op ? a[31] : a[XLEN-1]);
    assign rhs_negative = (funct3 inside {MULH, DIV, REM}) &&
                          (word_op ? b[31] : b[XLEN-1]);
    assign lhs = word_op ? {{(XLEN-32){lhs_negative}}, a[31:0]} : a;
    assign rhs = word_op ? {{(XLEN-32){rhs_negative}}, b[31:0]} : b;
    assign lhs_mag = lhs_negative ? -lhs : lhs;
    assign rhs_mag = rhs_negative ? -rhs : rhs;

    xword_t high, low, operand;
    logic [XLEN:0] sum, difference;
    assign sum = {1'b0, high} + {1'b0, (low[0] ? operand : '0)};
    assign difference = {high, low[XLEN-1]} - {1'b0, operand};
    assign done = state == DONE;

    always_ff @(posedge clk) begin
        // Reset or trap entry withdraws the request and discards partial work.
        if (!request) state <= IDLE;
        else case (state)
            IDLE: begin
                steps_left <= COUNT_BITS'(XLEN-1);
                operand <= rhs_mag;
                if (funct3[2] && rhs == 0) begin
                    low <= '1;     // quotient
                    high <= lhs;   // remainder
                    negate <= 0;
                    state <= DONE;
                end else begin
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
                    {high, low} <= {sum, low[XLEN-1:1]};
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
        if (!funct3[2] && funct3 != MUL) begin
            // Negating the full product carries into its high half when low is zero.
            value = negate ? ~high + xword_t'(low == 0) : high;
        end else begin
            value = funct3[2:1] == 2'b11 ? high : low;
            if (negate) value = -value;
        end
        result = word_op ? xword_t'($signed(value[31:0])) : value;
    end
endmodule
