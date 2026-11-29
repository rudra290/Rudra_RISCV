`timescale 1ns/1ns

// reset_ff.v - 64-bit resettable D flip-flop

module reset_ff #(
    parameter WIDTH = 64,
    parameter [WIDTH-1:0] RESET_VALUE = 0
) (
    input       clk, rst, clr,
    input       [WIDTH-1:0] d,
    output reg  [WIDTH-1:0] q
);

initial begin
    q = RESET_VALUE;
end

always @(posedge clk) begin
    if (rst) q <= RESET_VALUE;
    else if (!clr) q <= d;
end

endmodule
