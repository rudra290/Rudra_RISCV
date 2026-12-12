// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
// Single-cycle RV64F operations that inspect binary32 values without rounding.
module fp_compare import cpu_pkg::*; (
    input fp_op_t op,
    input funct3_t funct3,
    input logic [31:0] a, b,
    output logic [31:0] result,
    output logic invalid
);
    logic nan_a, nan_b, signaling_a, signaling_b, both_zero, equal, less;
    assign nan_a = a[30:0] > 31'h7f800000;
    assign nan_b = b[30:0] > 31'h7f800000;
    assign signaling_a = nan_a && !a[22];
    assign signaling_b = nan_b && !b[22];

    // Min/max order -0 before +0. Comparisons instead treat both zeros as equal.
    assign less = a[31] != b[31] ? a[31] :
                  a[31] ? a[30:0] > b[30:0] : a[30:0] < b[30:0];
    assign both_zero = a[30:0] == 0 && b[30:0] == 0;
    assign equal = a == b || both_zero;

    always_comb begin
        result = '0;
        invalid = 0;
        case (op)
            FP_MINMAX: begin
                invalid = signaling_a || signaling_b;
                if (nan_a && nan_b) result = 32'h7fc00000;
                else if (nan_a) result = b;
                else if (nan_b) result = a;
                else result = (less ^ funct3[0]) ? a : b;
            end
            FP_COMPARE: begin
                if (nan_a || nan_b)
                    invalid = funct3 != 3'd2 || signaling_a || signaling_b;
                else case (funct3)
                    3'd0: result[0] = less || equal; // FLE
                    3'd1: result[0] = less && !both_zero; // FLT
                    3'd2: result[0] = equal; // FEQ
                    default: ;
                endcase
            end
            FP_CLASS: begin
                if (nan_a) result[signaling_a ? 8 : 9] = 1;
                else if (a[30:23] == 8'hff) result[a[31] ? 0 : 7] = 1; // infinity
                else if (a[30:0] == 0) result[a[31] ? 3 : 4] = 1;
                else if (a[30:23] == 0) result[a[31] ? 2 : 5] = 1; // subnormal
                else result[a[31] ? 1 : 6] = 1;
            end
            default: ;
        endcase
    end
endmodule
