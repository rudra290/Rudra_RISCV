`timescale 1ns/1ns

// datapath.v
module datapath #(
    parameter [63:0] RESET_PC = 64'h0
) (
    input         clk, reset,
    input [1:0]   ResultSrc,
    input         ALUSrc, RegWrite,
    input [1:0]   ImmSrc,
    input [3:0]   ALUControl,
    input         Branch, Jump, Jalr,
	input			MemWrite, 
	output			MemWriteM,
    output [63:0] PC,
    input  [31:0] Instr,
	output [6:0] OpcodeD,
    output [2:0] Funct3D,
    output [5:0] Funct6D,
    output [63:0] Mem_WrAddr, Mem_WrData,
    input  [63:0] ReadData,
    output [63:0] Result,
    output [63:0] PCW, ALUResultW, WriteDataW,
	output [ 2:0] funct3M
);

wire [63:0] PCNext, PCJalr, PCPlus4, PCTarget, AuiPC, lAuiPC, lAuiPCM, lAuiPCW;
wire [63:0] ImmExt, RD1D, RD2D, SrcB, ALUResult, ALUResultM;
wire Zero, SignedLess, UnsignedLess, TakeBranch, JumpE, BranchE, JalrE;
wire PCSrc = ((BranchE & TakeBranch) || JumpE) ? 1'b1 : 1'b0;
wire [63:0] PCPlus4D, PCPlus4E, PCPlus4M, PCPlus4W;
wire [63:0] PCD, PCE, PCM;
wire FlushE;
wire RegWriteE, MemWriteE, ALUSrcE, RegWriteM, RegWriteW; 
wire [1:0] ResultSrcE, ResultSrcM, ResultSrcW;
wire [3:0] ALUControlE;
wire[63:0] RD1E, RD2E,SrcA, WriteDataE, WriteDataM;
wire [1:0] ForwardAE, ForwardBE;
wire [4:0] Rs1E, Rs2E, RdM, RdW;
wire[63:0] ImmExtE;
wire[63:0] ReadDataW;
wire [31:0] InstrE;
wire [4:0] RdE = InstrE[11:7];
// next PC logic
mux2 #(64)     pcmux(PCPlus4, PCTarget, PCSrc, PCNext);
mux2 #(64)     jalrmux (PCNext, {ALUResult[63:1], 1'b0}, JalrE, PCJalr);

// stallF - should be wired from hazard unit
wire StallF, StallD; // remove it after adding hazard unit.
reset_ff #(.WIDTH(64), .RESET_VALUE(RESET_PC)) pcreg(clk, reset, StallF, PCJalr, PC);
adder          pcadd4(PC, 64'd4, PCPlus4);

// Pipeline Register 1 -> Fetch | Decode
wire FlushD; // remove it after adding hazard unit
// FlushD - should be wired from hazard unit
wire [31:0] InstrD;
pl_reg_fd plfd (clk, StallD, FlushD, Instr, PC, PCPlus4, InstrD, PCD, PCPlus4D);

adder          pcaddbranch(PCE, ImmExtE, PCTarget);
assign OpcodeD = InstrD[6:0];
assign Funct3D = InstrD[14:12];
assign Funct6D = InstrD[31:26];
wire WordReadD = (InstrD[6:0] == 7'b0111011) || (InstrD[6:0] == 7'b0011011);
// register file logic
reg_file rf (
    .clk(clk), .wr_en(RegWriteW), .word_read(WordReadD),
    .rd_addr1(InstrD[19:15]), .rd_addr2(InstrD[24:20]),
    .wr_addr(RdW), .wr_data(Result), .rd_data1(RD1D), .rd_data2(RD2D)
);
imm_extend     ext (InstrD[31:7], ImmSrc, ImmExt);

// Pipeline Register 2 -> Decode | Execute
pl_reg_de prd(clk, RegWrite, ResultSrc, MemWrite, Jump, Branch, ALUControl, ALUSrc, RD1D, RD2D, PCD, InstrD[19:15], InstrD[24:20], ImmExt,
	 		PCPlus4D, InstrD, Jalr, FlushE, RegWriteE, ResultSrcE, MemWriteE, JumpE, BranchE, ALUControlE, ALUSrcE, RD1E, RD2E, PCE, Rs1E, Rs2E, ImmExtE,PCPlus4E, InstrE, JalrE);
			
// Loads are forwarded from writeback after the load-use stall.
wire [63:0] ForwardDataM = ResultSrcM[1] ? (ResultSrcM[0] ? lAuiPCM : PCPlus4M) : ALUResultM;
// Forwarded values bypass the register file's read mask.
wire WordReadE = (InstrE[6:0] == 7'b0111011) || (InstrE[6:0] == 7'b0011011);
wire [63:0] ForwardedA, ForwardedB;
mux3 #(64)     rd1(RD1E, Result, ForwardDataM, ForwardAE, ForwardedA);
mux3 #(64)     rd2(RD2E, Result, ForwardDataM, ForwardBE, ForwardedB);
assign SrcA = WordReadE ? {32'b0, ForwardedA[31:0]} : ForwardedA;
assign WriteDataE = WordReadE ? {32'b0, ForwardedB[31:0]} : ForwardedB;
// ALU logic
mux2 #(64)     srcbmux(WriteDataE, ImmExtE, ALUSrcE, SrcB);
alu            alu (SrcA, SrcB, ALUControlE, WordReadE, ALUResult, Zero, SignedLess, UnsignedLess);
wire [63:0] UpperImmE = {{32{InstrE[31]}}, InstrE[31:12], 12'b0};
adder #(64)    auipcadder (UpperImmE, PCE, AuiPC);
mux2 #(64)     lauipcmux (AuiPC, UpperImmE, InstrE[5], lAuiPC);

branching_unit bu (InstrE[14:12], Zero, SignedLess, UnsignedLess, TakeBranch);

// Pipeline Register 3 -> Execute | Memory
pl_reg_em pre( RegWriteE, ResultSrcE,
					MemWriteE,
					ALUResult,
					WriteDataE,
					RdE,
					PCPlus4E,
					PCE,
					lAuiPC,
					InstrE[14:12],

					clk,
					RegWriteM,
					ResultSrcM,
					MemWriteM,
					ALUResultM,
					WriteDataM,
					RdM,
					PCPlus4M,
					PCM,
					lAuiPCM,
					funct3M
					);

// Pipeline Register 4 -> Memory | Writeback
pl_reg_mw prm(	clk,
					RegWriteM,
					ResultSrcM,
					ALUResultM,
					ReadData,
					RdM,
					PCPlus4M,
					PCM,
					lAuiPCM,
					WriteDataM,
					RegWriteW,
					ResultSrcW,
					ALUResultW,
					ReadDataW,
					RdW,
					PCPlus4W,
					PCW,
					lAuiPCW,
					WriteDataW
					);

// Result Source
mux4 #(64)     resultmux(ALUResultW, ReadDataW, PCPlus4W, lAuiPCW, ResultSrcW, Result);

// hazard unit
hazards_unit hu(InstrD[19:15], InstrD[24:20], Rs1E, Rs2E, RdE, PCSrc, ResultSrcE, RdM, RegWriteM, RdW, RegWriteW, JalrE, StallF, StallD, FlushD, FlushE, ForwardAE, ForwardBE);
assign Mem_WrData = WriteDataM;
assign Mem_WrAddr = ALUResultM;

// eventually this statements will be removed while adding pipeline registers

endmodule
