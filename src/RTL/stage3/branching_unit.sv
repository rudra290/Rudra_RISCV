`timescale 1ns/1ns

module branching_unit import cpu_pkg::*; (
    input funct3_t funct3,
    input logic Zero, SignedLess, UnsignedLess,
    output logic  Branch
);
    always_comb begin
        unique case (funct3)
            3'b000: Branch = Zero;          // BEQ
            3'b001: Branch = !Zero;         // BNE
            3'b100: Branch = SignedLess;    // BLT
            3'b101: Branch = !SignedLess;   // BGE
            3'b110: Branch = UnsignedLess;  // BLTU
            3'b111: Branch = !UnsignedLess; // BGEU
            default: Branch = 1'b0;
        endcase
    end
endmodule
