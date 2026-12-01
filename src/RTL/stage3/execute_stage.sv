`timescale 1ns/1ns
module execute_stage import cpu_pkg::*; (
    input logic clk, FlushE,
    input execute_t execute_data,
    input logic [1:0] ForwardAE, ForwardBE,
    input xword_t Result, mem_forward,
    output reg_id_t Rs1E, Rs2E, RdE,
    output logic [1:0] ResultSrcE,
    output logic redirect, JalrE,
    output xword_t branch_target, jalr_target,
    output memory_t memory_data
);
    execute_t e;
    logic unused_ready, unused_valid;
    xword_t forwarded_a, forwarded_b, src_a, store_data, alu_result, upper_result;
    logic taken, zero, signed_less, unsigned_less;

    fifo #(.T(execute_t), .DEPTH(1)) decode_execute (
        .clk, .flush(FlushE), .in_valid(1'b1), .in_ready(unused_ready), .in_data(execute_data),
        .out_ready(1'b1), .out_valid(unused_valid), .out_data(e));

    assign {Rs1E, Rs2E, RdE, ResultSrcE, JalrE} = {e.rs1, e.rs2, e.rd, e.result_src, e.jalr};
    mux3 #(XLEN) bypass_a (.d0(e.a), .d1(Result), .d2(mem_forward), .sel(ForwardAE), .y(forwarded_a));
    mux3 #(XLEN) bypass_b (.d0(e.b), .d1(Result), .d2(mem_forward), .sel(ForwardBE), .y(forwarded_b));
    assign src_a = e.word_op ? XLEN'(forwarded_a[31:0]) : forwarded_a;
    assign store_data = e.word_op ? XLEN'(forwarded_b[31:0]) : forwarded_b;
    alu alu (.a(src_a), .b(e.alu_src ? e.imm : store_data), .alu_ctrl(e.alu_fn),
             .word_op(e.word_op), .alu_out(alu_result), .zero, .signed_less, .unsigned_less);
    branching_unit bu (.funct3(e.funct3), .Zero(zero), .SignedLess(signed_less),
                       .UnsignedLess(unsigned_less), .Branch(taken));
    assign redirect = (e.branch_en & taken) || e.jump;
    assign branch_target = e.pc + e.imm;
    assign jalr_target = {alu_result[XLEN-1:1], 1'b0};
    assign upper_result = e.upper_imm_only ? e.upper_imm : e.upper_imm + e.pc;

    assign memory_data = '{wb: '{reg_write: e.reg_write, result_src: e.result_src, rd: e.rd,
                                 alu: alu_result, store_data: store_data, pc4: e.pc4, pc: e.pc,
                                 upper_result: upper_result}, mem_write: e.mem_write, funct3: e.funct3};
endmodule
