`timescale 1ns/1ns
module datapath import cpu_pkg::*; #(
    parameter xword_t RESET_PC = '0
) (
    input logic clk, reset,
    input decode_t ctrl,
    input alu_fn_t alu_fn,
    output instr_t decoded,
    output logic MemWriteM,
    output xword_t PC,
    input logic [31:0] Instr,
    output xword_t Mem_WrAddr, Mem_WrData,
    input xword_t ReadData,
    output xword_t Result, PCW, ALUResultW, WriteDataW,
    output logic [2:0] funct3
);
    fetch_t fetch_data, d;
    execute_t execute_data, e;
    memory_t memory_data, m;
    writeback_t writeback_data, w;

    // In this fixed-latency pipeline each boundary advances or holds as a unit.
    // Empty FIFOs drive a zero control/data bubble, including at power-up.
    logic [3:0] unused_ready, unused_valid;
    xword_t pc_next, pc4, rd1, rd2, imm, alu_result, upper_result;
    xword_t forwarded_a, forwarded_b, mem_forward, src_a, store_data;
    logic StallF, StallD, FlushD, FlushE, taken, redirect, word_op;
    logic zero, signed_less, unsigned_less;
    logic [1:0] ForwardAE, ForwardBE;

    assign pc4 = PC + XLEN'(4);
    assign redirect = (e.branch_en & taken) || e.jump;
    assign pc_next = e.jalr ? {alu_result[XLEN-1:1], 1'b0} :
                     redirect ? e.pc + e.imm : pc4;
    reset_ff #(.WIDTH(XLEN), .RESET_VALUE(RESET_PC)) pcreg
        (.clk, .rst(reset), .clr(StallF), .d(pc_next), .q(PC));

    // A redirect clears decode even when a load-use stall holds fetch.
    assign fetch_data = '{instr: Instr, pc: PC, pc4: pc4};
    fifo #(.T(fetch_t), .DEPTH(1)) fetch_decode (
        .clk, .flush(FlushD), .in_valid(!StallD), .in_ready(unused_ready[0]), .in_data(fetch_data),
        .out_ready(!StallD), .out_valid(unused_valid[0]), .out_data(d));
    assign decoded = d.instr;
    assign word_op = decoded.r.opcode inside {OP_W, OP_IMM_W};
    reg_file rf (.clk, .wr_en(w.wb.reg_write), .word_read(word_op),
                 .rd_addr1(decoded.r.rs1), .rd_addr2(decoded.r.rs2),
                 .wr_addr(w.wb.rd), .wr_data(Result), .rd_data1(rd1), .rd_data2(rd2));
    imm_extend ext (.instr(decoded.raw[31:7]), .immsrc(ctrl.imm_src), .immext(imm));

    assign execute_data = '{reg_write: ctrl.reg_write, mem_write: ctrl.mem_write, jump: ctrl.jump,
                    jalr: ctrl.jalr, branch_en: ctrl.branch_en, alu_src: ctrl.alu_src,
                    word_op: word_op, upper_imm_only: decoded.raw[5],
                    result_src: ctrl.result_src, alu_fn: alu_fn, rs1: decoded.r.rs1,
                    rs2: decoded.r.rs2, rd: decoded.r.rd, funct3: decoded.r.funct3,
                    a: rd1, b: rd2, imm: imm, pc: d.pc, pc4: d.pc4,
                    upper_imm: XLEN'($signed({decoded.raw[31:12], 12'b0}))};
    fifo #(.T(execute_t), .DEPTH(1)) decode_execute (
        .clk, .flush(FlushE), .in_valid(1'b1), .in_ready(unused_ready[1]), .in_data(execute_data),
        .out_ready(1'b1), .out_valid(unused_valid[1]), .out_data(e));

    // Loads become available in writeback. Other results bypass from memory.
    assign mem_forward = m.wb.result_src[1] ?
        (m.wb.result_src[0] ? m.wb.upper_result : m.wb.pc4) : m.wb.alu;
    mux3 #(XLEN) bypass_a (.d0(e.a), .d1(Result), .d2(mem_forward), .sel(ForwardAE), .y(forwarded_a));
    mux3 #(XLEN) bypass_b (.d0(e.b), .d1(Result), .d2(mem_forward), .sel(ForwardBE), .y(forwarded_b));
    assign src_a = e.word_op ? XLEN'(forwarded_a[31:0]) : forwarded_a;
    assign store_data = e.word_op ? XLEN'(forwarded_b[31:0]) : forwarded_b;
    alu alu (.a(src_a), .b(e.alu_src ? e.imm : store_data), .alu_ctrl(e.alu_fn),
             .word_op(e.word_op), .alu_out(alu_result), .zero, .signed_less, .unsigned_less);
    branching_unit bu (.funct3(e.funct3), .Zero(zero), .SignedLess(signed_less),
                       .UnsignedLess(unsigned_less), .Branch(taken));
    assign upper_result = e.upper_imm_only ? e.upper_imm : e.upper_imm + e.pc;

    assign memory_data = '{wb: '{reg_write: e.reg_write, result_src: e.result_src, rd: e.rd,
                     alu: alu_result, store_data: store_data, pc4: e.pc4, pc: e.pc,
                     upper_result: upper_result}, mem_write: e.mem_write, funct3: e.funct3};
    fifo #(.T(memory_t), .DEPTH(1)) execute_memory (
        .clk, .flush(1'b0), .in_valid(1'b1), .in_ready(unused_ready[2]), .in_data(memory_data),
        .out_ready(1'b1), .out_valid(unused_valid[2]), .out_data(m));

    assign writeback_data = '{wb: m.wb, load_data: ReadData};
    fifo #(.T(writeback_t), .DEPTH(1)) memory_writeback (
        .clk, .flush(1'b0), .in_valid(1'b1), .in_ready(unused_ready[3]), .in_data(writeback_data),
        .out_ready(1'b1), .out_valid(unused_valid[3]), .out_data(w));

    hazards_unit hu (.Rs1D(decoded.r.rs1), .Rs2D(decoded.r.rs2), .Rs1E(e.rs1),
                     .Rs2E(e.rs2), .RdE(e.rd), .PCSrc(redirect), .ResultSrcE(e.result_src),
                     .RdM(m.wb.rd), .RegWriteM(m.wb.reg_write), .RdW(w.wb.rd),
                     .RegWriteW(w.wb.reg_write), .JalrE(e.jalr), .*);
    assign {MemWriteM, funct3, Mem_WrAddr, Mem_WrData} =
           {m.mem_write, m.funct3, m.wb.alu, m.wb.store_data};
    writeback wb (.w, .PCW, .ALUResultW, .WriteDataW, .Result);
endmodule
