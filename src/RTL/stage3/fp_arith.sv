`timescale 1ns/1ns
// Common four-cycle binary32 pipeline. The memory stage accepts one result
// per cycle, so only input dependencies and instruction ordering stall issue.
module fp_arith import cpu_pkg::*; #(parameter bit SEQUENTIAL_PC = 0) (
    input logic clk, reset, issue,
    input fp_op_t op,
    input logic [31:0] a, b, c,
    input funct3_t rm,
    input reg_id_t rd, rs1, rs2, rs3,
    input xword_t pc,
    output logic busy, dependency, done,
    output reg_id_t result_rd,
    output xword_t result_pc,
    output logic [31:0] result,
    output logic [4:0] flags
);
    localparam funct3_t RNE = 0, RTZ = 1, RDN = 2, RUP = 3, RMM = 4;
    typedef logic signed [9:0] exp_t;
    typedef struct packed {
        reg_id_t rd;
        funct3_t rm;
        logic nan, inf, inf_sign, invalid;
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
        logic [51:0] shifted_sig;
    } aligned_t;
    typedef struct packed {
        info_t info;
        logic sign;
        exp_t exponent;
        logic [52:0] magnitude;
    } sum_t;

    terms_t terms, terms_next;
    aligned_t aligned, aligned_next;
    sum_t sum, sum_next;
    logic [3:0] valid;
    assign busy = |valid;
    assign done = valid[3];

    function automatic logic reads(input reg_id_t dest);
        return rs1 == dest || rs2 == dest || (fp_fused(op) && rs3 == dest);
    endfunction
    assign dependency = (valid[0] && reads(terms.info.rd)) ||
                        (valid[1] && reads(aligned.info.rd)) ||
                        (valid[2] && reads(sum.info.rd)) ||
                        (valid[3] && reads(result_rd));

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
        logic invalid_product, invalid_sum;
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

        terms_next.info.rd = rd;
        terms_next.info.rm = rm;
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
    end

    // Stage 2. Only the term with the lower exponent needs alignment.
    // Jam discarded bits into bit zero at each step of the shared shifter.
    function automatic logic [51:0] align_right(input logic [51:0] sig, input exp_t distance);
        logic [51:0] shifted;
        shifted = sig;
        for (int i = 0; i < 6; i++) begin
            if (distance[i]) begin
                shifted = (shifted >> (1 << i)) | 52'(|(shifted << (52 - (1 << i))));
            end
        end
        return distance >= 52 ? 52'(|sig) : shifted;
    endfunction

    always_comb begin
        logic shift_product;
        exp_t distance;
        logic [47:0] addend, moving;
        addend = {terms.addend, 24'b0};
        shift_product = terms.p_exp < terms.z_exp;
        distance = shift_product ? terms.z_exp - terms.p_exp : terms.p_exp - terms.z_exp;
        moving = shift_product ? terms.product : addend;
        aligned_next.info = terms.info;
        aligned_next.fixed_sign = shift_product ? terms.z_sign : terms.p_sign;
        aligned_next.shifted_sign = shift_product ? terms.p_sign : terms.z_sign;
        aligned_next.exponent = shift_product ? terms.z_exp : terms.p_exp;
        aligned_next.fixed_sig = shift_product ? addend : terms.product;
        aligned_next.shifted_sig = align_right({moving, 4'b0}, distance);
    end

    // Stage 3. Subnormal inputs can reverse magnitude order after alignment.
    // Subtract the smaller term by complementing it and adding the carry-in.
    always_comb begin
        logic [51:0] fixed_sig, lhs, rhs;
        logic subtract, swap;
        fixed_sig = {aligned.fixed_sig, 4'b0};
        subtract = aligned.fixed_sign != aligned.shifted_sign;
        swap = fixed_sig < aligned.shifted_sig;
        lhs = swap ? aligned.shifted_sig : fixed_sig;
        rhs = swap ? fixed_sig : aligned.shifted_sig;
        sum_next.info = aligned.info;
        sum_next.exponent = aligned.exponent;
        sum_next.sign = swap ? aligned.shifted_sign : aligned.fixed_sign;
        if (subtract && fixed_sig == aligned.shifted_sig) sum_next.sign = aligned.info.rm == RDN;
        sum_next.magnitude = {1'b0, lhs} + ({1'b0, rhs} ^ {53{subtract}}) + 53'(subtract);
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

    function automatic logic round_up(input funct3_t mode, input logic sign, lsb, guard, tail);
        case (mode)
            RNE: return guard && (tail || lsb);
            RDN: return sign && (guard || tail);
            RUP: return !sign && (guard || tail);
            RMM: return guard;
            default: return 0; // RTZ
        endcase
    endfunction

    logic [31:0] packed_result;
    logic [4:0] exceptions;
    always_comb begin
        logic [5:0] leading, amount;
        logic [51:0] shifted;
        logic [26:0] sig;
        logic inexact, increment, to_inf, tiny;
        logic [24:0] rounded;
        exp_t exponent;
        leading = leading_zeros(sum.magnitude[51:0]);
        amount = sum.exponent <= exp_t'(leading) ? 6'(sum.exponent - 1'b1) : leading;
        if (sum.magnitude[52]) begin
            shifted = {sum.magnitude[52:2], |sum.magnitude[1:0]};
            exponent = sum.exponent + 10'sd1;
        end else begin
            shifted = sum.magnitude[51:0] << amount;
            exponent = sum.exponent - exp_t'(amount);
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
            packed_result = 32'h7fc00000;
            exceptions[4] = sum.info.invalid;
        end else if (sum.info.inf) begin
            packed_result = {sum.info.inf_sign, 31'h7f800000};
        end else if (sum.magnitude == 0) begin
            packed_result = {sum.sign, 31'b0};
        end else if (exponent >= 255) begin
            packed_result = {sum.sign, to_inf ? 31'h7f800000 : 31'h7f7fffff};
            exceptions = 5'b00101; // OF and NX
        end else begin
            packed_result = {sum.sign, |rounded[24:23] ? exponent[7:0] : 8'd0, rounded[22:0]};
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
