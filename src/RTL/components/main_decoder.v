`timescale 1ns/1ns

// main_decoder.v - logic for main decoder

module main_decoder (
    input  [6:0] op,
    input  [2:0] funct3,
    output [1:0] ResultSrc,
    output       MemWrite, Branch, ALUSrc,
    output       RegWrite, Jump, Jalr,
    output [1:0] ImmSrc,
    output [1:0] ALUOp
);

reg [11:0] controls;

always @(*) begin
    casez (op)
        // RegWrite_ImmSrc_ALUSrc_MemWrite_ResultSrc_ALUOp_Jump_Jalr_Branch
        7'b0000011: begin
            case (funct3)
                3'b000, 3'b001, 3'b010, 3'b100, 3'b101: // LB, LH, LW, LBU, LHU
                    controls = 12'b1_00_1_0_01_00_0_0_0;
                default: controls = 12'b0;
            endcase
        end
        7'b0010011: controls = 12'b1_00_1_0_00_10_0_0_0; // I-type ALU
        7'b0011011: controls = 12'b1_00_1_0_00_10_0_0_0; // I-type ALU (RV64I)
        7'b0100011: begin
            case (funct3)
                3'b000, 3'b001, 3'b010: // SB, SH, SW
                    controls = 12'b0_01_1_1_00_00_0_0_0;
                default: controls = 12'b0;
            endcase
        end
        7'b0110011: controls = 12'b1_xx_0_0_00_10_0_0_0; // R-type
        7'b0?10111: controls = 12'b1_xx_x_0_11_xx_0_0_0; // lui or auipc
        7'b0111011: controls = 12'b1_xx_0_0_00_10_0_0_0; // Word-Word ALU (RV64I)
        7'b1100011: controls = 12'b0_10_0_0_00_01_0_0_1; // branch
        7'b1100111: controls = 12'b1_00_1_0_10_00_0_1_0; // jalr
        7'b1101111: controls = 12'b1_11_0_0_10_00_1_0_0; // jal
        default:    controls = 12'b0_00_0_0_00_00_0_0_0; // ???
    endcase
end

assign {RegWrite, ImmSrc, ALUSrc, MemWrite, ResultSrc, ALUOp, Jump, Jalr, Branch} = controls;

endmodule
