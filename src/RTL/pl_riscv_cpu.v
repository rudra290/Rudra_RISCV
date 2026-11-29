`timescale 1ns/1ns

// pl_riscv_cpu.v - Top Module to test riscv_cpu

module pl_riscv_cpu #(
    parameter [63:0] RESET_PC = 64'h0
) (
    input         clk, reset,
    input         Ext_MemWrite,
    input  [63:0] Ext_WriteData, Ext_DataAdr,
    output        MemWrite,
    output [63:0] WriteData, DataAdr, ReadData,
    output [63:0] PCW, Result, ALUResultW, WriteDataW
);

wire [31:0] Instr;
wire [63:0] PC;
wire [63:0] DataAdr_cpu, WriteData_cpu;
wire [ 2:0] Store, funct3;
wire        MemWrite_cpu;

// instantiate processor and memories
riscv_cpu #(.RESET_PC(RESET_PC)) rvcpu (clk, reset, PC, Instr,
                    MemWrite_cpu, DataAdr_cpu,
                    WriteData_cpu, ReadData, Result,
                    funct3, PCW, ALUResultW, WriteDataW);
instr_mem instrmem (PC, Instr);
data_mem  datamem  (clk, MemWrite, Store, DataAdr, WriteData, ReadData);

assign Store = (Ext_MemWrite && reset) ? 3'b010 : funct3;
assign MemWrite  = (Ext_MemWrite && reset) ? 1'b1 : MemWrite_cpu;
assign WriteData = (Ext_MemWrite && reset) ? Ext_WriteData : WriteData_cpu;
assign DataAdr   = reset ? Ext_DataAdr : DataAdr_cpu;

endmodule
