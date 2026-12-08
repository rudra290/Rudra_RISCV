`timescale 1ns/1ns
module execute_stage import cpu_pkg::*; #(parameter xword_t HART_ID = '0) (
    input logic clk, reset, FlushE, validD, memory_ready,
    output logic issueM, fault_valid,
    output xword_t fault_pc, fault_cause, fault_tval,
    input execute_t execute_data,
    input logic [1:0] ForwardAE, ForwardBE,
    input xword_t Result, mem_forward,
    output reg_id_t Rs1E, Rs2E, RdE,
    output logic [1:0] ResultSrcE,
    output logic redirect, JalrE,
    output xword_t branch_target, jalr_target,
    output memory_t memory_data,
    input irq_inputs_t irq
);
    execute_t e;
    logic unused_ready, validE;
    xword_t forwarded_a, forwarded_b, src_a, store_data, alu_result, upper_result;
    logic taken, zero, signed_less, unsigned_less;

    fifo #(.T(execute_t), .DEPTH(1)) decode_execute (
        .clk, .flush(FlushE), .in_valid(validD), .in_ready(unused_ready), .in_data(execute_data),
        .out_ready(1'b1), .out_valid(validE), .out_data(e));

    assign {Rs1E, Rs2E, RdE, ResultSrcE} = {e.rs1, e.rs2, e.rd, e.result_src};
    mux3 #(XLEN) bypass_a (.d0(e.a), .d1(Result), .d2(mem_forward), .sel(ForwardAE), .y(forwarded_a));
    mux3 #(XLEN) bypass_b (.d0(e.b), .d1(Result), .d2(mem_forward), .sel(ForwardBE), .y(forwarded_b));
    logic acceptE, csr_access, read_intent, write_intent, illegal, fault_now;
    xword_t csr_operand, csr_result;
    privilege_mode_t privilege, target_mode;
    mode_action_t mode_action;
    xword_t target_pc, cause, trap_value;
    logic irq_pending;
    logic [3:0] irq_code;
    logic system_instruction, ecall, ebreak, mret, sret, wfi, sfence, illegal_system;
    assign system_instruction = e.raw_instr[6:0] == SYSTEM && e.funct3 == 0;
    assign ecall = e.raw_instr == 32'h00000073;
    assign ebreak = e.raw_instr == 32'h00100073;
    assign mret = e.raw_instr == 32'h30200073;
    assign sret = e.raw_instr == 32'h10200073;
    assign wfi = e.raw_instr == 32'h10500073;
    // SFENCE.VMA permits both register operands and requires rd=x0.
    assign sfence = (e.raw_instr & 32'hfe007fff) == 32'h12000073;
    assign illegal_system = system_instruction &&
        !(ecall || ebreak ||
          (mret && privilege == PRIV_M) || ((sret || wfi || sfence) && privilege != PRIV_U));
    assign acceptE = validE && memory_ready && !reset;
    assign csr_access = e.csr_op != CSR_NONE;
    assign csr_operand = e.funct3[2] ? xword_t'(e.raw_instr[19:15]) : forwarded_a;
    assign read_intent = (e.csr_op inside {CSR_SET, CSR_CLEAR}) ||
                         (e.csr_op == CSR_WRITE && e.rd != 0);
    assign write_intent = (e.csr_op == CSR_WRITE) ||
                          ((e.csr_op inside {CSR_SET, CSR_CLEAR}) && e.raw_instr[19:15] != 0);

    csr_unit #(.HART_ID(HART_ID)) csrs (
        .clk, .reset, .accept(acceptE && csr_access && !irq_pending), .privilege, .mode_action,
        .irq, .irq_pending, .irq_code,
        .trap_pc(e.pc), .trap_cause(cause), .trap_value, .target_mode, .target_pc,
        .addr(e.raw_instr[31:20]), .op(e.csr_op), .read_intent, .write_intent,
        .operand(csr_operand), .old_value(csr_result), .illegal);

    always_comb begin
        mode_action = MODE_KEEP;
        cause = 64'd2;
        trap_value = xword_t'(e.raw_instr);
        if (acceptE) begin
            // Sample before E executes: xepc identifies the instruction to retry.
            if (irq_pending) begin
                mode_action = MODE_TRAP;
                cause = {1'b1, 59'd0, irq_code};
                trap_value = '0;
            end else if ((csr_access && illegal) || illegal_system) mode_action = MODE_TRAP;
            else if (ecall) begin
                mode_action = MODE_TRAP;
                cause = 64'd8 + xword_t'(privilege);
                trap_value = '0;
            end else if (ebreak) begin
                mode_action = MODE_TRAP;
                cause = 64'd3;
                trap_value = e.pc;
            end else if (mret) mode_action = MODE_MRET;
            else if (sret) mode_action = MODE_SRET;
        end
    end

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
    assign store_data = e.word_op ? XLEN'(forwarded_b[31:0]) : forwarded_b;
    alu alu (.a(src_a), .b(e.alu_src ? e.imm : store_data), .alu_ctrl(e.alu_fn),
             .word_op(e.word_op), .alu_out(alu_result), .zero, .signed_less, .unsigned_less);
    branching_unit bu (.funct3(e.funct3), .Zero(zero), .SignedLess(signed_less),
                       .UnsignedLess(unsigned_less), .Branch(taken));
    assign JalrE = acceptE && e.jalr && mode_action == MODE_KEEP;
    assign redirect = mode_action != MODE_KEEP || (acceptE && ((e.branch_en && taken) || e.jump));
    assign branch_target = mode_action != MODE_KEEP ? target_pc : e.pc + e.imm;
    assign jalr_target = {alu_result[XLEN-1:1], 1'b0};
    assign upper_result = e.upper_imm_only ? e.upper_imm : e.upper_imm + e.pc;

    assign memory_data = '{wb: '{reg_write: e.reg_write, result_src: e.result_src, rd: e.rd,
                                 alu: csr_access ? csr_result : alu_result, store_data: store_data, pc4: e.pc4, pc: e.pc,
                                 upper_result: upper_result}, mem_write: e.mem_write, funct3: e.funct3};
endmodule
