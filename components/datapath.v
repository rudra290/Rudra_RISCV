
// datapath.v
module datapath (
    input         clk, reset,
    input [1:0]   ResultSrc,
    input         ALUSrc, RegWrite,
    input [1:0]   ImmSrc,
    input [3:0]   ALUControl,
    input         Branch, Jump, Jalr,
	input			MemWrite, 
	output			MemWriteM,
    output [31:0] PC,
    input  [31:0] Instr,
	output [31:0] InstrD,
    output [31:0] Mem_WrAddr, Mem_WrData,
    input  [31:0] ReadData,
    output [31:0] Result,
    output [31:0] PCW, ALUResultW, WriteDataW,
	output [ 2:0] funct3M
);

wire [31:0] PCNext, PCJalr, PCPlus4, PCTarget, AuiPC, lAuiPC, lAuiPCM, lAuiPCW;
wire [31:0] ImmExt, RD1D, RD2D, SrcB, WriteData, ALUResult, ALUResultM;
wire Zero, AR31, alur31, TakeBranch, TakeBranchM, JumpE, BranchE, JalrE;
wire PCSrc = ((BranchE & TakeBranch) || JumpE) ? 1'b1 : 1'b0;
wire [31:0] PCPlus4D, PCPlus4E, PCPlus4M, PCPlus4W;
wire [31:0] PCD, PCE, PCM;
wire FlushE;
wire RegWriteE, MemWriteE, ALUSrcE, RegWriteM, RegWriteW; 
wire [1:0] ResultSrcE, ResultSrcM, ResultSrcW;
wire [3:0] ALUControlE;
wire[31:0] RD1E, RD2E,SrcA, WriteDataE, WriteDataM;
wire [1:0] ForwardAE, ForwardBE;
wire [4:0] Rs1E, Rs2E,RdE, RdM, RdW;
wire[31:0] ImmExtE;
wire[31:0] ReadDataW;
wire[31:0] InstrE;
// next PC logic
mux2 #(32)     pcmux(PCPlus4, PCTarget, PCSrc, PCNext);
mux2 #(32)     jalrmux (PCNext, ALUResult, JalrE, PCJalr);

// stallF - should be wired from hazard unit
wire StallF, StallD; // remove it after adding hazard unit.
reset_ff #(32) pcreg(clk, reset, StallF, PCJalr, PC);
adder          pcadd4(PC, 32'd4, PCPlus4);

// Pipeline Register 1 -> Fetch | Decode
wire FlushD; // remove it after adding hazard unit
// FlushD - should be wired from hazard unit
pl_reg_fd plfd (clk, StallD, FlushD, Instr, PC, PCPlus4, InstrD, PCD, PCPlus4D);

adder          pcaddbranch(PCE, ImmExtE, PCTarget);
wire [ 4:0] RdD = InstrD[11:7];
// register file logic
reg_file       rf (clk, RegWriteW, InstrD[19:15], InstrD[24:20], RdW, Result, RD1D, RD2D);
imm_extend     ext (InstrD[31:7], ImmSrc, ImmExt);

// Pipeline Register 2 -> Decode | Execute
pl_reg_de prd(clk, RegWrite, ResultSrc, MemWrite, Jump, Branch, ALUControl, ALUSrc, RD1D, RD2D, PCD, InstrD[19:15], InstrD[24:20], RdD, ImmExt,
	 		PCPlus4D, InstrD, Jalr, FlushE, RegWriteE, ResultSrcE, MemWriteE, JumpE, BranchE, ALUControlE, ALUSrcE, RD1E, RD2E, PCE, Rs1E, Rs2E, RdE, ImmExtE,PCPlus4E, InstrE, JalrE);
			
//execute logic
mux3 #(32)	   rd1(RD1E, Result, ALUResultM, ForwardAE, SrcA);
mux3 #(32)		rd2(RD2E, Result, ALUResultM, ForwardBE, WriteDataE);
// ALU logic
mux2 #(32)     srcbmux(WriteDataE, ImmExtE, ALUSrcE, SrcB);
alu            alu (SrcA, SrcB, ALUControlE, ALUResult, Zero, AR31, alur31);
adder #(32)    auipcadder ({InstrE[31:12], 12'b0}, PCE, AuiPC);
mux2 #(32)     lauipcmux (AuiPC, {InstrE[31:12], 12'b0}, InstrE[5], lAuiPC);

branching_unit bu (InstrE[14:12], Zero, AR31, alur31, TakeBranch);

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
					TakeBranch,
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
					funct3M,
					TakeBranchM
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
mux4 #(32)     resultmux(ALUResultW, ReadDataW, PCPlus4W, lAuiPCW, ResultSrcW, Result);

// hazard unit
hazards_unit hu(InstrD[19:15], InstrD[24:20], Rs1E, Rs2E, RdE, PCSrc, ResultSrcE, RdM, RegWriteM, RdW, RegWriteW, JalrE, StallF, StallD, FlushD, FlushE, ForwardAE, ForwardBE);
assign Mem_WrData = WriteDataM;
assign Mem_WrAddr = ALUResultM;

// eventually this statements will be removed while adding pipeline registers

endmodule
