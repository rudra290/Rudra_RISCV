`timescale 1ns/1ns
module decode_stage import cpu_pkg::*; (
    input logic clk, StallD, FlushD,
    input fetch_t fetch_data,
    input decode_t ctrl,
    input alu_fn_t alu_fn,
    input logic RegWriteW,
    input reg_id_t RdW,
    input xword_t Result,
    output instr_t decoded,
    output execute_t execute_data
);
    fetch_t d;
    logic unused_ready, unused_valid;
    xword_t rd1, rd2, imm;
    logic word_op;

    // Flush takes priority when a redirect coincides with a decode stall.
    fifo #(.T(fetch_t), .DEPTH(1)) fetch_decode (
        .clk, .flush(FlushD), .in_valid(!StallD), .in_ready(unused_ready), .in_data(fetch_data),
        .out_ready(!StallD), .out_valid(unused_valid), .out_data(d));

    assign decoded = d.instr;
    assign word_op = decoded.r.opcode inside {OP_W, OP_IMM_W};
    reg_file rf (.clk, .wr_en(RegWriteW), .word_read(word_op),
                 .rd_addr1(decoded.r.rs1), .rd_addr2(decoded.r.rs2),
                 .wr_addr(RdW), .wr_data(Result), .rd_data1(rd1), .rd_data2(rd2));
    imm_extend ext (.instr(decoded.raw[31:7]), .immsrc(ctrl.imm_src), .immext(imm));

    assign execute_data = '{reg_write: ctrl.reg_write, mem_write: ctrl.mem_write, jump: ctrl.jump,
                            jalr: ctrl.jalr, branch_en: ctrl.branch_en, alu_src: ctrl.alu_src,
                            word_op: word_op, upper_imm_only: decoded.raw[5],
                            result_src: ctrl.result_src, alu_fn: alu_fn, rs1: decoded.r.rs1,
                            rs2: decoded.r.rs2, rd: decoded.r.rd, funct3: decoded.r.funct3,
                            a: rd1, b: rd2, imm: imm, pc: d.pc, pc4: d.pc4,
                            upper_imm: XLEN'($signed({decoded.raw[31:12], 12'b0}))};
endmodule
