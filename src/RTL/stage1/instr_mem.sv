`timescale 1ns/1ns

module instr_mem #(parameter int DATA_WIDTH = 32, ADDR_WIDTH = 64, MEM_SIZE = 512) (
    input logic [ADDR_WIDTH-1:0] instr_addr,
    output logic [DATA_WIDTH-1:0] instr
);
    // Each entry holds one four-byte instruction.
    logic [DATA_WIDTH-1:0] instr_ram [0:MEM_SIZE-1];

    initial begin
        $readmemh("Output/rv64i_test.hex", instr_ram);
    end

    // word-aligned memory access
    // combinational read logic
    localparam INDEX_WIDTH = (MEM_SIZE > 1) ? $clog2(MEM_SIZE) : 1;
    logic [ADDR_WIDTH-1:0] word_addr;
    assign word_addr = instr_addr >> 2;
    localparam int CMP_WIDTH = ADDR_WIDTH > 32 ? ADDR_WIDTH : 32;
    assign instr = (CMP_WIDTH'(word_addr) < CMP_WIDTH'(MEM_SIZE)) ? instr_ram[word_addr[INDEX_WIDTH-1:0]] : 'x;
endmodule
