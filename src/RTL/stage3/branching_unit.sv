// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module branching_unit import cpu_pkg::*; (
    input logic [31:0] raw_instr,
    input funct3_t funct3,
    input xword_t pc, pc4, imm, jalr_target,
    input memory_fault_t memory_fault,
    input logic load, store, fetch_fault, fault_upper,
    input xword_t data_addr,
    input logic branch_en, jump, jalr,
    input logic acceptE, zero, signed_less, unsigned_less,
    input privilege_mode_t privilege,
    input supervisor_traps_t supervisor_traps,
    input logic illegal_instr, irq_pending,
    input logic [3:0] irq_code,
    input xword_t target_pc,
    input bpu_pred_t pred,
    output mode_action_t mode_action,
    output xword_t cause, trap_value, trap_pc,
    output logic redirect,
    output xword_t branch_target, pc_relative,
    output bpu_update_t bpu_update
);
    localparam logic [31:0] INSN_ECALL  = 32'h0000_0073;
    localparam logic [31:0] INSN_EBREAK = 32'h0010_0073;
    localparam logic [31:0] INSN_MRET   = 32'h3020_0073;
    localparam logic [31:0] INSN_SRET   = 32'h1020_0073;
    localparam logic [31:0] INSN_WFI    = 32'h1050_0073;
    // SFENCE.VMA accepts any rs1 and rs2 and requires rd=x0.
    localparam logic [31:0] INSN_SFENCE_VMA = 32'b0001001_?????_?????_000_00000_1110011;

    logic branch_taken, mode_redirect;
    // One-hot enables avoid a chain of XLEN-wide priority multiplexers.
    typedef enum logic [2:0] {
        TVAL_ZERO  = 3'b000,
        TVAL_INSTR = 3'b001,
        TVAL_ADDR  = 3'b010,
        TVAL_PC    = 3'b100
    } tval_source_t;
    tval_source_t tval_source;

    // Each branch pair shares a comparison. Bit 0 selects its inverse.
    always_comb begin
        unique case (funct3[2:1])
            2'b00: branch_taken = zero          ^ funct3[0]; // BEQ / BNE
            2'b10: branch_taken = signed_less   ^ funct3[0]; // BLT / BGE
            2'b11: branch_taken = unsigned_less ^ funct3[0]; // BLTU / BGEU
            default: branch_taken = 1'b0;
        endcase
    end

    always_comb begin
        mode_action = MODE_KEEP;
        // Illegal-instruction traps report the raw instruction in tval.
        cause = 64'd2;
        tval_source = TVAL_INSTR;

        // A late M error is older than any E instruction or pending interrupt.
        if (memory_fault.valid) begin
            mode_action = MODE_TRAP;
            cause = memory_fault.store ? 64'd7 : 64'd5;
            tval_source = TVAL_ADDR;
        end else if (acceptE) begin
            // An interrupt saves this instruction's PC so it can be retried.
            if (irq_pending) begin
                mode_action = MODE_TRAP;
                cause = {1'b1, 59'd0, irq_code};
                tval_source = TVAL_ZERO;
            end else if (pc[0] || fetch_fault) begin
                mode_action = MODE_TRAP;
                cause = pc[0] ? 64'd0 : 64'd1;
                tval_source = TVAL_PC;
            end else if (illegal_instr || raw_instr[1:0] != 2'b11) begin
                mode_action = MODE_TRAP;
            end else if ((load || store) &&
                         !tl_pkg::aligned(funct3[1:0], data_addr[2:0])) begin
                mode_action = MODE_TRAP;
                cause = load ? 64'd4 : 64'd6;
                tval_source = TVAL_ADDR;
            end else if (raw_instr[6:0] == SYSTEM && funct3 == 0) begin
                // SYSTEM instructions with funct3=0 default to an illegal-instruction trap.
                // The CSR unit handles trap delegation and selects the trap or return PC.
                mode_action = MODE_TRAP;
                case (raw_instr) inside
                    INSN_ECALL: begin
                        // The calling mode selects cause 8 (U), 9 (S), or 11 (M).
                        cause = 64'd8 | xword_t'(privilege);
                        tval_source = TVAL_ZERO;
                    end
                    INSN_EBREAK: begin
                        cause = 64'd3;
                        tval_source = TVAL_PC;
                    end
                    // In S-mode a set control leaves the illegal-instruction trap in place.
                    INSN_MRET: mode_action = privilege == PRIV_M ? MODE_MRET : MODE_TRAP;
                    INSN_SRET: if (privilege != PRIV_U && !supervisor_traps.tsr) mode_action = MODE_SRET;
                    INSN_WFI:  if (privilege != PRIV_U && !supervisor_traps.tw)  mode_action = MODE_KEEP;
                    INSN_SFENCE_VMA:
                        if (privilege != PRIV_U && !supervisor_traps.tvm) mode_action = MODE_KEEP;
                    default: ;
                endcase
            end
        end
    end

    // Select at most one tval source. Interrupts and ECALL report zero.
    assign trap_pc = memory_fault.valid ? memory_fault.pc : pc;
    assign trap_value = ({XLEN{tval_source[0]}} & xword_t'(raw_instr)) |
                        ({XLEN{tval_source[1]}} & (memory_fault.valid ? memory_fault.address : data_addr)) |
                        ({XLEN{tval_source[2]}} & (fault_upper && !pc[0] ? pc + 2 : pc));

    logic actual_taken, mispredict, is_ctrl;
    xword_t actual_target;

    assign mode_redirect = mode_action != MODE_KEEP;
    assign actual_taken = (branch_en && branch_taken) || jump || jalr;
    assign actual_target = jalr ? jalr_target : (actual_taken ? pc_relative : pc4);
    assign mispredict = acceptE && !mode_redirect &&
                        ((actual_taken != pred.pred_taken) ||
                         (actual_taken && (actual_target != pred.pred_target)));
    assign redirect = mode_redirect || mispredict;
    // AUIPC uses the same PC-relative sum as branches and JAL.
    assign pc_relative = pc + imm;
    assign branch_target = mode_redirect ? target_pc : actual_target;

    assign is_ctrl = branch_en || jump || jalr;
    assign bpu_update = '{
        valid: acceptE && !mode_redirect && (is_ctrl || pred.pred_taken),
        is_ctrl: is_ctrl,
        is_branch: branch_en,
        is_uncond: jump || jalr,
        taken: actual_taken,
        pc: pc,
        target: actual_target
    };
endmodule
