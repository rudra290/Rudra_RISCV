`timescale 1ns/1ns
module decode_stage import cpu_pkg::*; (
    input logic clk, StallD, FlushD,
    input fetch_t fetch_data,
    input decode_t ctrl,
    input alu_fn_t alu_fn,
    input logic RegWriteW,
    input reg_id_t RdW,
    input xword_t Result,
    output logic validD,
    output instr_t decoded,
    output execute_t execute_data
);
    fetch_t d;
    logic unused_ready;
    xword_t rd1, rd2, imm;
    reg_id_t rs1, rs2;
    logic word_op, csr_access;

    // Flush takes priority when a redirect coincides with a decode stall.
    fifo #(.T(fetch_t), .DEPTH(1)) fetch_decode (
        .clk, .flush(FlushD), .in_valid(!StallD), .in_ready(unused_ready), .in_data(fetch_data),
        .out_ready(!StallD), .out_valid(validD), .out_data(d));

    compressed_decoder expand (.instr(d.instr), .expanded(decoded));
    assign word_op = decoded.r.opcode inside {OP_W, OP_IMM_W};
    // Immediate and CSR address fields do not create GPR dependencies.
    assign csr_access = ctrl.csr_op != CSR_NONE;
    assign rs1 = csr_access && decoded.r.funct3[2] ? 5'd0 : decoded.r.rs1;
    assign rs2 = csr_access ? 5'd0 : decoded.r.rs2;
    reg_file rf (.clk, .wr_en(RegWriteW), .word_read(word_op),
                 .rd_addr1(rs1), .rd_addr2(rs2),
                 .wr_addr(RdW), .wr_data(Result), .rd_data1(rd1), .rd_data2(rd2));
    imm_extend ext (.instr(decoded.raw[31:7]), .immsrc(ctrl.imm_src), .immext(imm));

    assign execute_data = '{csr_op: ctrl.csr_op, muldiv: ctrl.muldiv, raw_instr: decoded.raw,
                            reg_write: ctrl.reg_write && (!csr_access || decoded.r.rd != 0),
                            mem_write: ctrl.mem_write, jump: ctrl.jump,
                            jalr: ctrl.jalr, branch_en: ctrl.branch_en, alu_src: ctrl.alu_src,
                            word_op: word_op, upper_imm_only: decoded.raw[5],
                            result_src: ctrl.result_src, alu_fn: alu_fn,
                            rs1: rs1, rs2: rs2, rd: decoded.r.rd, funct3: decoded.r.funct3,
                            a: rd1, b: rd2, imm: imm, pc: d.pc, pc4: d.pc4,
                            upper_imm: XLEN'($signed({decoded.raw[31:12], 12'b0}))};
endmodule
