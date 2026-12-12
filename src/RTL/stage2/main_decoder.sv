// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module main_decoder import cpu_pkg::*; #(parameter bit HAS_F = 1'b1) (
    input reg_id_t rs2,
    input opcode_t op,
    input funct3_t funct3,
    input funct7_t funct7,
    output decode_t ctrl,
    output logic [1:0] ALUOp
);
    always_comb begin
        ctrl = '0;
        ALUOp = '0;
        priority casez (op)
            LOAD: if (funct3 inside {[3'd0:3'd6]})
                ctrl = '{reg_write: 1, alu_src: 1, result_src: 2'd1, csr_op: CSR_NONE, fp_op: FP_NONE, default: '0};
            OP_IMM: begin
                ctrl = '{reg_write: 1, alu_src: 1, csr_op: CSR_NONE, fp_op: FP_NONE, default: '0};
                ALUOp = 2'd2;
                if ((funct3 == 3'b001 && funct7[6:1] != 0) ||
                    (funct3 == 3'b101 && !(funct7[6:1] inside {6'h00, 6'h10}))) begin
                    // Only shift-immediate instructions constrain the high bits.
                    ctrl = '0;
                    ALUOp = '0;
                end
            end
            OP_IMM_W: begin
                ctrl = '{reg_write: 1, alu_src: 1, csr_op: CSR_NONE, fp_op: FP_NONE, default: '0};
                ALUOp = 2'd2;
            end
            STORE: if (funct3 inside {[3'd0:3'd3]})
                ctrl = '{imm_src: 2'd1, alu_src: 1, mem_write: 1, csr_op: CSR_NONE, fp_op: FP_NONE, default: '0};
            OP, OP_W: begin
                if (funct7 == FUNCT7_MULDIV) begin
                    // OP-32 defines MULW and the four divide/remainder forms.
                    ctrl.muldiv = op == OP || funct3 == 3'b000 || funct3[2];
                    ctrl.reg_write = ctrl.muldiv;
                end else begin
                    ctrl = '{reg_write: 1, imm_src: 'x, csr_op: CSR_NONE, fp_op: FP_NONE, default: '0};
                    ALUOp = 2'd2;
                end
            end
            7'b0?10111: begin // LUI or AUIPC, bit 5 selects the upper result.
                ctrl = '{reg_write: 1, imm_src: 'x, alu_src: 'x, result_src: 2'd3, csr_op: CSR_NONE, fp_op: FP_NONE, default: '0};
                ALUOp = 'x;
            end
            BRANCH: begin
                ctrl = '{imm_src: 2'd2, branch_en: 1, csr_op: CSR_NONE, fp_op: FP_NONE, default: '0};
                ALUOp = 2'd1;
            end
            JALR: ctrl = '{reg_write: 1, alu_src: 1, result_src: 2'd2, jalr: 1, csr_op: CSR_NONE, fp_op: FP_NONE, default: '0};
            JAL:  ctrl = '{reg_write: 1, imm_src: 2'd3, result_src: 2'd2, jump: 1, csr_op: CSR_NONE, fp_op: FP_NONE, default: '0};
            LOAD_FP, STORE_FP, OP_FP, MADD, MSUB, NMSUB, NMADD: begin
                // Recognize the whole opcode space even in integer-only builds.
                ctrl.fp_op = FP_UNSUPPORTED;
                if (HAS_F && op == LOAD_FP && funct3 == 3'b010) begin
                    ctrl.fp_op = FP_LOAD;
                    ctrl.alu_src = 1;
                    ctrl.result_src = 2'd1;
                end else if (HAS_F && op == STORE_FP && funct3 == 3'b010) begin
                    ctrl.fp_op = FP_STORE;
                    ctrl.mem_write = 1;
                    ctrl.alu_src = 1;
                    ctrl.imm_src = 2'd1;
                end else if (HAS_F && op == OP_FP) begin
                    case (funct7)
                        7'h00: ctrl.fp_op = FP_ADD;
                        7'h04: ctrl.fp_op = FP_SUB;
                        7'h08: ctrl.fp_op = FP_MUL;
                        7'h0c: ctrl.fp_op = FP_DIV;
                        7'h2c: if (rs2 == 0) ctrl.fp_op = FP_SQRT;
                        7'h10: if (funct3 <= 2) ctrl.fp_op = FP_SIGN;
                        7'h14: if (funct3 <= 1) ctrl.fp_op = FP_MINMAX;
                        7'h50: if (funct3 <= 2) begin
                            ctrl.fp_op = FP_COMPARE;
                            ctrl.reg_write = 1;
                        end
                        7'h60: if (rs2 <= 3) begin
                            ctrl.fp_op = FP_TO_INT;
                            ctrl.reg_write = 1;
                        end
                        7'h68: if (rs2 <= 3) ctrl.fp_op = FP_FROM_INT;
                        7'h70: if (rs2 == 0 && funct3 <= 1) begin
                            ctrl.fp_op = funct3 == 0 ? FP_TO_X : FP_CLASS;
                            ctrl.reg_write = 1;
                        end
                        7'h78: if (rs2 == 0 && funct3 == 0) ctrl.fp_op = FP_FROM_X;
                        default: ;
                    endcase
                end else if (HAS_F && funct7[1:0] == 2'b00) begin
                    // R4 encodes the format in bits 26:25 and rs3 in bits 31:27.
                    case (op)
                        MADD:  ctrl.fp_op = FP_MADD;
                        MSUB:  ctrl.fp_op = FP_MSUB;
                        NMSUB: ctrl.fp_op = FP_NMSUB;
                        NMADD: ctrl.fp_op = FP_NMADD;
                        default: ;
                    endcase
                end
            end
            SYSTEM: begin
                case (funct3)
                    3'b001, 3'b101: ctrl.csr_op = CSR_WRITE;
                    3'b010, 3'b110: ctrl.csr_op = CSR_SET;
                    3'b011, 3'b111: ctrl.csr_op = CSR_CLEAR;
                    3'b100: ctrl.csr_op = CSR_RESERVED;
                    default: ctrl.csr_op = CSR_NONE;
                endcase
                ctrl.reg_write = ctrl.csr_op inside {CSR_WRITE, CSR_SET, CSR_CLEAR};
            end
            default: ;
        endcase
    end
endmodule
