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
    xword_t pc, address, store_data, read_data;
    logic mem_write, fault_valid;
    xword_t fault_pc, fault_cause, fault_tval;
    int unsigned base_word;
    xword_t image_pc;
    // Each fault case maps one program segment to PC zero. Boot uses its own address.
    assign pc = dut.dp.fetch.PC;
    assign image_pc = i_req.a.address < BOOT_PC ?
                      i_req.a.address + (xword_t'(base_word) << 2) : i_req.a.address;
    tl_pkg::tl_h2d_t i_req;
    tl_pkg::tl_d2h_t i_rsp;
    logic [63:0] rom_data;
    logic mapped;
    instr_rom #(.PROGRAM_IMAGE("Output/zicsr_test.hex")) instrmem (
        .address(image_pc), .data(rom_data), .mapped);
    logic [7:0] unused_write_mask;
    logic [63:0] unused_store_monitor;
    tl_mem_slave #(.READ_ONLY(1), .LATENCY(0)) rom (
        .clk, .reset, .req(i_req), .rsp(i_rsp), .mapped, .data(rom_data), .write_mask(unused_write_mask));
    xword_t ram[10];
    assign read_data = address < 80 ? ram[address[6:3]] : '0;
    xword_t unused_result, unused_pc_w, unused_alu, unused_data_w;
    tl_pkg::tl_h2d_t d_req;
    tl_pkg::tl_d2h_t d_rsp;
    tb_tl_data memory (.req(d_req), .rsp(d_rsp), .store(mem_write),
        .address(address), .value(store_data), .data(read_data));
    riscv_cpu #(.RESET_PC(BOOT_PC), .HART_ID(HART)) dut (.irq('0),
        .clk, .reset, .i_req, .i_rsp, .d_req, .d_rsp, .store_monitor(unused_store_monitor),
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
            if (dut.dp.hu.lwStall) stalls <= stalls + 1;
            if (mem_write) begin
                if (address < 80) ram[address[6:3]] <= store_data;
                if (address !== 64'(stores)*8 || d_req.a.size !== 3) bad_store <= 1;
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

    // SRET from M enters S even with TSR set. A legal SRET from S then
    // enters U, while a blocked instruction must trap at its own PC.
    task automatic check_control(input logic [31:0] insn, input logic [2:0] controls,
                                 input bit enter_s, input bit blocked);
        privilege_mode_t expected_origin;
        boot(0);
        instrmem.instr_ram[0] = {9'b0, controls, 8'b0, 5'd5, 7'h37}; // lui x5, controls << 8
        instrmem.instr_ram[1] = 32'h10028293; // addi x5,x5,256 (SPP)
        instrmem.instr_ram[2] = 32'h30029073; // csrw mstatus,x5
        instrmem.instr_ram[3] = 32'h141a5073; // csrwi sepc,20
        instrmem.instr_ram[4] = enter_s ? 32'h10200073 : 32'h00000013;
        instrmem.instr_ram[5] = 32'h141e5073; // csrwi sepc,28
        instrmem.instr_ram[6] = insn;
        instrmem.instr_ram[7] = 32'h00100073; // ebreak marks successful completion
        while (!fault_valid) @(negedge clk);
        expected_origin = enter_s ? PRIV_S : PRIV_M;
        if (insn == 32'h10200073 && !blocked)
            expected_origin = enter_s ? PRIV_U : PRIV_S;
        check(fault_pc == (blocked ? 24 : 28) && fault_cause == (blocked ? 2 : 3) &&
              fault_tval == (blocked ? xword_t'(insn) : 64'd28),
              $sformatf("trap for %h with mstatus[22:20]=%b", insn, controls));
        check(dut.dp.execute.csrs.status[12:11] == expected_origin,
              $sformatf("privilege after %h", insn));
    endtask

    task automatic exercise_control(input logic [31:0] insn, input logic [2:0] mask);
        check_control(insn, mask, 1, 1);
        check_control(insn, ~mask, 1, 0); // Other controls must not block this operation.
        check_control(insn, 3'b111, 0, 0);
    endtask

    task automatic check_illegal_system(input logic [31:0] insn);
        boot(0);
        instrmem.instr_ram[0] = insn;
        while (!fault_valid) @(negedge clk);
        check(fault_pc === 0 && fault_cause === 2 && fault_tval === xword_t'(insn),
              $sformatf("illegal system encoding %h", insn));
    endtask

    task automatic run_supervisor_pipeline;
        boot(0);
        instrmem.instr_ram[ 0] = 32'hfff00293; // addi x5, x0, -1
        instrmem.instr_ram[ 1] = 32'h30629073; // csrw mcounteren, x5
        instrmem.instr_ram[ 2] = 32'h30602373; // csrr x6, mcounteren
        instrmem.instr_ram[ 3] = 32'h00603023; // sd x6, 0(x0)
        instrmem.instr_ram[ 4] = 32'h30a29073; // csrw menvcfg, x5
        instrmem.instr_ram[ 5] = 32'h30a02373; // csrr x6, menvcfg
        instrmem.instr_ram[ 6] = 32'h00603423; // sd x6, 8(x0)
        instrmem.instr_ram[ 7] = 32'h00001337; // lui x6, 1
        instrmem.instr_ram[ 8] = 32'ha0430313; // addi x6, x6, -1532 (0xa04: bits 11, 9, 2)
        instrmem.instr_ram[ 9] = 32'h30231073; // csrw medeleg, x6
        instrmem.instr_ram[10] = 32'h30202373; // csrr x6, medeleg
        instrmem.instr_ram[11] = 32'h00603823; // sd x6, 16(x0)
        instrmem.instr_ram[12] = 32'h0a100313; // addi x6, x0, 0xa1 (stvec=0xa0|1 vectored)
        instrmem.instr_ram[13] = 32'h10531073; // csrw stvec, x6
        instrmem.instr_ram[14] = 32'h12000313; // addi x6, x0, 0x120 (SPP=1, SPIE=1)
        instrmem.instr_ram[15] = 32'h30031073; // csrw mstatus, x6
        instrmem.instr_ram[16] = 32'h04c00313; // addi x6, x0, 0x4c
        instrmem.instr_ram[17] = 32'h14131073; // csrw sepc, x6
        instrmem.instr_ram[18] = 32'h10200073; // sret (M -> S)
        instrmem.instr_ram[19] = 32'h10629073; // csrw scounteren, x5
        instrmem.instr_ram[20] = 32'h10602373; // csrr x6, scounteren
        instrmem.instr_ram[21] = 32'h00603c23; // sd x6, 24(x0)
        instrmem.instr_ram[22] = 32'h10a29073; // csrw senvcfg, x5
        instrmem.instr_ram[23] = 32'h10a02373; // csrr x6, senvcfg
        instrmem.instr_ram[24] = 32'h02603023; // sd x6, 32(x0)
        instrmem.instr_ram[25] = 32'h306023f3; // csrr x7, mcounteren (S -> S illegal)
        instrmem.instr_ram[26] = 32'h30a023f3; // csrr x7, menvcfg (S -> S illegal)
        instrmem.instr_ram[27] = 32'h00000073; // ecall (S -> S delegated)
        instrmem.instr_ram[28] = 32'h10002373; // csrr x6, sstatus
        instrmem.instr_ram[29] = 32'h02603423; // sd x6, 40(x0)
        instrmem.instr_ram[30] = 32'h10001073; // csrw sstatus, x0
        instrmem.instr_ram[31] = 32'h08800313; // addi x6, x0, 0x88
        instrmem.instr_ram[32] = 32'h14131073; // csrw sepc, x6
        instrmem.instr_ram[33] = 32'h10200073; // sret (S -> U)
        instrmem.instr_ram[34] = 32'h106023f3; // csrr x7, scounteren (U -> S illegal)
        instrmem.instr_ram[35] = 32'h10a023f3; // csrr x7, senvcfg (U -> S illegal)
        instrmem.instr_ram[36] = 32'h00000073; // ecall (U -> M, medeleg[8]=0)
        instrmem.instr_ram[37] = 32'h0000006f; // j .
        instrmem.instr_ram[40] = 32'h14202473; // csrr x8, scause
        instrmem.instr_ram[41] = 32'h141024f3; // csrr x9, sepc
        instrmem.instr_ram[42] = 32'h00448493; // addi x9, x9, 4
        instrmem.instr_ram[43] = 32'h14149073; // csrw sepc, x9
        instrmem.instr_ram[44] = 32'h10200073; // sret

        while (!fault_valid) @(negedge clk);
        check(fault_pc === 64'h64 && fault_cause === 2 && fault_tval === 64'h306023f3 &&
              dut.dp.execute.privilege === PRIV_S && dut.dp.execute.csrs.status[8] === 1'b1,
              "mcounteren traps horizontally in S");
        @(negedge clk);
        while (!fault_valid) @(negedge clk);
        check(fault_pc === 64'h68 && fault_cause === 2 && fault_tval === 64'h30a023f3 &&
              dut.dp.execute.privilege === PRIV_S, "menvcfg traps horizontally in S");
        @(negedge clk);
        while (!fault_valid) @(negedge clk);
        check(fault_pc === 64'h6c && fault_cause === 9 && fault_tval === 0 &&
              dut.dp.execute.privilege === PRIV_S && dut.dp.execute.csrs.status[8] === 1'b1,
              "S-mode ECALL delegates horizontally when medeleg[9]=1");
        @(negedge clk);
        while (!fault_valid) @(negedge clk);
        check(fault_pc === 64'h88 && fault_cause === 2 && fault_tval === 64'h106023f3 &&
              dut.dp.execute.privilege === PRIV_S && dut.dp.execute.csrs.status[8] === 1'b0,
              "scounteren traps from U to S");
        @(negedge clk);
        while (!fault_valid) @(negedge clk);
        check(fault_pc === 64'h8c && fault_cause === 2 && fault_tval === 64'h10a023f3 &&
              dut.dp.execute.privilege === PRIV_S && dut.dp.execute.csrs.status[8] === 1'b0,
              "senvcfg traps from U to S");
        @(negedge clk);
        while (!fault_valid) @(negedge clk);
        check(fault_pc === 64'h90 && fault_cause === 8 && fault_tval === 0 &&
              dut.dp.execute.privilege === PRIV_M && dut.dp.execute.csrs.status[12:11] === PRIV_U,
              "U-mode ECALL traps to M when medeleg[8]=0");
        check(!bad_store && stores == 6 && ram[0] == 0 && ram[1] == 0 && ram[2] == 64'h204 &&
              ram[3] == 0 && ram[4] == 0 && ram[5] == 64'h2_0000_0022,
              "supervisor config/counter WARL-0 and delegated sstatus state");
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

        exercise_control(32'h10200073, 3'b100); // SRET
        exercise_control(32'h10500073, 3'b010); // WFI
        exercise_control(32'h12b50073, 3'b001); // SFENCE.VMA x10,x11
        exercise_control(32'h12000073, 3'b001); // SFENCE.VMA x0,x0
        exercise_control(32'h18002373, 3'b001); // csrr x6,satp
        exercise_control(32'h18002073, 3'b001); // csrrs x0,satp,x0
        exercise_control(32'h18029073, 3'b001); // csrw satp,x5
        check_illegal_system(32'h120000f3); // SFENCE.VMA with rd=x1
        check_illegal_system(32'h105000f3); // WFI with rd=x1
        check_illegal_system(32'h10508073); // WFI with rs1=x1
        check_illegal_system(32'h10208073); // SRET with rs1=x1
        run_supervisor_pipeline();

        wait (bank_done);
        check(checked == 153, "completed all pipeline cases");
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
