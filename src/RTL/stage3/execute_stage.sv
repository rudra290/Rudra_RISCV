`timescale 1ns/1ns
module execute_stage import cpu_pkg::*; #(parameter xword_t HART_ID = '0, parameter bit HAS_F = 1'b0) (
    input logic clk, reset, FlushE, validD, memory_ready,
    output logic issueM, fault_valid, muldiv_wait,
    output xword_t fault_pc, fault_cause, fault_tval,
    input execute_t execute_data,
    input logic [1:0] ForwardAE, ForwardBE,
    input xword_t Result, mem_forward,
    output reg_tag_t Rs1E, Rs2E, RdE,
    output logic [1:0] ResultSrcE,
    output logic redirect, JalrE,
    output xword_t branch_target, jalr_target,
    output memory_t memory_data,
    input irq_inputs_t irq
);
    execute_t e;
    logic unused_ready, validE;
    xword_t forwarded_a, forwarded_b, src_a, store_data, alu_result, upper_result;
    logic zero, signed_less, unsigned_less;

    fifo #(.T(execute_t), .DEPTH(1)) decode_execute (
        .clk, .flush(FlushE), .in_valid(validD), .in_ready(unused_ready), .in_data(execute_data),
        .out_ready(!muldiv_wait), .out_valid(validE), .out_data(e));

    assign {Rs1E, Rs2E, RdE, ResultSrcE} = {e.rs1, e.rs2, e.fp_write, e.rd, e.result_src};
    mux3 #(XLEN) bypass_a (.d0(e.a), .d1(Result), .d2(mem_forward), .sel(ForwardAE), .y(forwarded_a));
    mux3 #(XLEN) bypass_b (.d0(e.b), .d1(Result), .d2(mem_forward), .sel(ForwardBE), .y(forwarded_b));
    logic acceptE, csr_access, read_intent, write_intent, illegal, fault_now;
    xword_t csr_operand, csr_result;
    privilege_mode_t privilege, target_mode;
    mode_action_t mode_action;
    xword_t target_pc, cause, trap_value;
    logic irq_pending;
    logic [3:0] irq_code;
    logic muldiv_request, muldiv_done;
    xword_t muldiv_result;
    assign muldiv_request = validE && e.muldiv && !irq_pending && !reset;
    assign muldiv_wait = muldiv_request && !muldiv_done;
    assign acceptE = validE && memory_ready && !reset && !muldiv_wait;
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
    logic fp_enabled, illegal_fp;
    assign illegal_fp = e.fp_op == FP_UNSUPPORTED || (e.fp_op != FP_NONE && !fp_enabled);
    csr_unit #(.HART_ID(HART_ID), .HAS_F(HAS_F)) csrs (
        .fp_enabled, .fp_write(issueM && e.fp_write),
        .clk, .reset, .accept(acceptE && csr_access && !irq_pending), .privilege, .mode_action,
        .irq, .irq_pending, .irq_code,
        .trap_pc(e.pc), .trap_cause(cause), .trap_value, .target_mode, .target_pc,
        .addr(e.raw_instr[31:20]), .op(e.csr_op), .read_intent, .write_intent,
        .operand(csr_operand), .old_value(csr_result), .illegal);

    assign fault_now = mode_action == MODE_TRAP;
    assign issueM = acceptE && !fault_now;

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
                fault_pc <= e.pc;
                fault_cause <= cause;
                fault_tval <= trap_value;
            end
        end
    end

    assign src_a = e.word_op ? XLEN'(forwarded_a[31:0]) : forwarded_a;
    assign store_data = (e.word_op || e.fp_op == FP_STORE) ? XLEN'(forwarded_b[31:0]) : forwarded_b;
    alu alu (.a(src_a), .b(e.alu_src ? e.imm : store_data), .alu_ctrl(e.alu_fn),
             .word_op(e.word_op), .alu_out(alu_result), .zero, .signed_less, .unsigned_less);
    assign jalr_target = {alu_result[XLEN-1:1], 1'b0};
    branching_unit bu (
        .raw_instr(e.raw_instr), .funct3(e.funct3), .pc(e.pc), .imm(e.imm),
        .branch_en(e.branch_en), .jump(e.jump), .jalr(e.jalr),
        .acceptE, .zero, .signed_less, .unsigned_less,
        .privilege, .illegal_instr((csr_access && illegal) || illegal_fp), .irq_pending, .irq_code, .target_pc,
        .mode_action, .cause, .trap_value, .redirect, .JalrE, .branch_target);
    assign upper_result = e.upper_imm_only ? e.upper_imm : e.upper_imm + e.pc;

    // Sign injection and moves preserve all payload bits, including signaling NaNs.
    xword_t execute_result;
    always_comb begin
        execute_result = alu_result;
        if (e.muldiv) execute_result = muldiv_result;
        else if (csr_access) execute_result = csr_result;
        else if (HAS_F && e.fp_op inside {FP_TO_X, FP_FROM_X}) execute_result = XLEN'($signed(forwarded_a[31:0]));
        else if (HAS_F && e.fp_op == FP_SIGN) begin
            execute_result = xword_t'(forwarded_a[30:0]);
            case (e.funct3)
                3'd1: execute_result[31] = ~forwarded_b[31];
                3'd2: execute_result[31] = forwarded_a[31] ^ forwarded_b[31];
                default: execute_result[31] = forwarded_b[31];
            endcase
        end
    end

    assign memory_data = '{wb: '{reg_write: e.reg_write, fp_write: e.fp_write,
                                 result_src: e.result_src, rd: e.rd, alu: execute_result,
                                 store_data: store_data, pc4: e.pc4, pc: e.pc,
                                 upper_result: upper_result}, mem_write: e.mem_write, funct3: e.funct3};
endmodule
