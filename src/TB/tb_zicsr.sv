// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_zicsr;
    import cpu_pkg::*;
    localparam xword_t HART = 64'h1234_5678_9abc_def0;
    localparam xword_t EXPECTED[10] = '{0, -64'd15, -64'd13, -64'd14, -64'd1,
                                        -64'd4, -64'd15, HART, HART, 1};
    logic clk;
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end
    bit bank_done;
    int bank_checks, bank_failures;
    tb_csr_bank bank_test (.clk, .done(bank_done), .checked(bank_checks), .failures(bank_failures));

    logic reset = 1;
    logic [31:0] instruction;
    xword_t pc, address, store_data, read_data;
    logic mem_write, fault_valid;
    xword_t fault_pc, fault_cause, fault_tval;
    int unsigned base_word;
    xword_t image_pc;
    // Each fault case maps one program segment to PC zero. Boot uses its own address.
    assign image_pc = pc < BOOT_PC ? pc + (xword_t'(base_word) << 2) : pc;
    instr_mem #(.PROGRAM_IMAGE("Output/zicsr_test.hex")) instrmem (
        .instr_addr(image_pc), .instr(instruction));
    xword_t ram[10];
    assign read_data = address < 80 ? ram[address[6:3]] : '0;
    funct3_t size_code;
    xword_t unused_result, unused_pc_w, unused_alu, unused_data_w;
    riscv_cpu #(.RESET_PC(BOOT_PC), .HART_ID(HART)) dut (.irq('0),
        .clk, .reset, .PC(pc), .Instr(instruction), .MemWriteM(mem_write),
        .Mem_WrAddr(address), .Mem_WrData(store_data), .ReadData(read_data), .funct3(size_code),
        .fault_valid, .fault_pc, .fault_cause, .fault_tval,
        .Result(unused_result), .PCW(unused_pc_w), .ALUResultW(unused_alu), .WriteDataW(unused_data_w));

    int stores, csr_writes, stalls, intent_errors;
    bit bad_store;
    always @(posedge clk) begin
        if (reset) begin
            stores <= 0;
            csr_writes <= 0;
            stalls <= 0;
            intent_errors <= 0;
            bad_store <= 0;
        end else begin
            if (dut.dp.StallD) stalls <= stalls + 1;
            if (mem_write) begin
                if (address < 80) ram[address[6:3]] <= store_data;
                if (address !== 64'(stores)*8 || size_code !== 3) bad_store <= 1;
                stores <= stores + 1;
            end
            if (dut.dp.execute.csrs.accept && !dut.dp.execute.csrs.illegal) begin
                if (dut.dp.execute.csrs.write_intent) csr_writes <= csr_writes + 1;
                if (base_word == 0) begin
                    // Only csrw sscratch,x5 suppresses a read in this program.
                    if (dut.dp.execute.csrs.read_intent !== (dut.dp.execute.e.pc != 'h48))
                        intent_errors <= intent_errors + 1;
                end
            end
        end
    end

    int checked, failures;
    task automatic check(input logic ok, input string what);
        checked++;
        if (ok !== 1'b1) begin
            $display("FAIL pipeline %s base=%h pc=%h", what, base_word*4, pc);
            failures++;
        end
    endtask

    task automatic boot(input int unsigned segment);
        @(negedge clk);
        #1;
        reset = 1;
        base_word = segment/4;
        @(negedge clk);
        #1;
        check(!fault_valid && !mem_write && !dut.dp.write_gpr && pc == BOOT_PC, "reset outputs");
        reset = 0;
    endtask

    task automatic run_program;
        boot(0);
        repeat (100) @(negedge clk);
        check(!fault_valid && stores == 10 && !bad_store, "ordered store count and end signature");
        foreach (EXPECTED[i]) check(ram[i] === EXPECTED[i], $sformatf("signature word %0d", i));
        check(csr_writes == 7 && stalls == 1 && intent_errors == 0, "write count, read intent and load interlock");
    endtask

    task automatic run_fault(input int unsigned segment, input xword_t expected_pc,
                             input logic [31:0] encoding);
        boot(segment);
        while (!fault_valid) @(negedge clk);
        check(fault_pc === expected_pc, "precise exception PC");
        check(fault_cause === 2, "illegal instruction cause");
        check(fault_tval === xword_t'(encoding), "faulting instruction");
        check(pc == 0, "redirected to reset value of mtvec");
        check(dut.dp.execute.csrs.mepc === expected_pc &&
              dut.dp.execute.csrs.mtval === xword_t'(encoding), "architectural trap record");
        @(negedge clk);
        check(!fault_valid && !mem_write, "trap pulse ended and younger store squashed");
        if (segment == 'h100) begin
            check(stores == 1 && !bad_store && ram[0] == 43, "older store completed once");
            check(dut.dp.decode.rf.reg_file_arr[7] == 43, "older GPR write survives fault");
            check(csr_writes == 1 && dut.dp.execute.csrs.mscratch == 7, "younger CSR squashed");
        end else check(stores == 0 && csr_writes == 0, "fault has no side effects");
    endtask

    string waveform, path, summary;
    integer report;
    initial begin
        if (!$value$plusargs("waveform=%s", waveform)) waveform = "Output/waveform.vcd";
        $dumpfile(waveform);
        $dumpvars(0, tb_zicsr);
        run_program();
        run_fault('h100, 16, 32'hf14293f3);
        run_fault('h140, 0, 32'h00004073);
        run_fault('h150, 0, 32'h777023f3);
        run_fault('h160, 4, 32'hf142b073);
        run_fault('h170, 0, 32'hf1401073);

        boot('h180);
        repeat (30) @(negedge clk);
        check(!fault_valid && stalls == 0, "immediate/address fields never stall a load");
        check(!bad_store && stores == 2 && ram[0] == HART && ram[1] == 0 && csr_writes == 2,
              "read-only CSR and zero-source swap");

        // Interrupt the pipeline between rising and falling edges. The older
        // store in M, register write in W and fault in E must all be suppressed.
        boot('h100);
        wait (mem_write && dut.dp.execute.fault_now);
        #1;
        reset = 1;
        #1;
        check(!mem_write && !dut.dp.write_gpr && !dut.dp.execute.csrs.accept, "live reset gates writes");
        @(negedge clk);
        @(negedge clk);
        check(!fault_valid && dut.dp.execute.csrs.mscratch == 0, "live reset clears bank and request");
        run_program();

        wait (bank_done);
        check(checked == 74, "completed all pipeline cases");
        summary = $sformatf("RV64Zicsr: %0d/%0d bank and pipeline checks passed",
            bank_checks + checked - failures - bank_failures, bank_checks + checked);
        if (!$value$plusargs("report=%s", path)) path = "results.txt";
        report = $fopen(path, "w");
        if (report == 0) $fatal(1, "Cannot open %s", path);
        $fdisplay(report, "%s", summary);
        $fclose(report);
        if (failures + bank_failures != 0) $fatal(1, "%s", summary);
        $display("PASS %s", summary);
        $finish;
    end
    initial begin
        #50000;
        $fatal(1, "Zicsr test timed out");
    end
endmodule
