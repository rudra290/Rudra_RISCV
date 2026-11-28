module pl_reg_em(
	input 		 RegWriteE,
	input [ 1:0] ResultSrcE,
	input 		 MemWriteE,
	input [63:0] ALUResult,
	input [63:0] WriteDataE,
	input [ 4:0] RdE,
	input	[63:0] PCPlus4E, PCE,
	input [63:0] lAuiPC,
	input [ 2:0] funct3E,
	input			 TakeBranch,
	input			 clk,
	output reg 		   RegWriteM,
	output reg [ 1:0] ResultSrcM,
	output reg 		   MemWriteM,
	output reg [63:0] ALUResultM,
	output reg [63:0] WriteDataM,
	output reg [ 4:0] RdM,
	output reg [63:0] PCPlus4M, PCM, lAuiPCM,
	output reg [ 2:0] funct3M,
	output reg			TakeBranchM
);
initial begin
	RegWriteM  <= 0;
	ResultSrcM <= 0;
	MemWriteM  <= 0;
	ALUResultM <= 0;
	WriteDataM <= 0;
	RdM        <= 0;
	PCPlus4M   <= 0;
	PCM 		  <= 0;
	lAuiPCM	  <= 0;
	funct3M	  <= 0;
	TakeBranchM<= 0;
end

always @(posedge clk) begin
	RegWriteM  <= RegWriteE;
	ResultSrcM <= ResultSrcE;
	MemWriteM  <= MemWriteE;
	ALUResultM <= ALUResult;
	WriteDataM <= WriteDataE;
	RdM        <= RdE;
	PCPlus4M   <= PCPlus4E;
	PCM		  <= PCE;
	lAuiPCM    <= lAuiPC;
	funct3M	  <= funct3E;
	TakeBranchM<= TakeBranch;
end

endmodule
