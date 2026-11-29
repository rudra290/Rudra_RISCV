`timescale 1ns/1ns

// adder.v - logic for adder

module adder #(parameter WIDTH = 64) (
    input       [WIDTH-1:0] a, b,
    output      [WIDTH-1:0] sum
);

assign sum = a + b;

endmodule
