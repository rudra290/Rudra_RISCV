`timescale 1ns/1ns
module memory_stage import cpu_pkg::*; (
    input logic clk,
    input memory_t memory_data,
    input xword_t ReadData,
    output logic MemWriteM, RegWriteM,
    output funct3_t funct3,
    output reg_id_t RdM,
    output xword_t Mem_WrAddr, Mem_WrData, mem_forward,
    output writeback_t writeback_data
);
    memory_t m;
    logic unused_ready, unused_valid;

    fifo #(.T(memory_t), .DEPTH(1)) execute_memory (
        .clk, .flush(1'b0), .in_valid(1'b1), .in_ready(unused_ready), .in_data(memory_data),
        .out_ready(1'b1), .out_valid(unused_valid), .out_data(m));

    assign {MemWriteM, funct3, Mem_WrAddr, Mem_WrData} =
           {m.mem_write, m.funct3, m.wb.alu, m.wb.store_data};
    assign {RdM, RegWriteM} = {m.wb.rd, m.wb.reg_write};

    // Loads become available in writeback. Other results bypass from memory.
    assign mem_forward = m.wb.result_src[1] ?
        (m.wb.result_src[0] ? m.wb.upper_result : m.wb.pc4) : m.wb.alu;

    assign writeback_data = '{wb: m.wb, load_data: ReadData};
endmodule
