// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module branching_unit import cpu_pkg::*; (
    input logic [31:0] raw_instr,
    input funct3_t funct3,
    input xword_t pc, imm,
    input fp_op_t fp_op,
    input xword_t data_addr,
    input logic branch_en, jump, jalr,
    input logic acceptE, zero, signed_less, unsigned_less,
    input privilege_mode_t privilege,
    input logic illegal_instr, irq_pending,
    input logic [3:0] irq_code,
    input xword_t target_pc,
    output mode_action_t mode_action,
    output xword_t cause, trap_value,
    output logic redirect, JalrE,
    output xword_t branch_target
);
    logic taken;

    always_comb begin
        unique case (funct3)
            3'b000: taken = zero;           // BEQ
            3'b001: taken = !zero;          // BNE
            3'b100: taken = signed_less;    // BLT
            3'b101: taken = !signed_less;   // BGE
            3'b110: taken = unsigned_less;  // BLTU
            3'b111: taken = !unsigned_less; // BGEU
            default: taken = 1'b0;
        endcase
    end

    always_comb begin
        mode_action = MODE_KEEP;
        cause = 64'd2;
        trap_value = xword_t'(raw_instr);
        if (acceptE) begin
            // An interrupt saves this instruction's PC so it can be retried.
            if (irq_pending) begin
                mode_action = MODE_TRAP;
                cause = {1'b1, 59'd0, irq_code};
                trap_value = '0;
            end else if (illegal_instr || raw_instr[1:0] != 2'b11) begin
                mode_action = MODE_TRAP;
            end else if ((fp_op inside {FP_LOAD, FP_STORE}) && data_addr[1:0] != 0) begin
                // The word RAM cannot service a transfer spanning two words.
                mode_action = MODE_TRAP;
                cause = fp_op == FP_LOAD ? 64'd4 : 64'd6;
                trap_value = data_addr;
            end else if (raw_instr[6:0] == SYSTEM && funct3 == 0) begin
                case (raw_instr)
                    32'h00000073: begin // ECALL
                        mode_action = MODE_TRAP;
                        cause = 64'd8 + xword_t'(privilege);
                        trap_value = '0;
                    end
                    32'h00100073: begin // EBREAK
                        mode_action = MODE_TRAP;
                        cause = 64'd3;
                        trap_value = pc;
                    end
                    32'h30200073: mode_action = privilege == PRIV_M ? MODE_MRET : MODE_TRAP;
                    32'h10200073: mode_action = privilege != PRIV_U ? MODE_SRET : MODE_TRAP;
                    32'h10500073: mode_action = privilege != PRIV_U ? MODE_KEEP : MODE_TRAP; // WFI
                    default: begin
                        // SFENCE.VMA permits both register operands and requires rd=x0.
                        if ((raw_instr & 32'hfe007fff) != 32'h12000073 || privilege == PRIV_U)
                            mode_action = MODE_TRAP;
                    end
                endcase
            end
        end
    end

    assign JalrE = acceptE && jalr && mode_action == MODE_KEEP;
    assign redirect = mode_action != MODE_KEEP || (acceptE && ((branch_en && taken) || jump));
    assign branch_target = mode_action != MODE_KEEP ? target_pc : pc + imm;
endmodule
