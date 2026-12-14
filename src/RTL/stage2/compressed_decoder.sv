// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module compressed_decoder import cpu_pkg::*; (
    input instr_t instr,
    output instr_t expanded
);
    logic [15:0] c;
    reg_id_t rd, rs2, prime1, prime2;
    logic [5:0] ci;
    logic [11:0] simm, word_offset, double_offset;
    // Displacements omit their implicit zero low bit.
    logic [11:1] jump_disp;
    logic [8:1] branch_disp;
    assign c = instr.raw[15:0];
    assign rd = c[11:7];
    assign rs2 = c[6:2];
    assign prime1 = {2'b01, c[9:7]};
    assign prime2 = {2'b01, c[4:2]};
    assign ci = {c[12], c[6:2]};
    assign simm = {{6{ci[5]}}, ci};
    assign word_offset = {5'b0, c[5], c[12:10], c[6], 2'b0};
    assign double_offset = {4'b0, c[6:5], c[12:10], 3'b0};
    assign jump_disp = {c[12], c[8], c[10:9], c[6], c[7], c[2], c[11], c[5:3]};
    assign branch_disp = {c[12], c[6:5], c[2], c[11:10], c[4:3]};

    function automatic instr_t i_type(logic [11:0] imm, reg_id_t src, funct3_t fn,
                                      reg_id_t dest, opcode_t op);
        return {imm, src, fn, dest, op};
    endfunction
    function automatic instr_t store(logic [11:0] imm, reg_id_t src, reg_id_t base, funct3_t fn,
                                     opcode_t op = STORE);
        return {imm[11:5], src, base, fn, imm[4:0], op};
    endfunction
    function automatic instr_t r_type(logic subtract, reg_id_t src2, reg_id_t src1,
                                      funct3_t fn, reg_id_t dest, opcode_t op);
        return {1'b0, subtract, 5'b0, src2, src1, fn, dest, op};
    endfunction

    always_comb begin
        // Leave unsupported halfwords intact for illegal-instruction trap reporting.
        expanded = {16'd0, c};
        case (c[1:0])
            2'b00: case (c[15:13])
                0: if (c[12:5] != 0) // ADDI4SPN
                    expanded = i_type({2'b0, c[10:7], c[12:11], c[5], c[6], 2'b0},
                                      5'd2, 0, prime2, OP_IMM);
                1: expanded = i_type(double_offset, prime1, 3, prime2, LOAD_FP); // FLD
                2: expanded = i_type(word_offset, prime1, 2, prime2, LOAD);
                3: expanded = i_type(double_offset, prime1, 3, prime2, LOAD);
                5: expanded = store(double_offset, prime2, prime1, 3, STORE_FP); // FSD
                6: expanded = store(word_offset, prime2, prime1, 2);
                7: expanded = store(double_offset, prime2, prime1, 3);
                default: ;
            endcase
            2'b01: case (c[15:13])
                0: expanded = i_type(simm, rd, 0, rd, OP_IMM); // ADDI, NOP
                1: if (rd != 0) expanded = i_type(simm, rd, 0, rd, OP_IMM_W);
                2: expanded = i_type(simm, 0, 0, rd, OP_IMM); // LI
                3: if (ci != 0) begin
                    if (rd == 2) // ADDI16SP
                        expanded = i_type({{3{c[12]}}, c[4:3], c[5], c[2], c[6], 4'b0},
                                          rd, 0, rd, OP_IMM);
                    else expanded = {{{14{ci[5]}}, ci}, rd, LUI};
                end
                4: case (c[11:10])
                    0: expanded = i_type({6'b0, ci}, prime1, 5, prime1, OP_IMM); // SRLI
                    1: expanded = i_type({6'h10, ci}, prime1, 5, prime1, OP_IMM); // SRAI
                    2: expanded = i_type(simm, prime1, 7, prime1, OP_IMM); // ANDI
                    3: case ({c[12], c[6:5]})
                        0: expanded = r_type(1, prime2, prime1, 0, prime1, OP); // SUB
                        1: expanded = r_type(0, prime2, prime1, 4, prime1, OP); // XOR
                        2: expanded = r_type(0, prime2, prime1, 6, prime1, OP); // OR
                        3: expanded = r_type(0, prime2, prime1, 7, prime1, OP); // AND
                        4: expanded = r_type(1, prime2, prime1, 0, prime1, OP_W); // SUBW
                        5: expanded = r_type(0, prime2, prime1, 0, prime1, OP_W); // ADDW
                        default: ;
                    endcase
                endcase
                5: expanded = {jump_disp[11], jump_disp[10:1], {9{jump_disp[11]}}, 5'd0, JAL};
                6, 7: expanded = {{4{branch_disp[8]}}, branch_disp[7:5], 5'd0, prime1,
                                  2'b00, c[13], branch_disp[4:1], branch_disp[8], BRANCH};
            endcase
            2'b10: case (c[15:13])
                0: expanded = i_type({6'b0, ci}, rd, 1, rd, OP_IMM); // SLLI
                1: expanded = i_type({3'b0, c[4:2], c[12], c[6:5], 3'b0}, 2, 3, rd, LOAD_FP); // FLDSP
                2: if (rd != 0)
                    expanded = i_type({4'b0, c[3:2], c[12], c[6:4], 2'b0}, 2, 2, rd, LOAD);
                3: if (rd != 0)
                    expanded = i_type({3'b0, c[4:2], c[12], c[6:5], 3'b0}, 2, 3, rd, LOAD);
                4: if (rs2 != 0) // MV, ADD
                    expanded = r_type(0, rs2, c[12] ? rd : 5'd0, 0, rd, OP);
                else if (rd != 0) // JR, JALR
                    expanded = i_type(0, rd, 0, {4'b0, c[12]}, JALR);
                else if (c[12]) expanded = 32'h00100073; // EBREAK
                5: expanded = store({3'b0, c[9:7], c[12:10], 3'b0}, rs2, 2, 3, STORE_FP); // FSDSP
                6: expanded = store({4'b0, c[8:7], c[12:9], 2'b0}, rs2, 2, 2);
                7: expanded = store({3'b0, c[9:7], c[12:10], 3'b0}, rs2, 2, 3);
                default: ;
            endcase
            2'b11: expanded = instr;
        endcase
    end
endmodule
