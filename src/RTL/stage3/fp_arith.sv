// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
// Common four-cycle binary32 pipeline. The memory stage accepts one result
// per cycle, so only input dependencies and instruction ordering stall issue.
module fp_arith import cpu_pkg::*; #(parameter bit SEQUENTIAL_PC = 0) (
    input logic clk, reset, issue, iterative_request,
    output logic iterative_ready,
    input fp_op_t op,
    input xword_t a,
    input logic [31:0] b, c,
    input funct3_t rm,
    input reg_id_t rd, rs1, rs2, rs3,
    input xword_t pc,
    output logic busy, dependency, done,
    output reg_tag_t result_rd,
    output xword_t result_pc,
    output xword_t result,
    output logic [4:0] flags
);
    localparam funct3_t RNE = 0, RTZ = 1, RDN = 2, RUP = 3, RMM = 4;
    typedef logic signed [9:0] exp_t;
    typedef struct packed {
        reg_tag_t rd;
        logic from_int, word_fmt, unsigned_fmt;
        funct3_t rm;
        logic nan, inf, inf_sign, invalid, divide_zero;
    } info_t;
    typedef struct packed {
        info_t info;
        logic p_sign, z_sign;
        exp_t p_exp, z_exp;
        logic [47:0] product;
        logic [23:0] addend;
    } terms_t;
    typedef struct packed {
        info_t info;
        logic fixed_sign, shifted_sign;
        exp_t exponent;
        logic [47:0] fixed_sig;
        logic [65:0] shifted_sig;
    } aligned_t;
    typedef struct packed {
        info_t info;
        logic sign;
        exp_t exponent;
        xword_t magnitude;
        logic int_inexact;
    } sum_t;

    terms_t terms, terms_next;
    aligned_t aligned, aligned_next;
    sum_t sum, sum_next;
    logic [3:0] valid;
    assign busy = |valid;
    assign done = valid[3];

    function automatic logic reads(input reg_tag_t dest);
        // Conversions use rs2 as a format selector. Only x0 is hardwired.
        if (op == FP_FROM_INT) return !dest.fp && dest.index != 0 && rs1 == dest.index;
        return dest.fp && (rs1 == dest.index || (!(op inside {FP_TO_INT, FP_SQRT}) && rs2 == dest.index) ||
                           (fp_fused(op) && rs3 == dest.index));
    endfunction
    assign dependency = (valid[0] && reads(terms.info.rd)) ||
                        (valid[1] && reads(aligned.info.rd)) ||
                        (valid[2] && reads(sum.info.rd)) ||
                        (valid[3] && reads(result_rd));

    logic iter_sign, iter_nan, iter_inf, iter_invalid, iter_divide_zero;
    exp_t iter_exponent;
    logic [26:0] iter_sig;
    fp_divsqrt iterative (
        .clk, .reset, .request(iterative_request), .accept(issue), .sqrt_op(op == FP_SQRT),
        .a(a[31:0]), .b, .ready(iterative_ready), .sign(iter_sign), .nan(iter_nan),
        .inf(iter_inf), .invalid(iter_invalid), .divide_zero(iter_divide_zero),
        .exponent(iter_exponent), .significand(iter_sig));

    // Stage 1. Express addition as a * 1 + b. For plain multiplication the
    // synthetic zero addend has the product's sign to preserve signed zero.
    function automatic exp_t exponent_of(input logic [7:0] field);
        return field == 0 ? 10'sd1 : exp_t'({2'b0, field});
    endfunction

    always_comb begin
        logic simple_add, p_sign, z_sign;
        logic [31:0] y, z;
        logic nan_a, nan_y, nan_z, inf_a, inf_y, inf_z, inf_product;
        logic [23:0] sig_a, sig_y;
        logic invalid_product, invalid_sum, negative;
        xword_t integer_bits;
        simple_add = op inside {FP_ADD, FP_SUB};
        y = simple_add ? 32'h3f800000 : b;
        p_sign = a[31] ^ y[31] ^ (op inside {FP_NMSUB, FP_NMADD});
        z = simple_add ? b : (op == FP_MUL ? {p_sign, 31'b0} : c);
        z_sign = z[31] ^ (op inside {FP_SUB, FP_MSUB, FP_NMADD});

        nan_a = a[30:0] > 31'h7f800000;
        nan_y = y[30:0] > 31'h7f800000;
        nan_z = z[30:0] > 31'h7f800000;
        inf_a = a[30:0] == 31'h7f800000;
        inf_y = y[30:0] == 31'h7f800000;
        inf_z = z[30:0] == 31'h7f800000;
        // Infinity times zero raises NV even with a quiet NaN addend.
        invalid_product = (inf_a && y[30:0] == 0) || (inf_y && a[30:0] == 0);
        inf_product = (inf_a || inf_y) && !nan_a && !nan_y && !invalid_product;
        invalid_sum = inf_product && inf_z && p_sign != z_sign;

        terms_next.info.rd = {op != FP_TO_INT, rd};
        terms_next.info.from_int = op == FP_FROM_INT;
        terms_next.info.word_fmt = !rs2[1];
        terms_next.info.unsigned_fmt = rs2[0];
        terms_next.info.rm = rm;
        terms_next.info.divide_zero = 0;
        terms_next.info.invalid = invalid_product || invalid_sum ||
                                  (nan_a && !a[22]) || (nan_y && !y[22]) || (nan_z && !z[22]);
        terms_next.info.nan = nan_a || nan_y || nan_z || terms_next.info.invalid;
        terms_next.info.inf = inf_product || inf_z;
        terms_next.info.inf_sign = inf_product ? p_sign : z_sign;
        terms_next.p_sign = p_sign;
        terms_next.z_sign = z_sign;
        sig_a = {a[30:23] != 0, a[22:0]};
        sig_y = {y[30:23] != 0, y[22:0]};
        terms_next.product = sig_a * sig_y;
        terms_next.addend = {z[30:23] != 0, z[22:0]};
        // Bit 47 is one place above the product of the two hidden bits.
        // A zero product must never shift a nonzero addend out of range.
        terms_next.p_exp = (sig_a == 0 || sig_y == 0) ? 10'sd1 :
                           exponent_of(a[30:23]) + exponent_of(y[30:23]) - 10'sd126;
        terms_next.z_exp = exponent_of(z[30:23]);

        // Reuse the product and addend registers for the conversion operand.
        negative = !rs2[0] && (rs2[1] ? a[63] : a[31]);
        integer_bits = rs2[1] ? a : {{32{negative}}, a[31:0]};
        if (fp_iterative(op)) begin
            // Inject an unrounded term plus same-sign zero. Alignment at
            // exponent one handles gradual underflow before the single round.
            terms_next.product = {iter_sig, 21'b0};
            terms_next.p_exp = iter_exponent;
            terms_next.p_sign = iter_sign;
            terms_next.addend = '0;
            terms_next.z_exp = 10'sd1;
            terms_next.z_sign = iter_sign;
            terms_next.info.nan = iter_nan;
            terms_next.info.inf = iter_inf;
            terms_next.info.inf_sign = iter_sign;
            terms_next.info.invalid = iter_invalid;
            terms_next.info.divide_zero = iter_divide_zero;
        end else if (op == FP_FROM_INT) begin
            {terms_next.product, terms_next.addend} = {integer_bits, 8'b0};
            terms_next.p_sign = negative;
            terms_next.info.nan = 0;
            terms_next.info.inf = 0;
        end else if (op == FP_TO_INT) begin
            // All NaNs clip toward the positive endpoint, regardless of sign.
            terms_next.p_sign = a[31] && !nan_a;
            terms_next.product = {sig_a, 24'b0};
            terms_next.p_exp = exponent_of(a[30:23]);
            terms_next.info.invalid = a[30:23] > 190; // magnitude >= 2^64 or nonfinite
        end
    end

    // Stage 2. A single shifter aligns the smaller term or places a
    // binary32 significand above two rounding bits for conversion to integer.
    function automatic logic [65:0] align_right(input logic [65:0] sig, input exp_t distance);
        logic [65:0] shifted;
        shifted = sig;
        for (int i = 0; i < 7; i++) begin
            if (distance[i])
                shifted = (shifted >> (1 << i)) | 66'(|(shifted << (66 - (1 << i))));
        end
        return distance >= 66 ? 66'(|sig) : shifted;
    endfunction

    always_comb begin
        logic shift_product;
        exp_t distance;
        logic [47:0] addend;
        logic [65:0] moving;
        addend = {terms.addend, 24'b0};
        shift_product = terms.p_exp < terms.z_exp;
        distance = shift_product ? terms.z_exp - terms.p_exp : terms.p_exp - terms.z_exp;
        moving = {14'b0, shift_product ? terms.product : addend, 4'b0};
        aligned_next.info = terms.info;
        aligned_next.fixed_sign = shift_product ? terms.z_sign : terms.p_sign;
        aligned_next.shifted_sign = shift_product ? terms.p_sign : terms.z_sign;
        aligned_next.exponent = shift_product ? terms.z_exp : terms.p_exp;
        aligned_next.fixed_sig = shift_product ? addend : terms.product;
        if (!terms.info.rd.fp) begin
            // Biased exponent 190 places the hidden bit at integer bit 63.
            moving = {terms.product, 18'b0};
            distance = 10'sd190 - terms.p_exp;
        end
        aligned_next.shifted_sig = align_right(moving, distance);
        if (terms.info.from_int)
            aligned_next.shifted_sig = {terms.product, terms.addend[23:8], 2'b0};
        if (terms.info.from_int || !terms.info.rd.fp) aligned_next.fixed_sign = terms.p_sign;
    end

    function automatic logic round_up(input funct3_t mode, input logic sign, lsb, guard, tail);
        case (mode)
            RNE: return guard && (tail || lsb);
            RDN: return sign && (guard || tail);
            RUP: return !sign && (guard || tail);
            RMM: return guard;
            default: return 0; // RTZ
        endcase
    endfunction

    // Stage 3. Share the adder between magnitude arithmetic, integer
    // absolute value and rounding a signed conversion result.
    always_comb begin
        logic [51:0] fixed_sig, shifted_sig;
        xword_t lhs, rhs;
        logic invert, carry_in, swap;
        fixed_sig = {aligned.fixed_sig, 4'b0};
        shifted_sig = aligned.shifted_sig[51:0];
        invert = aligned.fixed_sign != aligned.shifted_sign;
        carry_in = invert;
        swap = fixed_sig < shifted_sig;
        lhs = {12'b0, swap ? shifted_sig : fixed_sig};
        rhs = {12'b0, swap ? fixed_sig : shifted_sig};
        sum_next.info = aligned.info;
        sum_next.exponent = aligned.exponent;
        sum_next.sign = swap ? aligned.shifted_sign : aligned.fixed_sign;
        if (invert && fixed_sig == shifted_sig) sum_next.sign = aligned.info.rm == RDN;
        sum_next.int_inexact = |aligned.shifted_sig[1:0];
        if (aligned.info.from_int || !aligned.info.rd.fp) begin
            lhs = '0;
            rhs = aligned.shifted_sig[65:2];
            sum_next.sign = aligned.fixed_sign;
            invert = aligned.fixed_sign;
            // For negative values -(trunc + inc) = ~trunc + !inc.
            // FROM_INT has zero guard and sticky, so this gives abs(input).
            carry_in = invert ^ round_up(aligned.info.rm, invert, rhs[0],
                                         aligned.shifted_sig[1], aligned.shifted_sig[0]);
        end
        sum_next.magnitude = lhs + (rhs ^ {64{invert}}) + 64'(carry_in);
    end

    // Stage 4. Find the leading one with a binary search and shift at most
    // to exponent one. The final three bits are guard, round and sticky.
    function automatic logic [5:0] leading_zeros(input logic [51:0] sig);
        logic [63:0] bits;
        logic [5:0] count;
        bits = {sig, 12'b0};
        count = 0;
        for (int i = 5; i >= 0; i--) begin
            if ((bits >> (64 - (1 << i))) == 0) begin
                count[i] = 1;
                bits = bits << (1 << i);
            end
        end
        return count;
    endfunction

    // Clip after rounding. Signed zero and negative fractions rounded to zero
    // are valid for unsigned destinations. WU also sign-extends bit 31 on RV64.
    function automatic logic [64:0] to_integer(input xword_t value, input logic negative,
                                               too_large, word_fmt, unsigned_fmt);
        logic invalid;
        xword_t limit, clipped;
        invalid = too_large;
        if (unsigned_fmt) begin
            invalid |= (negative && value != 0) || (word_fmt && |value[63:32]);
            limit = negative ? '0 : '1;
        end else begin
            invalid |= value != 0 && (value[63] != negative ||
                       (word_fmt && value[63:31] != {33{negative}}));
            limit = word_fmt ? {32'b0, negative, {31{!negative}}} : {negative, {63{!negative}}};
        end
        clipped = invalid ? limit : value;
        return {invalid, word_fmt ? xword_t'($signed(clipped[31:0])) : clipped};
    endfunction

    xword_t packed_result;
    logic [31:0] float_result;
    logic [4:0] exceptions;
    always_comb begin
        logic [5:0] leading, amount;
        logic [51:0] shifted;
        logic [26:0] sig;
        logic inexact, increment, to_inf, tiny;
        logic [24:0] rounded;
        exp_t exponent, base_exp;
        logic [51:0] magnitude;
        // Fold wide integer magnitudes into the existing normalizer. If the
        // top 12 bits are clear, preserve the low 52 bits exactly.
        magnitude = sum.magnitude[51:0];
        base_exp = sum.exponent;
        if (sum.info.from_int) begin
            base_exp = 10'sd178; // bit 51 has biased exponent 127 + 51
            if (|sum.magnitude[63:52]) begin
                magnitude = {sum.magnitude[63:13], |sum.magnitude[12:0]};
                base_exp = 10'sd190;
            end
        end
        leading = leading_zeros(magnitude);
        amount = base_exp <= exp_t'(leading) ? 6'(base_exp - 1'b1) : leading;
        if (!sum.info.from_int && sum.magnitude[52]) begin
            shifted = {sum.magnitude[52:2], |sum.magnitude[1:0]};
            exponent = sum.exponent + 10'sd1;
        end else begin
            shifted = magnitude << amount;
            exponent = base_exp - exp_t'(amount);
        end
        sig = {shifted[51:26], |shifted[25:0]};
        inexact = |sig[2:0];
        increment = round_up(sum.info.rm, sum.sign, sig[3], sig[2], |sig[1:0]);
        rounded = {1'b0, sig[26:3]} + 25'(increment);
        exponent = exponent + exp_t'(rounded[24]);
        // Tininess after rounding uses unbounded exponent range. Just below
        // minimum normal, that precision retains one extra fraction bit.
        tiny = !sig[26] && !(&sig[25:2] && round_up(sum.info.rm, sum.sign, sig[2], sig[1], sig[0]));
        to_inf = sum.info.rm != RTZ && !(sum.info.rm == RDN && !sum.sign) &&
                 !(sum.info.rm == RUP && sum.sign);
        exceptions = '0;
        if (sum.info.nan) begin
            float_result = 32'h7fc00000;
            exceptions[4] = sum.info.invalid;
        end else if (sum.info.inf) begin
            float_result = {sum.info.inf_sign, 31'h7f800000};
            exceptions[3] = sum.info.divide_zero;
        end else if (sum.magnitude == 0) begin
            float_result = {sum.sign, 31'b0};
        end else if (exponent >= 255) begin
            float_result = {sum.sign, to_inf ? 31'h7f800000 : 31'h7f7fffff};
            exceptions = 5'b00101; // OF and NX
        end else begin
            float_result = {sum.sign, |rounded[24:23] ? exponent[7:0] : 8'd0, rounded[22:0]};
            exceptions[1] = tiny && inexact;
            exceptions[0] = inexact;
        end
        packed_result = xword_t'(float_result);
        if (!sum.info.rd.fp) begin
            exceptions = '0;
            {exceptions[4], packed_result} = to_integer(sum.magnitude, sum.sign, sum.info.invalid,
                                                        sum.info.word_fmt, sum.info.unsigned_fmt);
            exceptions[0] = sum.int_inexact && !exceptions[4];
        end
    end

    if (SEQUENTIAL_PC) begin : sequential_pc
        // The in-order core drains before any non-arithmetic instruction or
        // redirect. While busy, issued instructions are contiguous 32-bit words.
        // Advance on completion, never on a stall or an empty pipeline slot.
        always_ff @(posedge clk) begin
            if (issue && !busy) result_pc <= pc;
            else if (done && (issue || |valid[2:0])) result_pc <= result_pc + 4;
        end
    end else begin : arbitrary_pc
        xword_t pc1, pc2, pc3;
        always_ff @(posedge clk) begin
            if (issue) pc1 <= pc;
            if (valid[0]) pc2 <= pc1;
            if (valid[1]) pc3 <= pc2;
            if (valid[2]) result_pc <= pc3;
        end
    end

    always_ff @(posedge clk) begin
        if (reset) valid <= '0;
        else valid <= {valid[2:0], issue};
        if (issue) terms <= terms_next;
        if (valid[0]) aligned <= aligned_next;
        if (valid[1]) sum <= sum_next;
        if (valid[2]) begin
            result_rd <= sum.info.rd;
            result <= packed_result;
            flags <= exceptions;
        end
    end
endmodule
