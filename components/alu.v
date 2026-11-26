//
//// alu.v - ALU module
//
//module alu #(parameter WIDTH = 32) (
//    input       [WIDTH-1:0] a, b,       // operands
//    input       [2:0] alu_ctrl,         // ALU control
//    output reg  [WIDTH-1:0] alu_out,    // ALU output
//    output      zero                    // zero flag
//);
//
//always @(a, b, alu_ctrl) begin
//    case (alu_ctrl)
//        3'b000:  alu_out <= a + b;       // ADD
//        3'b001:  alu_out <= a + ~b + 1;  // SUB
//        3'b010:  alu_out <= a & b;       // AND
//        3'b011:  alu_out <= a | b;       // OR
//        3'b101:  begin                   // SLT
//                     if (a[31] != b[31]) alu_out <= a[31] ? 0 : 1;
//                     else alu_out <= a < b ? 1 : 0;
//                 end
//        default: alu_out = 0;
//    endcase
//end
//
//assign zero = (alu_out == 0) ? 1'b1 : 1'b0;
//
//endmodule

// alu_low_level.v - Revised Low-Level ALU module

module alu #(parameter WIDTH = 32) (
    input [WIDTH-1:0] a, b,           // operands
    input [3:0] alu_ctrl,              // ALU control
    output reg [WIDTH-1:0] alu_out,   // ALU output
    output zero,                     // zero flag
    output AR31,                     // ALU result for sign comparison
    output alur31                    // ALU result sign bit
);

// ALU Control Logic
always @(*) begin
    case (alu_ctrl)
        4'b0000: alu_out <= a+b;                    // ADD
        4'b0001: alu_out <= a+~b+1;                   // SUB
        4'b0010: alu_out <= a&b;                // AND
        4'b0011: alu_out <= a|b;                 // OR
        4'b0100: alu_out <= a^b;                // XOR
        4'b0101: alu_out <= (a[WIDTH-1] != b[WIDTH-1]) ? a[WIDTH-1] : (a < b);  // SLT (set to 1 if true)
        4'b0110: alu_out <= (a < b) ? 1'b1 : 1'b0;               // SLTU (unsigned comparison)
        4'b0111: alu_out <= a << b[4:0];         // SLL (shift left logical)
        4'b1000: alu_out <= a >> b[4:0]; // SRL (shift right logical)
        4'b1001: alu_out <= (a >> b[4:0]) | (a[31] ? (~(32'hFFFFFFFF >> b[4:0])) : 32'b0); // SRA (shift right arithmetic)
						
        default: alu_out <= 0;                       // Default case
    endcase
end

// Additional outputs for AR31 and alur31
assign AR31 = a[WIDTH-1] ^ b[WIDTH-1];           // Sign bit comparison
assign alur31 = alu_out[WIDTH-1];                // ALU output sign bit
assign zero = (alu_out == 0);                    // Zero flag


endmodule
