`timescale 1ns/1ns

module pl_reg_mw (
	input			 clk,
	input 		 RegWriteM,
	input [ 1:0] ResultSrcM,
	input [63:0] ALUResultM,
	input [63:0] ReadData,
	input [ 4:0] RdM,
	input	[63:0] PCPlus4M, PCM, lAuiPCM, WriteDataM,
	output reg 		   RegWriteW,
	output reg [ 1:0] ResultSrcW,
	output reg [63:0] ALUResultW,
	output reg [63:0] ReadDataW,
	output reg [ 4:0] RdW,
	output reg [63:0] PCPlus4W, PCW, lAuiPCW, WriteDataW
);

initial begin
	RegWriteW  = 0;
	ResultSrcW = 0;
	ALUResultW = 0;
	ReadDataW  = 0;
	RdW        = 0;
	PCPlus4W   = 0;
	PCW		  = 0;
	lAuiPCW    = 0;
	WriteDataW = 0;
end

always @(posedge clk) begin
	RegWriteW  <= RegWriteM; 
	ResultSrcW <= ResultSrcM;
	ALUResultW <= ALUResultM;
	ReadDataW  <= ReadData;
	RdW        <= RdM;
	PCPlus4W   <= PCPlus4M;
	PCW		  <= PCM;
	lAuiPCW	  <= lAuiPCM;
	WriteDataW <= WriteDataM;
end
endmodule
