`timescale 1ns/1ns
module writeback import cpu_pkg::*; (
    input writeback_t w,
    output xword_t PCW, ALUResultW, WriteDataW, Result
);
    assign {PCW, ALUResultW, WriteDataW} = {w.wb.pc, w.wb.alu, w.wb.store_data};
    mux4 #(XLEN) resultmux (.d0(w.wb.alu), .d1(w.load_data), .d2(w.wb.pc4),
                            .d3(w.wb.upper_result), .sel(w.wb.result_src), .y(Result));
endmodule
