`timescale 1ns/1ns

module data_mem #(parameter DATA_WIDTH = 64, ADDR_WIDTH = 64, MEM_SIZE = 64) (
    input clk,
    input wr_en,
    input [2:0] funct3,
    input [ADDR_WIDTH-1:0] wr_addr,
    input [DATA_WIDTH-1:0] wr_data,
    output reg [DATA_WIDTH-1:0] rd_data_mem
);

// MEM_SIZE counts 32-bit words. Addresses wrap within this local RAM.
reg [31:0] data_ram [0:MEM_SIZE-1];
localparam INDEX_WIDTH = (MEM_SIZE > 1) ? $clog2(MEM_SIZE) : 1;
wire [ADDR_WIDTH-1:0] word_addr = (wr_addr >> 2) % MEM_SIZE;
wire [INDEX_WIDTH-1:0] index = word_addr[INDEX_WIDTH-1:0];
localparam [INDEX_WIDTH-1:0] LAST_INDEX = INDEX_WIDTH'(MEM_SIZE - 1);
wire [INDEX_WIDTH-1:0] next_index = (index == LAST_INDEX) ? 0 : index + 1'b1;
wire [4:0] byte_bit = {wr_addr[1:0], 3'b000};
wire [4:0] half_bit = {wr_addr[1], 4'b0000};

always @(posedge clk) begin
    if (wr_en) begin
        case (funct3)
            3'b000: data_ram[index][byte_bit +: 8]  <= wr_data[7:0];  // SB
            3'b001: data_ram[index][half_bit +: 16] <= wr_data[15:0]; // SH
            3'b010: data_ram[index] <= wr_data[31:0];                 // SW
            3'b011: begin // SD
                data_ram[index]      <= wr_data[31:0];
                data_ram[next_index] <= 32'(wr_data >> 32);
            end
            default: ;
        endcase
    end
end

wire [31:0] word_data = data_ram[index];
wire [7:0] byte_data = word_data[byte_bit +: 8];
wire [15:0] half_data = word_data[half_bit +: 16];
always @(*) begin
    case (funct3)
        3'b000: rd_data_mem = {{(DATA_WIDTH-8){byte_data[7]}}, byte_data};     // LB
        3'b001: rd_data_mem = {{(DATA_WIDTH-16){half_data[15]}}, half_data};  // LH
        3'b010: rd_data_mem = {{(DATA_WIDTH-32){word_data[31]}}, word_data};  // LW
        3'b011: rd_data_mem = DATA_WIDTH'({data_ram[next_index], word_data});  // LD
        3'b100: rd_data_mem = {{(DATA_WIDTH-8){1'b0}}, byte_data};           // LBU
        3'b101: rd_data_mem = {{(DATA_WIDTH-16){1'b0}}, half_data};          // LHU
        3'b110: rd_data_mem = {{(DATA_WIDTH-32){1'b0}}, word_data};          // LWU
        default: rd_data_mem = 0;
    endcase
end

endmodule
