// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module fp_compare_checks import cpu_pkg::*; #(parameter bit DOUBLE = 0) (output bit done, output int count);
    fp_op_t op;
    funct3_t funct3;
    xword_t a, b, result;
    logic invalid;
    fp_compare dut (.dbl(DOUBLE), .*);

    // Numeric entries are sorted, including -0 before +0. Use table indices
    // for ordering and explicit FCLASS masks for NaN and zero handling.
    typedef struct packed { logic [31:0] bits; logic [9:0] mask; } sample_t;
    localparam sample_t VALUES[20] = '{
        '{32'hff800000, 10'h001}, '{32'hff7fffff, 10'h002},
        '{32'hc0000000, 10'h002}, '{32'hbf800000, 10'h002},
        '{32'h80800000, 10'h002}, '{32'h807fffff, 10'h004},
        '{32'h80000001, 10'h004}, '{32'h80000000, 10'h008},
        '{32'h00000000, 10'h010}, '{32'h00000001, 10'h020},
        '{32'h007fffff, 10'h020}, '{32'h00800000, 10'h040},
        '{32'h3f800000, 10'h040}, '{32'h40000000, 10'h040},
        '{32'h7f7fffff, 10'h040}, '{32'h7f800000, 10'h080},
        '{32'h7f800001, 10'h100}, '{32'hffbfffff, 10'h100},
        '{32'h7fc00001, 10'h200}, '{32'hffffffff, 10'h200}
    };

    // Same ordering and class masks at both precisions.
    localparam xword_t DOUBLES[20] = '{
        64'hfff0000000000000, 64'hffefffffffffffff, 64'hc000000000000000, 64'hbff0000000000000,
        64'h8010000000000000, 64'h800fffffffffffff, 64'h8000000000000001, 64'h8000000000000000,
        0, 1, 64'h000fffffffffffff, 64'h0010000000000000,
        64'h3ff0000000000000, 64'h4000000000000000, 64'h7fefffffffffffff, 64'h7ff0000000000000,
        64'h7ff0000000000001, 64'hfff7ffffffffffff, 64'h7ff8000000000001, 64'hffffffffffffffff
    };

    task automatic check(input fp_op_t operation, input funct3_t fn,
                         input xword_t expected, input bit nv);
        op = operation;
        funct3 = fn;
        #1;
        if (result !== expected || invalid !== nv)
            $fatal(1, "op=%d fn=%d a=%h b=%h: result/NV %h/%b expected %h/%b",
                   op, funct3, a, b, result, invalid, expected, nv);
        count++;
    endtask

    initial begin
        bit nan_a, nan_b, unordered, signaling, zeros;
        xword_t minimum, maximum;
        count = 0;
        foreach (VALUES[i]) begin
            a = DOUBLE ? DOUBLES[i] : box_s(VALUES[i].bits);
            b = DOUBLE ? DOUBLES[16] : box_s(32'h7f800001); // FCLASS must ignore a signaling second input.
            check(FP_CLASS, 1, 64'(VALUES[i].mask), 0);
            foreach (VALUES[j]) begin
                b = DOUBLE ? DOUBLES[j] : box_s(VALUES[j].bits);
                nan_a = |VALUES[i].mask[9:8];
                nan_b = |VALUES[j].mask[9:8];
                unordered = nan_a || nan_b;
                signaling = VALUES[i].mask[8] || VALUES[j].mask[8];
                zeros = (|VALUES[i].mask[4:3]) && (|VALUES[j].mask[4:3]);
                minimum = i < j ? a : b;
                maximum = i > j ? a : b;
                if (unordered) begin
                    minimum = nan_a && nan_b ? (DOUBLE ? QNAN_D : QNAN_S) : nan_a ? b : a;
                    maximum = minimum;
                end
                check(FP_MINMAX, 0, minimum, signaling);
                check(FP_MINMAX, 1, maximum, signaling);
                check(FP_COMPARE, 2, 64'(!unordered && (i == j || zeros)), signaling);
                check(FP_COMPARE, 1, 64'(!unordered && i < j && !zeros), unordered);
                check(FP_COMPARE, 0, 64'(!unordered && (i <= j || zeros)), unordered);
            end
        end
        done = 1;
    end
endmodule
