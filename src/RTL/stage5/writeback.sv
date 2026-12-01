`timescale 1ns/1ns
module writeback import cpu_pkg::*; (
    input logic clk,
    input writeback_t writeback_data,
    output writeback_t w,
    output xword_t PCW, ALUResultW, WriteDataW, Result
);
    logic unused_ready, unused_valid;

    fifo #(.T(writeback_t), .DEPTH(1)) memory_writeback (
        .clk, .flush(1'b0), .in_valid(1'b1), .in_ready(unused_ready), .in_data(writeback_data),
        .out_ready(1'b1), .out_valid(unused_valid), .out_data(w));

    assign {PCW, ALUResultW, WriteDataW} = {w.wb.pc, w.wb.alu, w.wb.store_data};
    mux4 #(XLEN) resultmux (.d0(w.wb.alu), .d1(w.load_data), .d2(w.wb.pc4),
                            .d3(w.wb.upper_result), .sel(w.wb.result_src), .y(Result));
endmodule
