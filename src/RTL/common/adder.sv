`timescale 1ns/1ns

module adder #(parameter int WIDTH = 64) (
    input logic [WIDTH-1:0] a, b,
    output logic [WIDTH-1:0] sum
);
    assign sum = a + b;
endmodule
