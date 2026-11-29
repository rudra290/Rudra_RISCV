`timescale 1ns/1ns

module tb_rv64m;
    localparam integer FIRST_WORD = 'h40 / 4; // m_cases in rv64m_test.s
    localparam integer CASES = 34;
    localparam integer HALT_WORD = FIRST_WORD + CASES;
    localparam integer ROM_INDEX_BITS = $clog2(HALT_WORD + 1);

    reg clk;
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end
    reg reset = 1;
    wire [63:0] pc, pc_w, result;
    reg [31:0] rom [0:HALT_WORD];
    wire [31:0] instruction = pc <= 64'(4 * HALT_WORD)
                             ? rom[pc[ROM_INDEX_BITS+1:2]] : 32'h00000013;
    wire unused_MemWriteM;
    wire [63:0] unused_Mem_WrAddr;
    wire [63:0] unused_Mem_WrData;
    wire [2:0] unused_funct3;
    wire [63:0] unused_ALUResultW;
    wire [63:0] unused_WriteDataW;
    riscv_cpu dut(.clk(clk), .reset(reset), .PC(pc), .Instr(instruction),
                  .MemWriteM(unused_MemWriteM), .Mem_WrAddr(unused_Mem_WrAddr),
                  .Mem_WrData(unused_Mem_WrData), .ReadData(64'b0),
                  .Result(result), .funct3(unused_funct3), .PCW(pc_w), .ALUResultW(unused_ALUResultW),
                  .WriteDataW(unused_WriteDataW));

    bit wrote_x3 [0:CASES-1];
    reg [63:0] writeback [0:CASES-1];
    integer checked = 0, failures = 0;
    task automatic check_result(input string mnemonic, input [63:0] expected);
        integer address;
        address = (FIRST_WORD + checked) * 4;
        if (!wrote_x3[checked]) begin
            $display("FAIL %s at PC %03h: no write to x3", mnemonic, address);
            failures = failures + 1;
        end else if (writeback[checked] !== expected) begin
            $display("FAIL %s at PC %03h: x3=%016h expected=%016h",
                     mnemonic, address, writeback[checked], expected);
            failures = failures + 1;
        end else
            $display("PASS %s at PC %03h", mnemonic, address);
        checked = checked + 1;
    endtask

    string waveform_path, report_path, summary;
    localparam integer CASE_INDEX_BITS = $clog2(CASES);
    reg [CASE_INDEX_BITS-1:0] index;
    integer cycles, report;
    initial begin
        $readmemh("Output/rv64m_test.hex", rom);
        if (rom[HALT_WORD] !== 32'h0000006f)
            $fatal(1, "Missing terminal jump in Output/rv64m_test.hex");
        if (!$value$plusargs("waveform=%s", waveform_path))
            waveform_path = "Output/waveform.vcd";
        $dumpfile(waveform_path);
        $dumpvars(0, tb_rv64m);

        repeat (2) @(negedge clk);
        reset = 0;
        // PCW and the register-file write port are sampled at the write edge.
        // Allow an iterative multiplier/divider to take multiple cycles.
        cycles = 0;
        while (pc_w !== 64'(4 * HALT_WORD) && cycles < 256 * CASES) begin
            @(negedge clk);
            cycles = cycles + 1;
            if (pc_w >= 64'(4 * FIRST_WORD) && pc_w < 64'(4 * HALT_WORD) &&
                dut.dp.RegWriteW === 1'b1 && dut.dp.RdW === 5'd3) begin
                index = CASE_INDEX_BITS'((pc_w >> 2) - 64'(FIRST_WORD));
                wrote_x3[index] = 1;
                writeback[index] = result;
            end
        end

        // Expected architectural results in assembly order.
        check_result("mul",    64'h8000000000000005);
        check_result("mulh",   64'd0);
        check_result("mulhsu", -64'd1);
        check_result("mulhu",  -64'd2);
        check_result("mulhsu", -64'd2);
        check_result("mulhu",  64'h4000000000000001);
        check_result("mulh",   64'd1);
        check_result("mulh",   -64'd3);
        check_result("div",    -64'd4);
        check_result("rem",    -64'd3);
        check_result("divu",   64'h1999999999999999);
        check_result("remu",   64'd4);

        check_result("mulw",   64'hffffffff8000000b);
        check_result("mulw",   64'hffffffff80000037);
        check_result("divw",   -64'd429496727);
        check_result("remw",   -64'd2);
        check_result("divuw",  64'hffffffff8000000b);
        check_result("remuw",  64'hffffffff8000000b);
        check_result("divuw",  64'd429496731);
        check_result("remuw",  64'd4);

        check_result("div (overflow)",  64'h8000000000000000);
        check_result("rem (overflow)",  64'd0);
        check_result("divw (overflow)", 64'hffffffff80000000);
        check_result("remw (overflow)", 64'd0);

        check_result("div (zero divisor)",   -64'd1);
        check_result("divu (zero divisor)",  -64'd1);
        check_result("rem (zero divisor)",   -64'd23);
        check_result("remu (zero divisor)",  64'h8000000000000001);
        check_result("divw (zero divisor)",  -64'd1);
        check_result("divuw (zero divisor)", -64'd1);
        check_result("remw (zero divisor)",  64'hffffffff8000000b);
        check_result("remuw (zero divisor)", 64'hffffffff8000000b);

        check_result("mul", -64'd115);
        check_result("div (uses preceding mul)", -64'd23);

        if (checked != CASES) $fatal(1, "Expected %0d RV64M checks, ran %0d", CASES, checked);
        summary = $sformatf("RV64M: %0d/%0d writeback checks passed", checked - failures, checked);
        if (pc_w !== 64'(4 * HALT_WORD))
            summary = {summary, ", timed out before terminal jump"};
        if (!$value$plusargs("report=%s", report_path))
            report_path = "results.txt";
        report = $fopen(report_path, "w");
        if (report == 0) $fatal(1, "Could not open %s", report_path);
        $fdisplay(report, "%s", summary);
        $fclose(report);
        if (failures != 0 || pc_w !== 64'(4 * HALT_WORD)) $fatal(1, "%s", summary);
        $display("PASS %s", summary);
        $finish;
    end
endmodule
