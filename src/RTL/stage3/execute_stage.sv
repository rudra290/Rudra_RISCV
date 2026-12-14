// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module execute_stage import cpu_pkg::*; #(parameter xword_t HART_ID = '0) (
    input logic clk, reset, FlushE, validD, memory_ready,
    output logic issueM, fault_valid, muldiv_wait, fp_wait,
    output xword_t fault_pc, fault_cause, fault_tval,
    input memory_fault_t memory_fault,
    input logic fp_load_commit,
    input execute_t execute_data,
    input logic [1:0] ForwardAE, ForwardBE, ForwardCE,
    input xword_t Result, mem_forward,
    output reg_tag_t Rs1E, Rs2E, Rs3E, RdE,
    output logic [1:0] ResultSrcE,
    output logic redirect,
    output xword_t branch_target,
    output bpu_update_t bpu_update,
    output memory_t memory_data,
    input irq_inputs_t irq
);
    execute_t e, next_e;
    logic unused_ready, validE;
    xword_t forwarded_a, forwarded_b, src_a, store_data, alu_result, jalr_target;
    xword_t pc_relative, link_or_upper;
    xword_t forwarded_c, fp_a, fp_b, fp_c;
    logic fp_double, single_source;
    logic zero, signed_less, unsigned_less;

    // A held instruction can outlive the bypass sources. Save each forwarded
    // operand until all operands are ready, including while draining for IRQ.
    always_comb begin
        next_e = execute_data;
        if (fp_wait || !memory_ready) begin
            next_e = e;
            next_e.a = forwarded_a;
            next_e.b = forwarded_b;
            next_e.c = forwarded_c;
        end
    end

    fifo #(.T(execute_t), .DEPTH(1)) decode_execute (
        .clk, .flush(FlushE), .in_valid(memory_ready ? (validD || fp_wait) : validE), .in_ready(unused_ready), .in_data(next_e),
        .out_ready(!muldiv_wait), .out_valid(validE), .out_data(e));

    assign {Rs1E, Rs2E, Rs3E, RdE, ResultSrcE} = {e.rs1, e.rs2, e.rs3, e.fp_write, e.rd, e.result_src};
    mux3 #(XLEN) bypass_a (.d0(e.a), .d1(Result), .d2(mem_forward), .sel(ForwardAE), .y(forwarded_a));
    mux3 #(XLEN) bypass_b (.d0(e.b), .d1(Result), .d2(mem_forward), .sel(ForwardBE), .y(forwarded_b));
    mux3 #(XLEN) bypass_c (.d0(e.c), .d1(Result), .d2(mem_forward), .sel(ForwardCE), .y(forwarded_c));
    logic acceptE, csr_access, read_intent, write_intent, illegal, fault_now;
    xword_t csr_operand, csr_result;
    privilege_mode_t privilege, target_mode;
    supervisor_traps_t supervisor_traps;
    mode_action_t mode_action;
    xword_t target_pc, cause, trap_value, trap_pc;
    logic irq_pending;
    logic [3:0] irq_code;
    logic fp_busy, fp_dependency, fp_done, fp_issue, fp_arithmetic, normal_issue;
    xword_t fp_result;
    logic [4:0] fp_flags;
    reg_tag_t fp_rd;
    xword_t fp_pc;
    funct3_t frm, rounding;
    logic muldiv_request, muldiv_done;
    xword_t muldiv_result;
    assign muldiv_request = validE && memory_ready && e.muldiv && !fp_wait && !irq_pending && !reset;
    assign muldiv_wait = muldiv_request && !muldiv_done;
    assign acceptE = validE && memory_ready && !reset && !muldiv_wait && !fp_wait;
    muldiv_unit md (.clk, .request(muldiv_request), .accept(acceptE), .done(muldiv_done),
                    .funct3(e.funct3), .word_op(e.word_op), .a(forwarded_a), .b(forwarded_b),
                    .result(muldiv_result));
    assign csr_access = e.csr_op != CSR_NONE;
    assign csr_operand = e.funct3[2] ? xword_t'(e.raw_instr[19:15]) : forwarded_a;
    assign read_intent = (e.csr_op inside {CSR_SET, CSR_CLEAR}) ||
                         (e.csr_op == CSR_WRITE && e.rd != 0);
    assign write_intent = (e.csr_op == CSR_WRITE) ||
                          ((e.csr_op inside {CSR_SET, CSR_CLEAR}) && e.raw_instr[19:15] != 0);

    // Check FS in execute so an immediately preceding status write is visible.
    logic fp_enabled, illegal_fp, iterative_request, iterative_ready, drain_fp;
    // Check NaN boxes after forwarding. Transfers use the raw bits below.
    // For FCVT.S.D / FCVT.D.S, bit 25 describes the destination.
    assign fp_double = e.raw_instr[25];
    assign single_source = (e.fp_op == FP_CVT) ? fp_double : !fp_double;
    assign fp_a = fp_operand(forwarded_a, single_source && e.rs1.fp);
    assign fp_b = fp_operand(forwarded_b, single_source);
    assign fp_c = fp_operand(forwarded_c, single_source);
    assign fp_arithmetic = fp_computes(e.fp_op);
    assign rounding = e.funct3 == 3'b111 ? frm : e.funct3;
    assign illegal_fp = e.fp_op == FP_UNSUPPORTED || (e.fp_op != FP_NONE && !fp_enabled) ||
                        (fp_arithmetic && rounding > 4);

    // Independent arithmetic operations can overlap. Drain before switching classes,
    // taking a trap or reading a destination that has yet to reach M bypass.
    // Division and square root start only after older results drain. They
    // remain unissued until ready, so a trap can discard and retry them.
    assign drain_fp = validE && fp_busy &&
                      (!fp_arithmetic || fp_iterative(e.fp_op) || fp_dependency || illegal_fp || irq_pending);
    assign iterative_request = validE && memory_ready && fp_iterative(e.fp_op) && !fp_busy &&
                               !illegal_fp && !irq_pending && !reset;
    assign fp_wait = drain_fp || (iterative_request && !iterative_ready);
    assign fp_issue = acceptE && !fault_now && fp_arithmetic;
    fp_arith #(.SEQUENTIAL_PC(1)) arithmetic (
        .clk, .reset, .issue(fp_issue), .iterative_request, .iterative_ready, .op(e.fp_op),
        .dbl(fp_double), .a(fp_a), .b(fp_b), .c(fp_c), .rm(rounding),
        .rd(e.rd), .rs1(e.rs1.index), .rs2(e.raw_instr[24:20]), .rs3(e.rs3.index), .pc(e.pc),
        .busy(fp_busy), .dependency(fp_dependency), .done(fp_done),
        .result_rd(fp_rd), .result_pc(fp_pc), .result(fp_result), .flags(fp_flags));

    xword_t compare_result;
    logic compare_invalid, fp_state_write;
    logic [4:0] commit_flags;
    fp_compare compare (
        .op(e.fp_op), .funct3(e.funct3), .dbl(fp_double), .a(fp_a), .b(fp_b),
        .result(compare_result), .invalid(compare_invalid));

    // A comparison can set NV even with rd=x0. Suppress all effects on a
    // trap or stall, and give older arithmetic results their own commit cycle.
    // Exact conversions into GPRs leave the floating-point context clean.
    assign fp_state_write = fp_load_commit || (fp_done && (fp_rd.fp || |fp_flags)) ||
                            (normal_issue && ((e.fp_write && e.fp_op != FP_LOAD) || compare_invalid));
    assign commit_flags = fp_done ? fp_flags : {normal_issue && compare_invalid, 4'b0};
    csr_unit #(.HART_ID(HART_ID)) csrs (
        .fp_enabled, .frm, .fp_write(fp_state_write), .fp_flags(commit_flags),
        .clk, .reset, .accept(acceptE && csr_access && !irq_pending), .privilege, .mode_action,
        .irq, .irq_pending, .irq_code, .supervisor_traps,
        .trap_pc, .trap_cause(cause), .trap_value, .target_mode, .target_pc,
        .addr(e.raw_instr[31:20]), .op(e.csr_op), .read_intent, .write_intent,
        .operand(csr_operand), .old_value(csr_result), .illegal);

    assign fault_now = mode_action == MODE_TRAP;
    assign normal_issue = acceptE && !fault_now && !fp_arithmetic;
    assign issueM = normal_issue || (fp_done && !reset);

    always_ff @(posedge clk) begin
        if (reset) begin
            privilege <= PRIV_M;
            fault_valid <= 1'b0;
            fault_pc <= '0;
            fault_cause <= '0;
            fault_tval <= '0;
        end else begin
            privilege <= target_mode;
            fault_valid <= fault_now;
            if (fault_now) begin
                fault_pc <= trap_pc;
                fault_cause <= cause;
                fault_tval <= trap_value;
            end
        end
    end

    assign src_a = e.word_op ? XLEN'(forwarded_a[31:0]) : forwarded_a;
    assign store_data = (e.word_op || (e.fp_op == FP_STORE && e.funct3 == 2)) ? XLEN'(forwarded_b[31:0]) : forwarded_b;
    alu alu (.a(src_a), .b(e.alu_src ? e.imm : store_data), .alu_ctrl(e.alu_fn),
             .word_op(e.word_op), .alu_out(alu_result), .zero, .signed_less, .unsigned_less);
    assign jalr_target = {alu_result[XLEN-1:1], 1'b0};
    branching_unit bu (
        .raw_instr(e.raw_instr), .funct3(e.funct3), .pc(e.pc), .pc4(e.pc4), .imm(e.imm),
        .jalr_target, .data_addr(alu_result), .memory_fault,
        .fetch_fault(e.fetch_fault), .fault_upper(e.fault_upper),
        .load(e.result_src == 1), .store(e.mem_write),
        .branch_en(e.branch_en), .jump(e.jump), .jalr(e.jalr),
        .acceptE, .zero, .signed_less, .unsigned_less,
        .privilege, .supervisor_traps, .illegal_instr((csr_access && illegal) || illegal_fp),
        .irq_pending, .irq_code, .target_pc, .pred(e.pred),
        .mode_action, .cause, .trap_value, .trap_pc, .redirect, .branch_target, .pc_relative, .bpu_update);

    // Select once before forwarding and writeback. Opcode bit 5 distinguishes LUI from AUIPC.
    assign link_or_upper = e.result_src == 2'd3 ? (e.raw_instr[5] ? e.imm : pc_relative) : e.pc4;

    // Sign injection and moves preserve all payload bits, including signaling NaNs.
    xword_t execute_result;
    always_comb begin
        execute_result = alu_result;
        if (e.muldiv) execute_result = muldiv_result;
        else if (csr_access) execute_result = csr_result;
        else if (e.fp_op == FP_TO_X)
            execute_result = fp_double ? forwarded_a : XLEN'($signed(forwarded_a[31:0]));
        else if (e.fp_op == FP_FROM_X)
            execute_result = fp_double ? forwarded_a : box_s(forwarded_a[31:0]);
        else if (e.fp_op inside {FP_MINMAX, FP_COMPARE, FP_CLASS, FP_SIGN})
            execute_result = compare_result;
    end

    // Non-arithmetic instructions drain the FP pipe before entering M.
    // A blocked load/store therefore never overlaps an FP completion.
`ifndef SYNTHESIS
    always_ff @(posedge clk) if (!reset && fp_done) assert (memory_ready);
`endif
    always_comb begin
        if (fp_done) begin
            memory_data = '0;
            memory_data.wb.fp_write = fp_rd.fp;
            memory_data.wb.reg_write = !fp_rd.fp && fp_rd.index != 0;
            memory_data.wb.rd = fp_rd.index;
            memory_data.wb.pc = fp_pc;
            memory_data.wb.alu = fp_result;
        end else memory_data = '{wb: '{reg_write: e.reg_write, fp_write: e.fp_write,
                                 result_src: e.result_src, rd: e.rd, alu: execute_result,
                                 store_data: store_data, pc: e.pc, link_or_upper: link_or_upper},
                                 mem_write: e.mem_write, funct3: e.funct3};
    end
endmodule
