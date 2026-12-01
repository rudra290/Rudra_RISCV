`timescale 1ns/1ns
module main_decoder import cpu_pkg::*; (
    input opcode_t op,
    input logic [2:0] funct3,
    input logic [5:0] funct6,
    output decode_t ctrl,
    output logic [1:0] ALUOp
);
    always_comb begin
        ctrl = '0;
        ALUOp = '0;
        priority casez (op)
            LOAD: if (funct3 inside {[3'd0:3'd6]})
                ctrl = '{reg_write: 1, alu_src: 1, result_src: 2'd1, default: '0};
            OP_IMM: begin
                ctrl = '{reg_write: 1, alu_src: 1, default: '0};
                ALUOp = 2'd2;
                if ((funct3 == 3'b001 && funct6 != 0) ||
                    (funct3 == 3'b101 && !(funct6 inside {6'h00, 6'h10}))) begin
                    // Only shift-immediate instructions constrain the high bits.
                    ctrl = '0;
                    ALUOp = '0;
                end
            end
            OP_IMM_W: begin
                ctrl = '{reg_write: 1, alu_src: 1, default: '0};
                ALUOp = 2'd2;
            end
            STORE: if (funct3 inside {[3'd0:3'd3]})
                ctrl = '{imm_src: 2'd1, alu_src: 1, mem_write: 1, default: '0};
            OP: begin
                ctrl = '{reg_write: 1, imm_src: 'x, default: '0};
                ALUOp = 2'd2;
            end
            7'b0?10111: begin // LUI or AUIPC, bit 5 selects the upper result.
                ctrl = '{reg_write: 1, imm_src: 'x, alu_src: 'x, result_src: 2'd3, default: '0};
                ALUOp = 'x;
            end
            OP_W: begin
                ctrl = '{reg_write: 1, imm_src: 'x, default: '0};
                ALUOp = 2'd2;
            end
            BRANCH: begin
                ctrl = '{imm_src: 2'd2, branch_en: 1, default: '0};
                ALUOp = 2'd1;
            end
            JALR: ctrl = '{reg_write: 1, alu_src: 1, result_src: 2'd2, jalr: 1, default: '0};
            JAL:  ctrl = '{reg_write: 1, imm_src: 2'd3, result_src: 2'd2, jump: 1, default: '0};
            default: ;
        endcase
    end
endmodule
