`timescale 1ns/1ns

module hazards_unit(
	input [ 4:0] Rs1D,Rs2D,
	input	[ 4:0] Rs1E,Rs2E,RdE,
	input		    PCSrc,
	input	[ 1:0] ResultSrcE,
	input	[ 4:0] RdM,
	input			 RegWriteM,
	input	[ 4:0] RdW,
	input			 RegWriteW,
	input			 JalrE,
	output 	    StallF,
	output	    StallD,
	output	    FlushD,
	output	    FlushE,
	output reg	[1:0] ForwardAE,ForwardBE
);
always @(*) begin
//Forward to solve data hazards when possible
	if (((Rs1E == RdM) & RegWriteM) & (Rs1E != 0))
	 ForwardAE = 2'b10;
	else if (((Rs1E == RdW) & RegWriteW) & (Rs1E != 0))
	 ForwardAE = 2'b01;
	else ForwardAE = 2'b00;
//Forward to solve data hazards when possible
	if (((Rs2E == RdM) & RegWriteM) & (Rs2E != 0))
	 ForwardBE = 2'b10;
	else if (((Rs2E == RdW) & RegWriteW) & (Rs2E != 0))
	 ForwardBE = 2'b01;
	else ForwardBE = 2'b00;
end
//Stall when a load hazard occurs:
wire	lwStall = (ResultSrcE == 2'b01) & (RdE != 0) & ((Rs1D == RdE) | (Rs2D == RdE));
assign	StallF = lwStall;
assign	StallD = lwStall;
//Flush when a branch is taken or a load introduces a bubble:
assign	FlushD = PCSrc | JalrE;
assign	FlushE = lwStall | PCSrc | JalrE;
endmodule
