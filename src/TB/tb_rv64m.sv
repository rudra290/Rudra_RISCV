// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module tb_rv64m;
    import cpu_pkg::BOOT_PC;
    localparam integer FIRST_WORD = 'h40 / 4; // m_cases in rv64m_test.s
    localparam integer CASES = 34;
    localparam integer HALT_WORD = FIRST_WORD + CASES;

    logic clk;
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end
    logic reset = 1;
    logic [63:0] pc_w, result;
    tl_pkg::tl_h2d_t i_req;
    tl_pkg::tl_d2h_t i_rsp;
    logic [63:0] rom_data;
    logic mapped;
    instr_rom #(.PROGRAM_IMAGE("Output/rv64m_test.hex")) instrmem (
        .address(i_req.a.address), .data(rom_data), .mapped);
    tl_mem_slave #(.READ_ONLY(1), .LATENCY(0)) rom (
        .clk, .reset, .req(i_req), .rsp(i_rsp), .mapped, .data(rom_data), .write_mask());
    cpu_pkg::irq_inputs_t irq = '0;
    logic fault_valid, mem_write;
    logic [63:0] fault_pc, fault_cause, unused_fault_tval, store_address, store_data;
    tl_pkg::tl_h2d_t d_req;
    tl_pkg::tl_d2h_t d_rsp;
    tb_tl_data memory (.req(d_req), .rsp(d_rsp), .store(mem_write),
        .address(store_address), .value(store_data), .data(-64'd23));
    riscv_cpu #(.RESET_PC(BOOT_PC)) dut(.irq, .clk, .reset, .i_req, .i_rsp,
                  .fault_valid, .fault_pc, .fault_cause, .fault_tval(unused_fault_tval),
                  .d_req, .d_rsp, .store_monitor(),
                  .Result(result), .PCW(pc_w), .ALUResultW(), .WriteDataW());

    // Count execute stalls including the edge that captures forwarded operands.
    int multiply_stalls;
    always @(posedge clk) begin
        if (reset || !dut.dp.muldiv_wait || dut.dp.execute.e.funct3[2])
            multiply_stalls <= 0;
        else begin
            if (multiply_stalls >= (dut.dp.execute.e.word_op ? 5 : 9))
                $fatal(1, "Multiply exceeded stall budget at PC %h", dut.dp.execute.e.pc);
            multiply_stalls <= multiply_stalls + 1;
        end
    end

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

    task automatic check_divide_retry;
        int resets, traps, writes, stores, busy_cycles;
        resets = 0;
        traps = 0;
        writes = 0;
        stores = 0;
        busy_cycles = 0;
        reset = 1;
        instrmem.instr_ram[0]  = 32'h02800113; // addi x2,x0,40
        instrmem.instr_ram[1]  = 32'h30511073; // csrw mtvec,x2
        instrmem.instr_ram[2]  = 32'h30446073; // csrsi mie,8 (machine software interrupt)
        instrmem.instr_ram[3]  = 32'h30046073; // csrsi mstatus,8
        instrmem.instr_ram[4]  = 32'h00500113; // addi x2,x0,5
        instrmem.instr_ram[5]  = 32'h00003083; // ld x1,0(x0)
        instrmem.instr_ram[6]  = 32'h0220c1b3; // div x3,x1,x2
        instrmem.instr_ram[7]  = 32'h00303423; // sd x3,8(x0)
        instrmem.instr_ram[8]  = 32'h0000006f; // jal x0,0
        instrmem.instr_ram[10] = 32'h30200073; // mret
        @(negedge clk);
        reset = 0;
        repeat (250) begin
            @(negedge clk);
            if (fault_valid) begin
                if (!irq.machine_software || fault_pc !== 24 ||
                    fault_cause !== 64'h8000000000000003)
                    $fatal(1, "Unexpected trap at PC %h, cause %h", fault_pc, fault_cause);
                irq.machine_software = 0;
                traps++;
            end
            if (dut.dp.write_gpr && dut.dp.w.wb.rd == 3) begin
                if (pc_w !== 24 || result !== -64'd4 || traps != 1)
                    $fatal(1, "Unexpected DIV writeback at PC %h, result %h", pc_w, result);
                writes++;
            end
            if (mem_write) begin
                if (store_address !== 8 || store_data !== -64'd4 || traps != 1)
                    $fatal(1, "Unexpected store at %h, data %h", store_address, store_data);
                stores++;
            end
            if (dut.dp.muldiv_wait && traps == 0) busy_cycles++;
            if (busy_cycles == 5) begin
                if (resets == 0) begin
                    reset = 1;
                    @(negedge clk);
                    reset = 0;
                    resets++;
                end else irq.machine_software = 1;
                busy_cycles = 0;
            end
        end
        if (resets != 1 || traps != 1 || writes != 1 || stores != 1)
            $fatal(1, "DIV retry: resets=%0d traps=%0d writes=%0d stores=%0d",
                   resets, traps, writes, stores);
        $display("PASS in-flight DIV reset, interrupt retry, and load/DIV/store forwarding");
    endtask

    string waveform_path, report_path, summary;
    bit arithmetic_passed;
    localparam integer CASE_INDEX_BITS = $clog2(CASES);
    logic [CASE_INDEX_BITS-1:0] index;
    integer cycles, report;
    initial begin
        if (!$value$plusargs("waveform=%s", waveform_path))
            waveform_path = "Output/waveform.vcd";
        $dumpfile(waveform_path);
        $dumpvars(0, tb_rv64m);

        repeat (2) @(negedge clk);
        if (instrmem.instr_ram[HALT_WORD] !== 32'h0000006f)
            $fatal(1, "Missing terminal jump in Output/rv64m_test.hex");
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
        arithmetic_passed = score.failures == 0 && pc_w === 64'(4 * HALT_WORD);
        if (arithmetic_passed) begin
            check_divide_retry();
            summary = {summary, ", divide retry passed"};
        end
        if (!$value$plusargs("report=%s", report_path))
            report_path = "results.txt";
        report = $fopen(report_path, "w");
        if (report == 0) $fatal(1, "Could not open %s", report_path);
        $fdisplay(report, "%s", summary);
        $fclose(report);
        if (!arithmetic_passed) $fatal(1, "%s", summary);
        $display("PASS %s", summary);
        $finish;
    end
endmodule
