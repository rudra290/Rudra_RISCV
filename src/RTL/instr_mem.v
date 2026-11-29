`timescale 1ns/1ns

// instr_mem.v - instruction memory

module instr_mem #(parameter DATA_WIDTH = 32, ADDR_WIDTH = 64, MEM_SIZE = 512) (
    input       [ADDR_WIDTH-1:0] instr_addr,
    output      [DATA_WIDTH-1:0] instr
);

// Each entry holds one four-byte instruction.
reg [DATA_WIDTH-1:0] instr_ram [0:MEM_SIZE-1];

initial begin
    $readmemh("Output/rv64i_test.hex", instr_ram);
end

// word-aligned memory access
// combinational read logic
localparam INDEX_WIDTH = (MEM_SIZE > 1) ? $clog2(MEM_SIZE) : 1;
wire [ADDR_WIDTH-1:0] word_addr = instr_addr >> 2;
assign instr = (word_addr < MEM_SIZE) ? instr_ram[word_addr[INDEX_WIDTH-1:0]] : {DATA_WIDTH{1'bx}};

endmodule

