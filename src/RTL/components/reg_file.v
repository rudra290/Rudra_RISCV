`timescale 1ns/1ns

// reg_file.v - register file for pipelined RISC-V CPU
//              (with 32 registers, each of 64 bits)
//              having two read ports, one write port
//              write port is synchronous, read ports are combinational
//              register 0 is hardwired to 0

module reg_file #(parameter DATA_WIDTH = 64) (
    input       clk,
    input       wr_en,
    input       word_read,
    input       [4:0] rd_addr1, rd_addr2, wr_addr,
    input       [DATA_WIDTH-1:0] wr_data,
    output      [DATA_WIDTH-1:0] rd_data1, rd_data2
);

reg [DATA_WIDTH-1:0] reg_file_arr [0:31];

initial begin
    reg_file_arr[0] = 0; // hardwired x0 - 0
end

// register file write logic (synchronous)
always @(negedge clk) begin
    if (wr_en) reg_file_arr[wr_addr] <= wr_data;
end

// register file read logic (combinational)
localparam [DATA_WIDTH-1:0] WORD_MASK = DATA_WIDTH'(32'hffff_ffff);
wire [DATA_WIDTH-1:0] raw_rd1 = (rd_addr1 != 0) ? reg_file_arr[rd_addr1] : 0;
wire [DATA_WIDTH-1:0] raw_rd2 = (rd_addr2 != 0) ? reg_file_arr[rd_addr2] : 0;
assign rd_data1 = word_read ? (raw_rd1 & WORD_MASK) : raw_rd1;
assign rd_data2 = word_read ? (raw_rd2 & WORD_MASK) : raw_rd2;

endmodule

