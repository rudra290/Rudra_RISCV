// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
// Common four-cycle binary32/binary64 pipeline. The memory stage accepts one result
// per cycle, so only input dependencies and instruction ordering stall issue.
module fp_arith import cpu_pkg::*; #(parameter bit SEQUENTIAL_PC = 0) (
    input logic clk, reset, issue, iterative_request,
    output logic iterative_ready,
    input fp_op_t op,
    input logic dbl,
    input xword_t a, b, c,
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
    typedef fp_exp_t exp_t;
    typedef struct packed {
        reg_tag_t rd;
        logic dbl, from_int, word_fmt, unsigned_fmt;
        funct3_t rm;
        logic nan, inf, inf_sign, invalid, divide_zero;
    } info_t;
    typedef struct packed {
        info_t info;
        logic p_sign, z_sign;
        exp_t p_exp, z_exp;
        logic [105:0] product;
        logic [52:0] addend;
    } terms_t;
    typedef struct packed {
        info_t info;
        logic fixed_sign, shifted_sign;
        exp_t exponent;
        logic [105:0] fixed_sig;
        logic [109:0] shifted_sig;
    } aligned_t;
    typedef struct packed {
        info_t info;
        logic sign;
        exp_t exponent;
        logic [110:0] magnitude;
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
        return dest.fp && (rs1 == dest.index || (!(op inside {FP_TO_INT, FP_CVT, FP_SQRT}) && rs2 == dest.index) ||
                           (fp_fused(op) && rs3 == dest.index));
    endfunction
    assign dependency = (valid[0] && reads(terms.info.rd)) ||
                        (valid[1] && reads(aligned.info.rd)) ||
                        (valid[2] && reads(sum.info.rd)) ||
                        (valid[3] && reads(result_rd));

    fp_value_t x, y, z;
    assign x = unpack_fp(a, op == FP_CVT ? !dbl : dbl);
    assign y = unpack_fp(b, dbl);
    assign z = unpack_fp(c, dbl);

    logic iter_sign, iter_nan, iter_inf, iter_invalid, iter_divide_zero;
    exp_t iter_exponent;
    logic [55:0] iter_sig;
    fp_divsqrt iterative (
        .clk, .reset, .request(iterative_request), .accept(issue), .sqrt_op(op == FP_SQRT),
        .dbl, .a(x), .b(y), .ready(iterative_ready), .sign(iter_sign), .nan(iter_nan),
        .inf(iter_inf), .invalid(iter_invalid), .divide_zero(iter_divide_zero),
        .exponent(iter_exponent), .significand(iter_sig));

    // Stage 1. Both precisions use the same multiplier. ADD is a * 1 + b.
    // MUL adds a zero of the product's sign to preserve signed zero.
    always_comb begin
        fp_value_t factor, addend;
        logic p_sign, z_sign, inf_product, invalid_product, invalid_sum, negative;
        xword_t integer_bits;
        exp_t emin;
        emin = dbl ? -13'sd1022 : -13'sd126;
        factor = y;
        addend = z;
        if (op inside {FP_ADD, FP_SUB}) begin
            factor = '0;
            factor.sig[52] = 1;
            addend = y;
        end
        p_sign = x.sign ^ factor.sign ^ (op inside {FP_NMSUB, FP_NMADD});
        if (op == FP_MUL) begin
            addend = '0;
            addend.sign = p_sign;
            addend.exponent = emin;
        end
        z_sign = addend.sign ^ (op inside {FP_SUB, FP_MSUB, FP_NMADD});
        // Infinity times zero raises NV even with a quiet NaN addend.
        invalid_product = (x.inf && factor.zero) || (factor.inf && x.zero);
        inf_product = (x.inf || factor.inf) && !x.nan && !factor.nan && !invalid_product;
        invalid_sum = inf_product && addend.inf && p_sign != z_sign;

        terms_next.info.rd = {op != FP_TO_INT, rd};
        terms_next.info.dbl = dbl;
        terms_next.info.from_int = op == FP_FROM_INT;
        terms_next.info.word_fmt = !rs2[1];
        terms_next.info.unsigned_fmt = rs2[0];
        terms_next.info.rm = rm;
        terms_next.info.divide_zero = 0;
        terms_next.info.invalid = invalid_product || invalid_sum || x.snan || factor.snan || addend.snan;
        terms_next.info.nan = x.nan || factor.nan || addend.nan || terms_next.info.invalid;
        terms_next.info.inf = inf_product || addend.inf;
        terms_next.info.inf_sign = inf_product ? p_sign : z_sign;
        terms_next.p_sign = p_sign;
        terms_next.z_sign = z_sign;
        terms_next.product = x.sig * factor.sig;
        terms_next.addend = addend.sig;
        // Bit 105 is one place above the product of the two hidden bits.
        terms_next.p_exp = (x.zero || factor.zero) ? emin : x.exponent + factor.exponent + 13'sd1;
        terms_next.z_exp = addend.zero ? emin : addend.exponent;

        // A zero at emin lets the alignment shifter handle gradual underflow
        // for products, division and narrowing before the one final rounding.
        negative = !rs2[0] && (rs2[1] ? a[63] : a[31]);
        integer_bits = rs2[1] ? a : {{32{negative}}, a[31:0]};
        if (fp_iterative(op) || op == FP_CVT) begin
            terms_next.product = op == FP_CVT ? {x.sig, 53'b0} : {iter_sig, 50'b0};
            terms_next.p_exp = op == FP_CVT ? x.exponent : iter_exponent;
            terms_next.p_sign = op == FP_CVT ? x.sign : iter_sign;
            terms_next.addend = '0;
            terms_next.z_exp = emin;
            terms_next.z_sign = terms_next.p_sign;
            terms_next.info.nan = op == FP_CVT ? x.nan : iter_nan;
            terms_next.info.inf = op == FP_CVT ? x.inf : iter_inf;
            terms_next.info.inf_sign = terms_next.p_sign;
            terms_next.info.invalid = op == FP_CVT ? x.snan : iter_invalid;
            terms_next.info.divide_zero = op != FP_CVT && iter_divide_zero;
        end else if (op == FP_FROM_INT) begin
            terms_next.product = {integer_bits, 42'b0};
            terms_next.p_sign = negative;
            terms_next.info.nan = 0;
            terms_next.info.inf = 0;
        end else if (op == FP_TO_INT) begin
            terms_next.p_sign = x.sign && !x.nan;
            terms_next.product = {x.sig, 53'b0};
            terms_next.p_exp = x.exponent;
            terms_next.info.invalid = $signed(x.exponent) > 63;
        end
    end

    // Stage 2. Align the smaller term and jam discarded bits into bit zero.
    function automatic logic [109:0] align_right(input logic [109:0] sig, input exp_t distance);
        logic [109:0] shifted;
        shifted = sig;
        for (int i = 0; i < 7; i++) begin
            if (distance[i])
                shifted = (shifted >> (1 << i)) | 110'(|(shifted << (110 - (1 << i))));
        end
        return distance >= 110 ? 110'(|sig) : shifted;
    endfunction

    always_comb begin
        logic shift_product;
        exp_t distance;
        logic [105:0] addend;
        logic [109:0] moving;
        addend = {terms.addend, 53'b0};
        shift_product = terms.p_exp < terms.z_exp;
        distance = shift_product ? terms.z_exp - terms.p_exp : terms.p_exp - terms.z_exp;
        moving = {shift_product ? terms.product : addend, 4'b0};
        aligned_next.info = terms.info;
        aligned_next.fixed_sign = shift_product ? terms.z_sign : terms.p_sign;
        aligned_next.shifted_sign = shift_product ? terms.p_sign : terms.z_sign;
        aligned_next.exponent = shift_product ? terms.z_exp : terms.p_exp;
        aligned_next.fixed_sig = shift_product ? addend : terms.product;
        if (!terms.info.rd.fp) begin
            // Put the hidden bit above 63 integer bits, guard and sticky.
            moving = {44'b0, terms.product[105:53], 13'b0};
            distance = 13'sd63 - terms.p_exp;
        end
        aligned_next.shifted_sig = align_right(moving, distance);
        if (terms.info.from_int)
            aligned_next.shifted_sig = {44'b0, terms.product[105:42], 2'b0};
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
        logic [109:0] fixed_sig, shifted_sig;
        logic [110:0] lhs, rhs;
        logic invert, carry_in, swap;
        fixed_sig = {aligned.fixed_sig, 4'b0};
        shifted_sig = aligned.shifted_sig;
        invert = aligned.fixed_sign != aligned.shifted_sign;
        carry_in = invert;
        swap = fixed_sig < shifted_sig;
        lhs = {1'b0, swap ? shifted_sig : fixed_sig};
        rhs = {1'b0, swap ? fixed_sig : shifted_sig};
        sum_next.info = aligned.info;
        sum_next.exponent = aligned.exponent;
        sum_next.sign = swap ? aligned.shifted_sign : aligned.fixed_sign;
        if (invert && fixed_sig == shifted_sig) sum_next.sign = aligned.info.rm == RDN;
        sum_next.int_inexact = |aligned.shifted_sig[1:0];
        if (aligned.info.from_int || !aligned.info.rd.fp) begin
            lhs = '0;
            rhs = {{47{aligned.info.from_int && aligned.fixed_sign}}, aligned.shifted_sig[65:2]};
            sum_next.sign = aligned.fixed_sign;
            invert = aligned.fixed_sign;
            // For negative values -(trunc + inc) = ~trunc + !inc.
            // FROM_INT has zero guard and sticky, so this gives abs(input).
            carry_in = invert ^ round_up(aligned.info.rm, invert, rhs[0],
                                         aligned.shifted_sig[1], aligned.shifted_sig[0]);
        end
        sum_next.magnitude = lhs + (rhs ^ {111{invert}}) + 111'(carry_in);
    end

    // Stage 4. Count leading zeros before the common S/D rounder.
    function automatic logic [6:0] leading_zeros(input logic [110:0] sig);
        logic [127:0] bits;
        logic [6:0] count;
        bits = {sig, 17'b0};
        count = 0;
        for (int i = 6; i >= 0; i--) begin
            if ((bits >> (128 - (1 << i))) == 0) begin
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
    logic [4:0] exceptions;
    always_comb begin
        logic [6:0] leading, amount;
        logic [110:0] shifted;
        logic [55:0] sig;
        logic [53:0] rounded;
        logic dbl_result, inexact, increment, saturate, tiny, carry, normal;
        exp_t exponent, base_exp, max_field;
        dbl_result = sum.info.dbl;
        max_field = dbl_result ? 13'sd2047 : 13'sd255;
        // Accumulator bit 110 is the carry above bit 109. For integer
        // magnitudes bit 0 is the units column. Stop left shifting at emin.
        base_exp = (sum.info.from_int ? 13'sd110 : sum.exponent + 13'sd1) +
                   (dbl_result ? 13'sd1023 : 13'sd127);
        leading = leading_zeros(sum.magnitude);
        amount = base_exp <= exp_t'(leading) ? 7'(base_exp - 1'b1) : leading;
        shifted = sum.magnitude << amount;
        sig = dbl_result ? {shifted[110:56], |shifted[55:0]} :
                           {29'b0, shifted[110:85], |shifted[84:0]};
        inexact = |sig[2:0];
        increment = round_up(sum.info.rm, sum.sign, sig[3], sig[2], |sig[1:0]);
        rounded = {1'b0, sig[55:3]} + 54'(increment);
        carry = dbl_result ? rounded[53] : rounded[24];
        normal = carry || (dbl_result ? rounded[52] : rounded[23]);
        exponent = normal ? base_exp - exp_t'(amount) + exp_t'(carry) : '0;
        // At the normal boundary the unlimited-exponent tininess test
        // retains one more bit than the final subnormal representation.
        tiny = !(dbl_result ? sig[55] : sig[26]) &&
               !((dbl_result ? &sig[54:2] : &sig[25:2]) &&
                 round_up(sum.info.rm, sum.sign, sig[2], sig[1], sig[0]));
        saturate = sum.info.rm == RTZ || sum.info.rm == (sum.sign ? RUP : RDN);
        exceptions = '0;
        if (!sum.info.rd.fp) begin
            {exceptions[4], packed_result} = to_integer(sum.magnitude[63:0], sum.sign, sum.info.invalid,
                                                        sum.info.word_fmt, sum.info.unsigned_fmt);
            exceptions[0] = sum.int_inexact && !exceptions[4];
        end else if (sum.info.nan) begin
            packed_result = dbl_result ? QNAN_D : QNAN_S;
            exceptions[4] = sum.info.invalid;
        end else if (sum.info.inf) begin
            packed_result = dbl_result ? {sum.info.inf_sign, 63'h7ff0_0000_0000_0000} :
                                         box_s({sum.info.inf_sign, 31'h7f80_0000});
            exceptions[3] = sum.info.divide_zero;
        end else if (exponent >= max_field) begin
            packed_result = dbl_result ?
                {sum.sign, saturate ? 63'h7fef_ffff_ffff_ffff : 63'h7ff0_0000_0000_0000} :
                box_s({sum.sign, saturate ? 31'h7f7f_ffff : 31'h7f80_0000});
            exceptions = 5'b00101; // OF and NX
        end else begin
            packed_result = dbl_result ? {sum.sign, exponent[10:0], rounded[51:0]} :
                                         box_s({sum.sign, exponent[7:0], rounded[22:0]});
            exceptions[1] = tiny && inexact;
            exceptions[0] = inexact;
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
