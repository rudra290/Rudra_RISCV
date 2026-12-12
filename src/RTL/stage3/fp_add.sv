`timescale 1ns/1ns
// Four registered stages, one binary32 add or subtract per cycle.
// The memory stage accepts a result every cycle. Only valid slots own a destination.
module fp_add import cpu_pkg::*; (
    input logic clk, reset, issue, subtract,
    input logic [31:0] a, b,
    input funct3_t rm,
    input reg_id_t rd, rs1, rs2,
    input xword_t pc,
    output logic busy, dependency, done,
    output reg_id_t result_rd,
    output xword_t result_pc,
    output logic [31:0] result,
    output logic [4:0] flags
);
    localparam funct3_t RNE = 0, RTZ = 1, RDN = 2, RUP = 3, RMM = 4;
    typedef struct packed {
        reg_id_t rd;
        xword_t pc;
    } tag_t;
    typedef struct packed {
        tag_t tag;
        funct3_t rm;
        logic sign, nan, inf, invalid;
    } info_t;
    typedef struct packed {
        info_t info;
        logic difference;
        logic [7:0] exponent;
        logic [26:0] large_sig, small_sig;
    } aligned_t;
    typedef struct packed {
        info_t info;
        logic [7:0] exponent;
        logic [27:0] magnitude;
    } sum_t;
    typedef struct packed {
        info_t info;
        logic [7:0] exponent;
        logic [26:0] significand;
    } normalized_t;

    aligned_t aligned;
    sum_t sum;
    normalized_t norm;
    logic [3:0] valid;
    assign busy = |valid;
    assign done = valid[3];

    function automatic logic reads(input reg_id_t dest);
        return rs1 == dest || rs2 == dest;
    endfunction
    assign dependency = (valid[0] && reads(aligned.info.tag.rd)) ||
                        (valid[1] && reads(sum.info.tag.rd)) ||
                        (valid[2] && reads(norm.info.tag.rd)) ||
                        (valid[3] && reads(result_rd));

    // 1. Order magnitudes. Subnormals share the minimum normal exponent.
    // Keep guard, round and sticky bits through cancellation and rounding.
    function automatic logic [26:0] align_right(input logic [26:0] sig, input logic [7:0] distance);
        logic [4:0] amount;
        logic [26:0] shifted;
        amount = distance >= 27 ? 5'd27 : distance[4:0];
        shifted = sig >> amount;
        shifted[0] |= |(sig << (5'd27 - amount));
        return shifted;
    endfunction

    aligned_t operands;
    always_comb begin
        logic [31:0] lhs, rhs;
        logic [7:0] exp_l, exp_r;
        logic nan_l, nan_r, inf_l, inf_r;
        rhs = {b[31] ^ subtract, b[30:0]};
        lhs = a;
        if (a[30:0] < b[30:0]) begin
            lhs = rhs;
            rhs = a;
        end
        exp_l = lhs[30:23] == 0 ? 8'd1 : lhs[30:23];
        exp_r = rhs[30:23] == 0 ? 8'd1 : rhs[30:23];
        nan_l = lhs[30:0] > 31'h7f800000;
        nan_r = rhs[30:0] > 31'h7f800000;
        inf_l = lhs[30:0] == 31'h7f800000;
        inf_r = rhs[30:0] == 31'h7f800000;
        operands.info.tag = {rd, pc};
        operands.info.rm = rm;
        operands.info.sign = lhs[31];
        operands.difference = lhs[31] ^ rhs[31];
        operands.info.invalid = (nan_l && !lhs[22]) || (nan_r && !rhs[22]) ||
                                (inf_l && inf_r && operands.difference);
        operands.info.nan = nan_l || nan_r || operands.info.invalid;
        operands.info.inf = inf_l || inf_r;
        operands.exponent = exp_l;
        operands.large_sig = {lhs[30:23] != 0, lhs[22:0], 3'b0};
        operands.small_sig = align_right({rhs[30:23] != 0, rhs[22:0], 3'b0}, exp_l - exp_r);
    end

    // 2. A magnitude difference is always nonnegative after sorting.
    sum_t added;
    always_comb begin
        added.info = aligned.info;
        added.exponent = aligned.exponent;
        added.magnitude = aligned.difference ? {1'b0, aligned.large_sig} - {1'b0, aligned.small_sig}
                                             : {1'b0, aligned.large_sig} + {1'b0, aligned.small_sig};
        if (aligned.difference && added.magnitude == 0 && !aligned.info.inf)
            added.info.sign = aligned.info.rm == RDN;
    end

    // 3. Shift cancellation results left only as far as exponent 1.
    normalized_t normalized;
    always_comb begin
        logic [4:0] leading, amount;
        leading = 0;
        for (int i = 0; i < 27; i++)
            if (sum.magnitude[i]) leading = 5'(26 - i);
        amount = sum.exponent <= 8'(leading) ? 5'(sum.exponent - 1'b1) : leading;
        normalized.info = sum.info;
        if (sum.magnitude[27]) begin
            normalized.significand = {sum.magnitude[27:2], |sum.magnitude[1:0]};
            normalized.exponent = sum.exponent + 1'b1;
        end else begin
            normalized.significand = sum.magnitude[26:0] << amount;
            normalized.exponent = sum.exponent - 8'(amount);
        end
    end

    // 4. The hidden bit selects exponent zero for exact subnormals and zeros.
    // Finite binary32 sums are multiples of 2^-149, so tiny sums are exact.
    logic [31:0] packed_result;
    logic [4:0] exceptions;
    always_comb begin
        logic inexact, increment, to_inf;
        logic [24:0] rounded;
        logic [8:0] exponent;
        inexact = |norm.significand[2:0];
        case (norm.info.rm)
            RNE: increment = norm.significand[2] && (|norm.significand[1:0] || norm.significand[3]);
            RDN: increment = norm.info.sign && inexact;
            RUP: increment = !norm.info.sign && inexact;
            RMM: increment = norm.significand[2];
            default: increment = 0; // RTZ
        endcase
        rounded = {1'b0, norm.significand[26:3]} + 25'(increment);
        exponent = {1'b0, norm.exponent} + 9'(rounded[24]);
        to_inf = norm.info.rm != RTZ && !(norm.info.rm == RDN && !norm.info.sign) &&
                 !(norm.info.rm == RUP && norm.info.sign);
        exceptions = '0;
        if (norm.info.nan) begin
            packed_result = 32'h7fc00000;
            exceptions[4] = norm.info.invalid;
        end else if (norm.info.inf) begin
            packed_result = {norm.info.sign, 31'h7f800000};
        end else if (exponent >= 255) begin
            packed_result = {norm.info.sign, to_inf ? 31'h7f800000 : 31'h7f7fffff};
            exceptions = 5'b00101; // OF and NX
        end else begin
            packed_result = {norm.info.sign, |rounded[24:23] ? exponent[7:0] : 8'd0, rounded[22:0]};
            exceptions[0] = inexact;
        end
    end

    always_ff @(posedge clk) begin
        if (reset) valid <= '0;
        else valid <= {valid[2:0], issue};
        if (issue) aligned <= operands;
        if (valid[0]) sum <= added;
        if (valid[1]) norm <= normalized;
        if (valid[2]) begin
            {result_rd, result_pc} <= norm.info.tag;
            result <= packed_result;
            flags <= exceptions;
        end
    end
endmodule
