`timescale 1ns/1ns

module tb_rv64m;
    localparam integer FIRST_WORD = 'h40 / 4; // m_cases in rv64m_test.s
    localparam integer CASES = 34;
    localparam integer HALT_WORD = FIRST_WORD + CASES;
    localparam integer ROM_INDEX_BITS = $clog2(HALT_WORD + 1);

    logic clk;
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end
    logic reset = 1;
    logic [63:0] pc, pc_w, result;
    logic [31:0] rom [0:HALT_WORD];
    logic [31:0] instruction;
    assign instruction = pc <= 64'(4 * HALT_WORD)
                             ? rom[pc[ROM_INDEX_BITS+1:2]] : 32'h00000013;
    logic unused_fault_valid;
    logic [63:0] unused_fault_pc, unused_fault_cause, unused_fault_tval;
    riscv_cpu dut(.irq('0), .clk, .reset, .PC(pc), .Instr(instruction),

        .fault_valid(unused_fault_valid), .fault_pc(unused_fault_pc),
        .fault_cause(unused_fault_cause), .fault_tval(unused_fault_tval),
                     .MemWriteM(), .Mem_WrAddr(),
                  .Mem_WrData(), .ReadData(64'b0),
                  .Result(result), .funct3(), .PCW(pc_w), .ALUResultW(),
                  .WriteDataW());

    class writeback_scoreboard;
        bit wrote_x3 [0:CASES-1];
        logic [63:0] writeback [0:CASES-1];
        int checked, failures;
        function new();
            checked = 0;
            failures = 0;
            wrote_x3 = '{default: 0};
        endfunction
        function void record(int unsigned index, logic [63:0] value);
            wrote_x3[index] = 1;
            writeback[index] = value;
        endfunction
        function void check_result(input string mnemonic, input logic [63:0] expected);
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
        endfunction
    endclass
    writeback_scoreboard score = new;

    string waveform_path, report_path, summary;
    localparam integer CASE_INDEX_BITS = $clog2(CASES);
    logic [CASE_INDEX_BITS-1:0] index;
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
                dut.dp.w.wb.reg_write === 1'b1 && dut.dp.w.wb.rd === 5'd3) begin
                index = CASE_INDEX_BITS'((pc_w >> 2) - 64'(FIRST_WORD));
                score.record(32'(index), result);
            end
        end

        // Expected architectural results in assembly order.
        score.check_result("mul",    64'h8000000000000005);
        score.check_result("mulh",   64'd0);
        score.check_result("mulhsu", -64'd1);
        score.check_result("mulhu",  -64'd2);
        score.check_result("mulhsu", -64'd2);
        score.check_result("mulhu",  64'h4000000000000001);
        score.check_result("mulh",   64'd1);
        score.check_result("mulh",   -64'd3);
        score.check_result("div",    -64'd4);
        score.check_result("rem",    -64'd3);
        score.check_result("divu",   64'h1999999999999999);
        score.check_result("remu",   64'd4);

        score.check_result("mulw",   64'hffffffff8000000b);
        score.check_result("mulw",   64'hffffffff80000037);
        score.check_result("divw",   -64'd429496727);
        score.check_result("remw",   -64'd2);
        score.check_result("divuw",  64'hffffffff8000000b);
        score.check_result("remuw",  64'hffffffff8000000b);
        score.check_result("divuw",  64'd429496731);
        score.check_result("remuw",  64'd4);

        score.check_result("div (overflow)",  64'h8000000000000000);
        score.check_result("rem (overflow)",  64'd0);
        score.check_result("divw (overflow)", 64'hffffffff80000000);
        score.check_result("remw (overflow)", 64'd0);

        score.check_result("div (zero divisor)",   -64'd1);
        score.check_result("divu (zero divisor)",  -64'd1);
        score.check_result("rem (zero divisor)",   -64'd23);
        score.check_result("remu (zero divisor)",  64'h8000000000000001);
        score.check_result("divw (zero divisor)",  -64'd1);
        score.check_result("divuw (zero divisor)", -64'd1);
        score.check_result("remw (zero divisor)",  64'hffffffff8000000b);
        score.check_result("remuw (zero divisor)", 64'hffffffff8000000b);

        score.check_result("mul", -64'd115);
        score.check_result("div (uses preceding mul)", -64'd23);

        if (score.checked != CASES) $fatal(1, "Expected %0d RV64M checks, ran %0d", CASES, score.checked);
        summary = $sformatf("RV64M: %0d/%0d writeback checks passed", score.checked - score.failures, score.checked);
        if (pc_w !== 64'(4 * HALT_WORD))
            summary = {summary, ", timed out before terminal jump"};
        if (!$value$plusargs("report=%s", report_path))
            report_path = "results.txt";
        report = $fopen(report_path, "w");
        if (report == 0) $fatal(1, "Could not open %s", report_path);
        $fdisplay(report, "%s", summary);
        $fclose(report);
        if (score.failures != 0 || pc_w !== 64'(4 * HALT_WORD)) $fatal(1, "%s", summary);
        $display("PASS %s", summary);
        $finish;
    end
endmodule
