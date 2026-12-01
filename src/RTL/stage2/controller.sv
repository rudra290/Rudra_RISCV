`timescale 1ns/1ns
module controller import cpu_pkg::*; (
    input opcode_t op,
    input funct3_t funct3,
    input funct6_t funct6,
    output decode_t ctrl,
    output alu_fn_t alu_fn
);
    logic [1:0] ALUOp;
    main_decoder md (.*);
    alu_decoder ad (.opb5(op[5]), .funct7b5(funct6[4]), .ALUOp,
                    .ALUControl(alu_fn), .funct3);
endmodule
