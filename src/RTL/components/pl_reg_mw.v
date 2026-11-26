module pl_reg_mw (
	input			 clk,
	input 		 RegWriteM,
	input [ 1:0] ResultSrcM,
	input [31:0] ALUResultM,
	input [31:0] ReadData,
	input [ 4:0] RdM,
	input	[31:0] PCPlus4M, PCM, lAuiPCM, WriteDataM,
	output reg 		   RegWriteW,
	output reg [ 1:0] ResultSrcW,
	output reg [31:0] ALUResultW,
	output reg [31:0] ReadDataW,
	output reg [ 4:0] RdW,
	output reg [31:0] PCPlus4W, PCW, lAuiPCW, WriteDataW
);

initial begin
	RegWriteW  <= 0; 
	ResultSrcW <= 0;
	ALUResultW <= 0;
	ReadDataW  <= 0;
	RdW        <= 0;
	PCPlus4W   <= 0;
	PCW		  <= 0;
	lAuiPCW    <= 0;
	WriteDataW <= 0;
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
