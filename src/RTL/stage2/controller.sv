`timescale 1ns/1ns
module controller import cpu_pkg::*; (
    input opcode_t op,
    input logic [2:0] funct3,
    input logic [5:0] funct6,
    output decode_t ctrl,
    output alu_fn_t alu_fn
);
    logic [1:0] ALUOp;
    main_decoder md (.*);
    alu_decoder ad (.opb5(op[5]), .funct7b5(funct6[4]), .ALUOp,
                    .ALUControl(alu_fn), .funct3);
endmodule
