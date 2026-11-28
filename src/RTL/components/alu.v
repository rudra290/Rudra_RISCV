// Integer ALU and branch comparisons.
module alu #(parameter WIDTH = 64) (
    input [WIDTH-1:0] a, b,
    input [3:0] alu_ctrl,
    output reg [WIDTH-1:0] alu_out,
    output zero, signed_less, unsigned_less
);

wire [$clog2(WIDTH)-1:0] shamt = b[$clog2(WIDTH)-1:0];
assign signed_less = $signed(a) < $signed(b);
assign unsigned_less = a < b;
assign zero = (alu_out == 0);

always @(*) begin
    case (alu_ctrl)
        4'b0000: alu_out = a + b;
        4'b0001: alu_out = a - b;
        4'b0010: alu_out = a & b;
        4'b0011: alu_out = a | b;
        4'b0100: alu_out = a ^ b;
        4'b0101: alu_out = {{(WIDTH-1){1'b0}}, signed_less};
        4'b0110: alu_out = {{(WIDTH-1){1'b0}}, unsigned_less};
        4'b0111: alu_out = a << shamt;
        4'b1000: alu_out = a >> shamt;
        4'b1001: alu_out = $signed(a) >>> shamt;
        default: alu_out = 0;
    endcase
end

endmodule
