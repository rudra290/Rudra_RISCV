`timescale 1ns/1ns

// Integer ALU and branch comparisons.
module alu #(parameter WIDTH = 64) (
    input [WIDTH-1:0] a, b,
    input [3:0] alu_ctrl,
    input word_op,
    output [WIDTH-1:0] alu_out,
    output zero, signed_less, unsigned_less
);

reg [WIDTH-1:0] result;
// Shift amount width: 5 bits for 32-bit (0-31), 6 bits for 64-bit (0-63)
localparam SHAMT_BITS = $clog2(WIDTH);
wire [SHAMT_BITS-1:0] shamt;
wire signed [WIDTH-1:0] signed_shift_a;

// Conditionally handle RV64 32-bit word operations (word_op) when WIDTH > 32
generate
    if (WIDTH > 32) begin : word_mode
        // Word shifts only use the lower 5 bits of b (0-31); zero-extend to SHAMT_BITS
        assign shamt = word_op ? {{(SHAMT_BITS-5){1'b0}}, b[4:0]} : b[SHAMT_BITS-1:0];
        // Sign-extend a[31:0] for 32-bit arithmetic right shift (SRAW/SRAIW)
        assign signed_shift_a = word_op ? {{(WIDTH-32){a[31]}}, a[31:0]} : a;
        // Sign-extend the 32-bit result to WIDTH bits for RV64 *W instructions
        assign alu_out = word_op ? {{(WIDTH-32){result[31]}}, result[31:0]} : result;
    end else begin : native_width
        // RV32 (WIDTH <= 32): bypass word_op and avoid zero-width replication
        assign shamt = b[SHAMT_BITS-1:0];
        assign signed_shift_a = a;
        assign alu_out = result;
    end
endgenerate

// Branch / SLT comparison flags and zero flag (evaluated on final alu_out)
assign signed_less = $signed(a) < $signed(b);
assign unsigned_less = a < b;
assign zero = (alu_out == 0);

always @(*) begin
    case (alu_ctrl)
        4'b0000: result = a + b;                                // ADD / ADDI / ADDW
        4'b0001: result = a - b;                                // SUB / SUBW
        4'b0010: result = a & b;                                // AND / ANDI
        4'b0011: result = a | b;                                // OR / ORI
        4'b0100: result = a ^ b;                                // XOR / XORI
        4'b0101: result = {{(WIDTH-1){1'b0}}, signed_less};     // SLT / SLTI
        4'b0110: result = {{(WIDTH-1){1'b0}}, unsigned_less};   // SLTU / SLTIU
        4'b0111: result = a << shamt;                           // SLL / SLLI / SLLW
        4'b1000: result = a >> shamt;                           // SRL / SRLI / SRLW (logical)
        4'b1001: result = signed_shift_a >>> shamt;             // SRA / SRAI / SRAW (arithmetic)
        default: result = 0;
    endcase
end

endmodule
