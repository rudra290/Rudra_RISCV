// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module decode_stage import cpu_pkg::*; (
    input logic clk, StallD, FlushD, fetch_valid,
    input fetch_t fetch_data,
    input decode_t ctrl,
    input alu_fn_t alu_fn,
    input logic RegWriteW,
    input reg_tag_t RdW,
    input xword_t Result,
    output logic validD,
    output instr_t decoded,
    output execute_t execute_data
);
    fetch_t d;
    logic unused_ready;
    xword_t rd1, rd2, imm, upper_imm, unused_rd3;
    reg_id_t rs1, rs2, rs3;
    xword_t fp_a, fp_b, fp_c;
    logic word_op, csr_access, fp_rs1, fp_rs2, fp_rs3, arithmetic;

    // Flush takes priority when a redirect coincides with a decode stall.
    fifo #(.T(fetch_t), .DEPTH(1)) fetch_decode (
        .clk, .flush(FlushD), .in_valid(fetch_valid && !StallD), .in_ready(unused_ready), .in_data(fetch_data),
        .out_ready(!StallD), .out_valid(validD), .out_data(d));

    compressed_decoder expand (.instr(d.instr), .expanded(decoded));
    assign word_op = decoded.r.opcode inside {OP_W, OP_IMM_W};
    // Immediate and CSR address fields do not create GPR dependencies.
    assign csr_access = ctrl.csr_op != CSR_NONE;
    assign arithmetic = fp_computes(ctrl.fp_op);
    assign fp_rs3 = fp_fused(ctrl.fp_op);
    assign rs3 = fp_rs3 ? decoded.raw[31:27] : 5'd0;
    assign fp_rs1 = ctrl.fp_op inside {FP_TO_X, FP_SIGN, FP_MINMAX, FP_COMPARE, FP_CLASS} ||
                    (arithmetic && ctrl.fp_op != FP_FROM_INT);
    assign fp_rs2 = ctrl.fp_op inside {FP_STORE, FP_SIGN, FP_MINMAX, FP_COMPARE} ||
                    (arithmetic && !(ctrl.fp_op inside {FP_TO_INT, FP_FROM_INT, FP_SQRT, FP_CVT}));
    assign rs1 = csr_access && decoded.r.funct3[2] ? 5'd0 : decoded.r.rs1;
    assign rs2 = csr_access || (ctrl.fp_op != FP_NONE && !fp_rs2) ? 5'd0 : decoded.r.rs2;
    reg_file rf (.clk, .wr_en(RegWriteW && !RdW.fp), .word_read(word_op),
                 .rd_addr1(rs1), .rd_addr2(rs2), .rd_addr3('0), .rd_data3(unused_rd3),
                 .wr_addr(RdW.index), .wr_data(Result), .rd_data1(rd1), .rd_data2(rd2));
    reg_file #(.HARDWIRE_ZERO(0)) frf (
        .clk, .wr_en(RegWriteW && RdW.fp), .word_read(1'b0), .rd_addr1(rs1), .rd_addr2(rs2),
        .rd_addr3(rs3), .rd_data3(fp_c),
        .wr_addr(RdW.index), .wr_data(Result), .rd_data1(fp_a), .rd_data2(fp_b));
    imm_extend ext (.instr(decoded.raw[31:7]), .immsrc(ctrl.imm_src), .immext(imm));
    // LUI and AUIPC use the same immediate register as branches and jumps.
    assign upper_imm = XLEN'($signed({decoded.raw[31:12], 12'b0}));

    assign execute_data = '{fetch_fault: d.fetch_fault, fault_upper: d.fault_upper,
                            csr_op: ctrl.csr_op, muldiv: ctrl.muldiv, raw_instr: decoded.raw,
                            fp_op: ctrl.fp_op,
                            fp_write: ctrl.fp_op inside {FP_LOAD, FP_FROM_X, FP_SIGN, FP_MINMAX} ||
                                      (arithmetic && ctrl.fp_op != FP_TO_INT),
                            reg_write: ctrl.reg_write && (!csr_access || decoded.r.rd != 0),
                            mem_write: ctrl.mem_write, jump: ctrl.jump,
                            jalr: ctrl.jalr, branch_en: ctrl.branch_en, alu_src: ctrl.alu_src,
                            word_op: word_op,
                            result_src: ctrl.result_src, alu_fn: alu_fn,
                            rs1: {fp_rs1, rs1}, rs2: {fp_rs2, rs2},
                            rs3: {fp_rs3, rs3}, c: fp_c,
                            rd: decoded.r.rd, funct3: decoded.r.funct3,
                            a: fp_rs1 ? fp_a : rd1,
                            b: fp_rs2 ? fp_b : rd2,
                            imm: ctrl.result_src == 2'd3 ? upper_imm : imm,
                            pc: d.pc, pc4: d.pc4, pred: d.pred};
endmodule
