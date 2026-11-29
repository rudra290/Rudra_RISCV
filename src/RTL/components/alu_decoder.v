`timescale 1ns/1ns

//
//// alu_decoder.v - logic for ALU decoder
//
//module alu_decoder (
//    input            opb5,
//    input [2:0]      funct3,
//    input            funct7b5,
//    input [1:0]      ALUOp,
//    output reg [2:0] ALUControl
//);
//
//always @(*) begin
//    case (ALUOp)
//        2'b00: ALUControl = 3'b000;             // addition
//        2'b01: ALUControl = 3'b001;             // subtraction
//        default:
//            case (funct3) // R-type or I-type ALU
//                3'b000: begin
//                    // True for R-type subtract
//                    if   (funct7b5 & opb5) ALUControl = 3'b001; //sub
//                    else ALUControl = 3'b000; // add, addi
//                end
//                3'b010:  ALUControl = 3'b101; // slt, slti
//                3'b110:  ALUControl = 3'b011; // or, ori
//                3'b111:  ALUControl = 3'b010; // and, andi
//                default: ALUControl = 3'bxxx; // ???
//            endcase
//    endcase
//end
//
//endmodule

// alu_decoder_low_level.v - Low-Level ALU Decoder Module

module alu_decoder (
    input opb5,
    input [2:0] funct3,
    input funct7b5,
    input [1:0] ALUOp,
    output reg [3:0] ALUControl
);


// Logic for determining the ALU control signals
always @(*) begin
    // Initialize takeB to 0
//    takeB = 0;  
    
    // Determine ALU control based on ALUOp and funct3
    case (ALUOp)
        2'b00: ALUControl = 4'b0000; // Addition
        2'b01: ALUControl = 4'b0001; // Subtraction
        2'b11:  // B-type
            ALUControl = 4'b0001; // Default to subtraction for branch instructions
//            // Determine takeB signal based on funct3
//            case (funct3)
//                3'b000: takeB = Zero;             // BEQ
//                3'b001: takeB = !Zero;            // BNE
//                3'b100: takeB = alur31;           // BLT
//                3'b101: takeB = !alur31;          // BGE
//                3'b110: takeB = alur31 ^ AR31;    // BLTU
//                3'b111: takeB = !(alur31 ^ AR31); // BGEU
//                default: takeB = 0;                // Default case
//            endcase
        default: begin // Other R-type or I-type ALU
            // Determine ALU control based on funct3
            case (funct3)
                3'b000: begin // ADD or SUBA
                    ALUControl = (funct7b5 & opb5) ? 4'b0001: 4'b0000;
//                        ALUControl = 4'b0001; // SUB
//                    else
//                        ALUControl = 4'b0000; // ADD
                end
                3'b010: ALUControl = 4'b0101; // SLT
                3'b011: ALUControl = 4'b0110; // SLTU
                3'b110: ALUControl = 4'b0011; // OR
                3'b111: ALUControl = 4'b0010; // AND
                3'b100: ALUControl = 4'b0100; // XOR
                3'b001: ALUControl = 4'b0111; // SLL
                3'b101: ALUControl = funct7b5 ? 4'b1001 : 4'b1000; // SRL or SRAi
                default: ALUControl = 4'bxxxx; // Undefined
            endcase
        end
    endcase
end

// Assigning the Branch signal
//assign Branch = takeB;

endmodule
