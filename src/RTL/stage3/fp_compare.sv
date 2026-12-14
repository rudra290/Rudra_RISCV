// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module fp_compare import cpu_pkg::*; (
    input fp_op_t op,
    input funct3_t funct3,
    input logic dbl,
    input xword_t a, b,
    output xword_t result,
    output logic invalid
);
    // Align sign bits so both formats share one magnitude comparator.
    xword_t x, y;
    logic [62:0] infinity;
    logic nan_a, nan_b, signaling_a, signaling_b, both_zero, equal, less;
    assign x = dbl ? a : {a[31:0], 32'b0};
    assign y = dbl ? b : {b[31:0], 32'b0};
    assign infinity = dbl ? 63'h7ff0_0000_0000_0000 : 63'h7f80_0000_0000_0000;
    assign nan_a = x[62:0] > infinity;
    assign nan_b = y[62:0] > infinity;
    assign signaling_a = nan_a && !(dbl ? x[51] : x[54]);
    assign signaling_b = nan_b && !(dbl ? y[51] : y[54]);

    // Min/max order -0 before +0. Comparisons instead treat both zeros as equal.
    assign less = x[63] != y[63] ? x[63] :
                  x[63] ? x[62:0] > y[62:0] : x[62:0] < y[62:0];
    assign both_zero = x[62:0] == 0 && y[62:0] == 0;
    assign equal = x == y || both_zero;

    always_comb begin
        logic sign;
        sign = y[63];
        result = '0;
        invalid = 0;
        case (op)
            FP_SIGN: begin
                if (funct3 == 1) sign = !y[63];
                if (funct3 == 2) sign = x[63] ^ y[63];
                result = dbl ? {sign, x[62:0]} : box_s({sign, x[62:32]});
            end
            FP_MINMAX: begin
                invalid = signaling_a || signaling_b;
                if (nan_a && nan_b) result = dbl ? QNAN_D : QNAN_S;
                else if (nan_a) result = b;
                else if (nan_b) result = a;
                else result = (less ^ funct3[0]) ? a : b;
            end
            FP_COMPARE: begin
                if (nan_a || nan_b)
                    invalid = funct3 != 3'd2 || signaling_a || signaling_b;
                else case (funct3)
                    3'd0: result[0] = less || equal;
                    3'd1: result[0] = less && !both_zero;
                    3'd2: result[0] = equal;
                    default: ;
                endcase
            end
            FP_CLASS: begin
                if (nan_a) result[signaling_a ? 8 : 9] = 1;
                else if (x[62:0] == infinity) result[x[63] ? 0 : 7] = 1;
                else if (x[62:0] == 0) result[x[63] ? 3 : 4] = 1;
                else if ((x[62:0] & infinity) == 0) result[x[63] ? 2 : 5] = 1;
                else result[x[63] ? 1 : 6] = 1;
            end
            default: ;
        endcase
    end
endmodule
