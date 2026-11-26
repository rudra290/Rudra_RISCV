
// branching_unit.v - logic for branching in execute stage

module branching_unit (
    input [2:0] funct3,
    input       Zero, AR31, alur31,
    output reg  Branch
);

initial begin
    Branch = 1'b0;
end

always @(*) begin
    case (funct3)
                3'b000: Branch = Zero;             // BEQ
                3'b001: Branch = !Zero;            // BNE
                3'b100: Branch = alur31;           // BLT
                3'b101: Branch = !alur31;          // BGE
                3'b110: Branch = alur31 ^ AR31;    // BLTU
                3'b111: Branch = !(alur31 ^ AR31); // BGEU
                default: Branch = 0;                // Default case
            endcase
end

endmodule