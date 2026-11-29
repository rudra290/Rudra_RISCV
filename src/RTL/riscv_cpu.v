`timescale 1ns/1ns

// riscv_cpu.v - pipelined RISC-V CPU Processor

module riscv_cpu #(
    parameter [63:0] RESET_PC = 64'h0
) (
    input         clk, reset,
    output [63:0] PC,
    input  [31:0] Instr,
    output        MemWriteM,
    output [63:0] Mem_WrAddr, Mem_WrData,
    input  [63:0] ReadData,
    output [63:0] Result,
    output [ 2:0] funct3,
    output [63:0] PCW, ALUResultW, WriteDataW
);

wire        ALUSrc, RegWrite, Branch, Jump, Jalr, MemWrite;
wire [1:0]  ResultSrc, ImmSrc;
wire [3:0]  ALUControl;
wire [6:0] OpcodeD;
wire [2:0] Funct3D;
wire [5:0] Funct6D;

controller  c   (OpcodeD, Funct3D, Funct6D,
                ResultSrc, MemWrite, ALUSrc,
                RegWrite, Branch, Jump, Jalr, ImmSrc, ALUControl);

datapath #(.RESET_PC(RESET_PC)) dp (clk, reset, ResultSrc,
                ALUSrc, RegWrite, ImmSrc, ALUControl, Branch, Jump, Jalr, MemWrite, MemWriteM,
                PC, Instr, OpcodeD, Funct3D, Funct6D, Mem_WrAddr, Mem_WrData, ReadData, Result, PCW, ALUResultW, WriteDataW,funct3);

//// Eventually will be removed while adding pipeline registers
//assign funct3 = InstrD[14:12];

endmodule
