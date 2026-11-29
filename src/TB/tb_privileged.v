`timescale 1 ns/1 ns

module tb_privileged;
    // Entry and signature addresses in Output/rv64i_test.s.
    localparam [11:0] SLOT = 'h200, START = 'h210, GUEST = 'h280,
                      MRET = 'h2a0, SRET = 'h2e0, MNRET = 'h320, WFI = 'h360,
                      CTR = 'h3a0, FENCE_M = 'h400, FENCE_U = 'h410, REPORT = 'h4c0;
    localparam [63:0] INITIAL_MEMORY = 64'h12345678_89ab80fe;
    localparam [63:0] STORE_DATA = -64'd86;

    reg clk = 0;
    always #5 clk = ~clk;
    reg reset = 1;
    reg ext_write = 0;
    reg [63:0] ext_address = 0, ext_data = 0;
    wire [63:0] pc_w, result;
    wire unused_MemWrite;
    wire [63:0] unused_WriteData;
    wire [63:0] unused_DataAdr;
    wire [63:0] unused_ReadData;
    wire [63:0] unused_ALUResultW;
    wire [63:0] unused_WriteDataW;
    pl_riscv_cpu dut(.clk(clk), .reset(reset), .Ext_MemWrite(ext_write),
                     .Ext_WriteData(ext_data), .Ext_DataAdr(ext_address),
                     .PCW(pc_w), .Result(result), .MemWrite(unused_MemWrite), .WriteData(unused_WriteData),
                     .DataAdr(unused_DataAdr), .ReadData(unused_ReadData), .ALUResultW(unused_ALUResultW),
                  .WriteDataW(unused_WriteDataW));

    integer checks = 0, failures = 0;
    wire [63:0] memory_value = {dut.datamem.data_ram[17], dut.datamem.data_ram[16]};

    task automatic seed_word(input [63:0] address, input [31:0] data);
        ext_address = address;
        ext_data = {32'b0, data};
        ext_write = 1;
        @(negedge clk);
    endtask

    task automatic run_case(input integer source_pc, input string mnemonic,
                            input [31:0] expected_word, input [11:0] setup_pc,
                            input [63:0] expected_result, input [63:0] expected_memory);
        reg fetched, reported;
        integer cycles;
        reg [31:0] word_from_image;
        @(negedge clk);
        reset = 1;
        // Drain older instructions while the reset vector supplies NOPs.
        dut.instrmem.instr_ram[0] = 32'h00000013;
        repeat (6) @(negedge clk);
        word_from_image = dut.instrmem.instr_ram[source_pc >> 2];
        dut.instrmem.instr_ram[SLOT[10:2]] = word_from_image;
        seed_word(0, {20'b0, setup_pc});
        seed_word(64, INITIAL_MEMORY[31:0]);
        seed_word(68, INITIAL_MEMORY[63:32]);
        ext_write = 0;
        dut.instrmem.instr_ram[0] = {START, 20'h00067}; // jalr x0, START(x0)
        reset = 0;

        fetched = 0;
        reported = 0;
        cycles = 0;
        while (!reported && cycles < 100) begin
            @(negedge clk);
            cycles = cycles + 1;
            if (dut.PC === {52'b0, SLOT} && dut.Instr === expected_word)
                fetched = 1;
            if (pc_w === {52'b0, REPORT} && dut.rvcpu.dp.RegWriteW === 1'b1 &&
                dut.rvcpu.dp.RdW === 5'd31)
                reported = 1;
        end

        checks = checks + 1;
        if (fetched && reported && result === expected_result && memory_value === expected_memory)
            $display("PASS %s", mnemonic);
        else begin
            failures = failures + 1;
            if (word_from_image !== expected_word)
                $display("Image PC %h: found %h, expected %h", source_pc, word_from_image, expected_word);
            $display("FAIL %s: fetched=%b reported=%b result=%h expected=%h memory[64]=%h expected=%h",
                     mnemonic, fetched, reported, result, expected_result, memory_value, expected_memory);
        end
    endtask

    task automatic check_fence(input integer source_pc, input string mnemonic,
                               input [31:0] expected_word);
        run_case(source_pc, {mnemonic, " (M-mode)"}, expected_word, FENCE_M,
                 STORE_DATA, INITIAL_MEMORY);
        run_case(source_pc, {mnemonic, " (U-mode trap)"}, expected_word, FENCE_U,
                 64'h402, INITIAL_MEMORY);
    endtask
endmodule
