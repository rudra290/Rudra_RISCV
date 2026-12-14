// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module rv64f_checks #(parameter bit DOUBLE = 0) (input bit clk, output bit done);
    localparam logic [63:0] NAN_BITS = 64'hffff_ffff_ff80_0123;
    // x31 reports from Output/rv64f_test.s, including UXL, SXL and SD.
    localparam logic [63:0] EXPECTED[22] = '{
        0, 64'h2_0000_2000, 'hff, 'h7a, 3, 'h1a, 64'h8000_000a_0000_6000, 64'ha_0000_4000,
        NAN_BITS, 64'h8000_0002_0000_6000, NAN_BITS, 37, NAN_BITS, 64'h7f80_0123, NAN_BITS,
        'h7a, 64'h2_0000_0000, NAN_BITS, 'h7a, 64'ha_0000_4000, 'h61, NAN_BITS
    };
    localparam logic [31:0] FP_ACCESS[34] = '{
        32'h181071d3, 32'h580172d3, // FDIV.S, FSQRT.S
        32'h20101153, 32'h20102153, // FSGNJN.S, FSGNJX.S
        32'hd0030353, 32'hd01303d3, 32'hd0230453, 32'hd03374d3, // FCVT.S.W/WU/L/LU
        32'hc0007fd3, 32'hc0100fd3, 32'hc0201fd3, 32'hc0304fd3, // FCVT.W/WU/L/LU.S
        32'h282081d3, 32'h282091d3, // FMIN.S, FMAX.S
        32'ha020a1d3, 32'ha02091d3, 32'ha02081d3, 32'he0001fd3, // FEQ, FLT, FLE, FCLASS
        32'h102081d3, // FMUL.S
        32'h00000043, 32'h00000047, 32'h0000004b, 32'h0000004f, // fused opcodes
        32'h002081d3, 32'h082081d3, // FADD.S, FSUB.S
        32'h00002007, 32'h00002027, // FLW, FSW
        32'hf0040053, 32'he0000fd3, 32'h20100153, // moves and sign injection
        32'h00102ff3, 32'h00202ff3, 32'h00302ff3, 32'h0030d073 // CSR reads and write
    };
    localparam logic [31:0] UNSUPPORTED[33] = '{
        32'h181051d3, 32'h181061d3, 32'h580152d3, 32'h580162d3, // reserved rounding
        32'h1c1071d3, 32'h5c0172d3, 32'h581172d3, // unsupported formats, nonzero sqrt rs2
        32'hc0400fd3, 32'hd0430353, // reserved FCVT integer format
        32'hc4000fd3, 32'hd4030353, // unsupported conversion format
        32'hc0005fd3, 32'hd0036353, // reserved FCVT rounding
        32'h2820a1d3, 32'ha020b1d3, 32'he0002fd3, // reserved funct3
        32'h2c2081d3, 32'ha420a1d3, 32'he4001fd3, // unsupported comparison format
        32'h0020d1d3, 32'h0020e1d3, // reserved static rounding modes
        32'h1020d1d3, 32'h0020e1c3, // reserved rounding in FMUL.S and FMADD.S
        32'h142081d3, // unsupported multiply format
        32'h04000043, 32'h04000047, 32'h0600004b, 32'h0600004f, // unsupported R4 formats
        32'h00004007, 32'h00004027, // unsupported load and store widths
        32'hf0140053, 32'he0101fd3, 32'h20103153 // bad rs2 on FMV/FCLASS, reserved sign op
    };

    cpu_pkg::irq_inputs_t irq = '0;
    logic reset = 1;
    logic fault, store;
    logic [63:0] unused_read_data, unused_alu, unused_store;
    logic [63:0] fault_pc, cause, tval, address, data, result, pc_w;
    pl_riscv_cpu dut (
        .clk, .reset, .irq, .Ext_MemWrite(1'b0), .Ext_WriteData('0), .Ext_DataAdr('0),
        .MemWrite(store), .DataAdr(address), .WriteData(data), .ReadData(unused_read_data),
        .PCW(pc_w), .Result(result), .ALUResultW(unused_alu), .WriteDataW(unused_store),
        .fault_valid(fault), .fault_pc, .fault_cause(cause), .fault_tval(tval));

    // Compare the core's single PC register against a full PC delay line.
    logic [63:0] issued_pc[4];
    always @(posedge clk) begin
        issued_pc[0] <= dut.rvcpu.dp.execute.e.pc;
        for (int i = 1; i < 4; i++) issued_pc[i] <= issued_pc[i-1];
        if (!reset && dut.rvcpu.dp.execute.fp_done && dut.rvcpu.dp.execute.fp_pc !== issued_pc[3])
            $fatal(1, "FP completion PC mismatch, expected %h", issued_pc[3]);
    end

    task automatic check_trap(input logic [31:0] instruction, input bit disable_fs,
                              input logic [2:0] bad_frm = 0, input logic [63:0] expected_cause = 2,
                              input logic [63:0] bad_address = 0);
        int traps;
        logic [1:0] expected_fs;
        expected_fs = !disable_fs ? 2'd1 : 2'd0;
        if (bad_frm != 0) expected_fs = 2'd3;
        traps = 0;
        reset = 1;
        @(negedge clk);
        dut.instrmem.instr_ram[0] = 32'h000022b7; // lui x5,2
        dut.instrmem.instr_ram[1] = 32'h3002a073; // csrs mstatus,x5
        dut.instrmem.instr_ram[2] = disable_fs ? 32'h3002b073 : 32'h00000013;
        if (bad_frm != 0)
            dut.instrmem.instr_ram[2] = {12'h002, 2'b00, bad_frm, 3'b101, 5'b0, 7'h73};
        dut.instrmem.instr_ram[3] = instruction;
        dut.instrmem.instr_ram[4] = 32'h00002023; // younger store must be flushed
        reset = 0;
        // Start the fault observation window at the test entry.
        repeat (8) begin
            @(negedge clk);
            if (dut.rvcpu.dp.fetch.PC == 0) break;
        end
        if (dut.rvcpu.dp.fetch.PC !== 0) $fatal(1, "Boot did not reach the FP test");
        repeat (9) begin
            @(negedge clk);
            if (fault) begin
                traps++;
                if (fault_pc !== 12 || cause !== expected_cause ||
                    tval !== (expected_cause == 2 ? 64'(instruction) : bad_address))
                    $fatal(1, "bad trap pc=%h cause=%h tval=%h", fault_pc, cause, tval);
                if (dut.rvcpu.dp.execute.csrs.status[14:13] !== expected_fs ||
                    dut.rvcpu.dp.execute.csrs.fcsr !== {bad_frm, 5'd0})
                    $fatal(1, "Unexpected FP state after trap on %h", instruction);
            end
            if (store || dut.rvcpu.dp.write_fpr || (dut.rvcpu.dp.write_gpr && pc_w == 12) ||
                dut.rvcpu.dp.execute.iterative_request || dut.rvcpu.dp.execute.fp_issue)
                $fatal(1, "Side effect after faulting instruction %h", instruction);
        end
        if (traps != 1) $fatal(1, "expected one trap on %h, got %d", instruction, traps);
    endtask

    task automatic check_retry;
        int traps, writes, stores;
        traps = 0;
        writes = 0;
        stores = 0;
        reset = 1;
        @(negedge clk);
        dut.instrmem.instr_ram[0] = 32'h02800113; // addi x2,x0,40
        dut.instrmem.instr_ram[1] = 32'h30511073; // csrw mtvec,x2
        dut.instrmem.instr_ram[2] = 32'h000022b7; // lui x5,2
        dut.instrmem.instr_ram[3] = 32'h3002a073; // csrs mstatus,x5 (Initial)
        dut.instrmem.instr_ram[4] = 32'h30446073; // csrsi mie,8
        dut.instrmem.instr_ram[5] = 32'h30046073; // csrsi mstatus,8
        dut.instrmem.instr_ram[6] = 32'hf0028053; // fmv.w.x f0,x5
        dut.instrmem.instr_ram[7] = 32'h00002027; // fsw f0,0(x0)
        dut.instrmem.instr_ram[8] = 32'h0000006f; // j .
        dut.instrmem.instr_ram[10] = 32'h30200073; // mret
        irq.machine_software = 1;
        reset = 0;
        repeat (32) begin
            @(negedge clk);
            if (fault) begin
                if (fault_pc !== 24 || cause !== 64'h8000_0000_0000_0003 ||
                    dut.rvcpu.dp.execute.csrs.status[14:13] !== 2'd1)
                    $fatal(1, "Interrupted FMV changed FS or reported wrong trap");
                irq.machine_software = 0;
                traps++;
            end
            if (dut.rvcpu.dp.write_fpr) begin
                if (traps != 1 || pc_w !== 24 || result !== 64'hffff_ffff_0000_2000)
                    $fatal(1, "Incorrect FMV retry");
                writes++;
            end
            if (store) begin
                if (traps != 1 || address !== 0 || data !== 8192)
                    $fatal(1, "Incorrect FSW after retry");
                stores++;
            end
        end
        if (traps != 1 || writes != 1 || stores != 1)
            $fatal(1, "FMV retry: traps=%d writes=%d stores=%d", traps, writes, stores);
    endtask

    task automatic check_program;
        int reports, stores, stalls, fp_writes;
        reports = 0;
        stores = 0;
        stalls = 0;
        fp_writes = 0;
        reset = 1;
        @(negedge clk);
        $readmemh("Output/rv64f_test.hex", dut.instrmem.instr_ram);
        reset = 0;
        repeat (100) begin
            @(negedge clk);
            if (fault) $fatal(1, "Unexpected trap at PC %h on %h", fault_pc, tval);
            if (dut.rvcpu.dp.hu.lwStall && dut.rvcpu.dp.memory_ready) stalls++;
            if (dut.rvcpu.dp.write_fpr) fp_writes++;
            if (store) begin
                if (address !== (stores == 0 ? 64'd32 : 64'd40) || data !== 64'hff80_0123)
                    $fatal(1, "Bad FSW to %h with data %h", address, data);
                stores++;
            end
            if (dut.rvcpu.dp.write_gpr && dut.rvcpu.dp.w.wb.rd == 31) begin
                if (reports >= $size(EXPECTED) || result !== EXPECTED[reports])
                    $fatal(1, "Report %d PC %h: got %h, expected %h", reports, pc_w, result, EXPECTED[reports]);
                reports++;
            end
        end
        if (reports != $size(EXPECTED) || stores != 2 || stalls != 2 || fp_writes != 8)
            $fatal(1, "reports=%d stores=%d stalls=%d FP writes=%d", reports, stores, stalls, fp_writes);
    endtask

    task automatic check_compare;
        localparam logic [63:0] REPORTS[24] = '{
            64'hffff_ffff_8000_0000, 16, 1, 0, 1, // signed zeros
            41, 1, 1, // load, integer and arithmetic forwarding
            256, 0, 'he1, 64'ha_0000_4000, // classify sNaN, quiet FEQ, Clean
            64'h8000_000a_0000_6000, 'h11, // FLT to x0 sets Dirty and NV
            0, 16, 0, 16, 64'hffff_ffff_bf80_0000, 16, 'h7fc00000, 'he0,
            0, 16 // FLT and NV on retry
        };
        int reports, stores;
        reports = 0;
        stores = 0;
        reset = 1;
        @(negedge clk);
        $readmemh("Output/rv64f_compare.hex", dut.instrmem.instr_ram);
        irq.machine_software = 1;
        reset = 0;
        repeat (90) begin
            @(negedge clk);
            if (fault) begin
                if (!irq.machine_software || fault_pc !== 'hd8 || cause !== 64'h8000_0000_0000_0003 ||
                    dut.rvcpu.dp.execute.csrs.status[14:13] !== 2'd2 ||
                    dut.rvcpu.dp.execute.csrs.fcsr !== 8'he0)
                    $fatal(1, "Unexpected compare trap or premature flag update at %h", fault_pc);
                irq.machine_software = 0;
            end
            if (store) begin
                if (address !== 0 || data !== 64'hbf80_0000)
                    $fatal(1, "Incorrect compare test store %h to %h", data, address);
                stores++;
            end
            if (dut.rvcpu.dp.write_gpr && dut.rvcpu.dp.w.wb.rd == 31) begin
                if (reports >= $size(REPORTS) || result !== REPORTS[reports])
                    $fatal(1, "Compare PC %h: got %h, expected %h", pc_w, result, REPORTS[reports]);
                reports++;
            end
        end
        if (irq.machine_software || reports != $size(REPORTS) || stores != 1)
            $fatal(1, "Compare reports=%d stores=%d pending=%b", reports, stores, irq.machine_software);
    endtask

    task automatic check_conversions;
        localparam logic [63:0] REPORTS[22] = '{
            1, 2, 1, 2, 64'hffff_ffff_bf80_0000, 'h4f800000, 64'hffff_ffff_bf80_0000, 'h5f7fffff, 1,
            64'hffff_ff00_0000_0000, 64'ha_0000_4000, 64'h8000_000a_0000_6000, '1, 17,
            64'h7fff_ffff_ffff_ffff, 16, 15, 14, 0, 64'h8000_0000_0000_0000, 'h7fffffff, 16
        };
        int reports, stores, traps, stream, last_cycle;
        reports = 0;
        stores = 0;
        traps = 0;
        stream = 0;
        last_cycle = 0;
        reset = 1;
        @(negedge clk);
        $readmemh("Output/rv64f_convert.hex", dut.instrmem.instr_ram);
        reset = 0;
        for (int cycle = 0; cycle < 150; cycle++) begin
            @(negedge clk);
            if (traps == 0 && dut.rvcpu.dp.execute.e.pc == 'hc8) irq.machine_software = 1;
            if (fault) begin
                if (!irq.machine_software || cause !== 64'h8000_0000_0000_0003 ||
                    fault_pc !== 'hc8 || dut.rvcpu.dp.execute.csrs.fcsr !== 8'h40)
                    $fatal(1, "Bad conversion interrupt or premature NV at %h", fault_pc);
                irq.machine_software = 0;
                traps++;
            end
            if (store) begin
                if (address !== (stores == 0 ? 0 : 4) || data !== (stores == 0 ? 7 : 64'h4160_0000))
                    $fatal(1, "Bad conversion test store %h at %h", data, address);
                stores++;
            end
            if ((dut.rvcpu.dp.write_gpr || dut.rvcpu.dp.write_fpr) && pc_w >= 'h18 && pc_w <= 'h34) begin
                if (pc_w !== 24 + 4 * 64'(stream) || dut.rvcpu.dp.write_gpr !== stream[0] ||
                    (stream != 0 && cycle != last_cycle + 1))
                    $fatal(1, "Conversion stream bubble or incorrect writeback at %h", pc_w);
                stream++;
                last_cycle = cycle;
            end
            if (dut.rvcpu.dp.write_gpr && dut.rvcpu.dp.w.wb.rd == 31) begin
                if (reports >= $size(REPORTS) || result !== REPORTS[reports])
                    $fatal(1, "FCVT PC %h: got %h, expected %h", pc_w, result, REPORTS[reports]);
                reports++;
            end
        end
        if (reports != $size(REPORTS) || stores != 2 || traps != 1 || stream != 8)
            $fatal(1, "FCVT reports=%d stores=%d traps=%d stream=%d", reports, stores, traps, stream);
    endtask

    task automatic check_divsqrt;
        localparam logic [63:0] DIV_PC = 'h3c, SQRT_PC = 'h54;
        localparam logic [63:0] REPORTS[22] = '{
            'h3eaaaaab, 'h3f800000, 1, 'h3fb504f4, 1, // dynamic round up
            2, 'h3f000000, 0, // dependent add, divide, sqrt, conversion and load
            'h7f800000, 8, 0, 'h7fc00000, 16, // DZ versus NV
            64'hffff_ffff_8000_0000, 'h7fc00000, 16, // sqrt(-0) and sqrt(-0.5)
            0, 'h7f7fffff, 7, 64'h2_0000_0000, 'h1a3504f3, 'h61
        };
        int reports, stores, traps, retries, elapsed;
        logic [63:0] target;
        reset = 1;
        @(negedge clk);
        $readmemh("Output/rv64f_divsqrt.hex", dut.instrmem.instr_ram);
        // Cancel each kind of operation during its recurrence, then reboot.
        for (int test = 0; test < 2; test++) begin
            target = test == 0 ? DIV_PC : SQRT_PC;
            reset = 0;
            repeat (100) begin
                @(negedge clk);
                if (dut.rvcpu.dp.execute.iterative_request && dut.rvcpu.dp.execute.e.pc == target) break;
            end
            repeat (10) @(negedge clk);
            if (!dut.rvcpu.dp.execute.iterative_request || dut.rvcpu.dp.execute.e.pc !== target)
                $fatal(1, "Did not reach iterative reset target %h", target);
            reset = 1;
            @(negedge clk);
            if (dut.rvcpu.dp.execute.iterative_ready || dut.rvcpu.dp.execute.fp_busy ||
                dut.rvcpu.dp.execute.csrs.fcsr !== 0 || dut.rvcpu.dp.execute.csrs.fp_enabled)
                $fatal(1, "Reset failed to cancel divide/sqrt");
        end

        reports = 0;
        stores = 0;
        traps = 0;
        retries = 0;
        elapsed = 0;
        reset = 0;
        repeat (650) begin
            @(negedge clk);
            target = traps == 0 ? DIV_PC : SQRT_PC;
            // Interrupt division midway and square root on its ready cycle.
            if (traps < 2 && dut.rvcpu.dp.execute.iterative_request && dut.rvcpu.dp.execute.e.pc == target) begin
                elapsed++;
                if (traps == 0 ? elapsed == 12 : dut.rvcpu.dp.execute.iterative_ready)
                    irq.machine_software = 1;
            end
            if (fault) begin
                if (!irq.machine_software || fault_pc !== target || cause !== 64'h8000_0000_0000_0003 ||
                    dut.rvcpu.dp.execute.csrs.status[14:13] !== 2'd2 ||
                    dut.rvcpu.dp.execute.csrs.fcsr !== 8'h60)
                    $fatal(1, "Premature divide/sqrt effects or incorrect trap at %h", fault_pc);
                irq.machine_software = 0;
                traps++;
            end
            if (dut.rvcpu.dp.write_fpr && (pc_w == DIV_PC || pc_w == SQRT_PC)) begin
                if (traps != retries + 1 || pc_w !== (retries == 0 ? DIV_PC : SQRT_PC))
                    $fatal(1, "Unexpected iterative write at %h", pc_w);
                retries++;
            end
            if (store) begin
                if (address !== 0 || data !== 64'h40000000)
                    $fatal(1, "Incorrect square root store %h at %h", data, address);
                stores++;
            end
            if (dut.rvcpu.dp.write_gpr && dut.rvcpu.dp.w.wb.rd == 31) begin
                if (reports >= $size(REPORTS) || result !== REPORTS[reports])
                    $fatal(1, "Divide/sqrt PC %h: got %h, expected %h", pc_w, result, REPORTS[reports]);
                reports++;
            end
        end
        if (reports != $size(REPORTS) || stores != 1 || traps != 2 || retries != 2)
            $fatal(1, "Divide/sqrt reports=%d stores=%d traps=%d retries=%d", reports, stores, traps, retries);
    endtask

    task automatic check_arithmetic(input bit fused);
        localparam logic [63:0] REPORTS[11] = '{
            'h3f800001, 'h61, 64'h8000_000a_0000_6000, 'h15, 0, 'h7f7fffff, 'h7fc00000,
            64'hffff_ffff_8000_0000, 'h33800000, 64'h2_0000_0000, 'h34800000
        };
        localparam logic [63:0] FMA_REPORTS[17] = '{
            'h40e00000, 'h40a00000, 64'hffff_ffff_c0a0_0000, 64'hffff_ffff_c0e0_0000,
            'h41500000, 0, 'h42140000, 64'hffff_ffff_a880_0000, 0, 0, 1, 1, 3, 2, 3, 'h7fc00000, 16
        };
        int reports, stores, issues, report_count;
        logic [63:0] expected;
        report_count = fused ? $size(FMA_REPORTS) : $size(REPORTS);
        reports = 0;
        stores = 0;
        issues = 0;
        reset = 1;
        @(negedge clk);
        if (fused) $readmemh("Output/rv64f_fma.hex", dut.instrmem.instr_ram);
        else $readmemh("Output/rv64f_add.hex", dut.instrmem.instr_ram);
        reset = 0;
        repeat (150) begin
            @(negedge clk);
            if (fault) $fatal(1, "Unexpected arithmetic trap at %h on %h", fault_pc, tval);
            if (dut.rvcpu.dp.execute.fp_issue) issues++;
            if (store) begin
                if (address !== 0 || data !== (fused ? 64'h40e00000 : 64'h34000000))
                    $fatal(1, "Wrong dependent FSW %h at %h", data, address);
                stores++;
            end
            if (dut.rvcpu.dp.write_gpr && dut.rvcpu.dp.w.wb.rd == 31) begin
                if (reports >= report_count) $fatal(1, "Extra arithmetic report at PC %h", pc_w);
                expected = fused ? FMA_REPORTS[reports] : REPORTS[reports];
                if (result !== expected)
                    $fatal(1, "Arithmetic PC %h: got %h, expected %h", pc_w, result, expected);
                reports++;
            end
        end
        if (reports != report_count || stores != 1 || issues != (fused ? 17 : 12))
            $fatal(1, "Arithmetic reports=%d stores=%d issued=%d", reports, stores, issues);
    endtask

    // Interrupt after 1..4 issues to exercise each occupancy. Zero runs at full rate.
    task automatic check_stream(input int interrupt_after, input bit mixed);
        // rd starts at zero in each template. f0 = 1, f1 = half an ulp at 1.
        localparam logic [31:0] OPS[7] = '{
            32'h00100053, 32'h08100053, 32'h10000053, // add, subtract, multiply
            32'h08000043, 32'h08000047, 32'h0800004b, 32'h0800004f
        };
        localparam logic [31:0] VALUES[7] = '{
            'h3f800000, 'h3f7fffff, 'h3f800000, 'h3f800000, 'h3f7fffff, 'hbf7fffff, 'hbf800000
        };
        int writes, traps, cycle, last_cycle;
        logic [63:0] retry_pc;
        writes = 0;
        traps = 0;
        last_cycle = 0;
        retry_pc = 40 + 4 * 64'(interrupt_after);
        reset = 1;
        @(negedge clk);
        dut.instrmem.instr_ram[0] = 32'h0c000113; // addi x2,x0,192
        dut.instrmem.instr_ram[1] = 32'h30511073; // csrw mtvec,x2
        dut.instrmem.instr_ram[2] = 32'h000022b7; // lui x5,2
        dut.instrmem.instr_ram[3] = 32'h3002a073; // csrs mstatus,x5
        dut.instrmem.instr_ram[4] = 32'h30446073; // csrsi mie,8
        dut.instrmem.instr_ram[5] = 32'h30046073; // csrsi mstatus,8
        dut.instrmem.instr_ram[6] = 32'h3f800337; // 1.0
        dut.instrmem.instr_ram[7] = 32'hf0030053; // fmv.w.x f0,x6
        dut.instrmem.instr_ram[8] = 32'h33800337; // 2^-24
        dut.instrmem.instr_ram[9] = 32'hf00300d3; // fmv.w.x f1,x6
        for (int i = 0; i < 32; i++)
            dut.instrmem.instr_ram[10+i] = OPS[mixed ? i%7 : 0] | ((2+i%30) << 7);
        dut.instrmem.instr_ram[42] = 32'h0000006f;
        dut.instrmem.instr_ram[48] = 32'h30200073; // mret
        reset = 0;
        // Cancel a full pipeline before the throughput test. The next boot
        // must see FS Off and no surviving result or accrued exception.
        if (interrupt_after == 0) begin
            repeat (48) begin
                @(negedge clk);
                if (dut.rvcpu.dp.execute.e.pc == 56) break;
            end
            if (!dut.rvcpu.dp.execute.fp_done) $fatal(1, "Pipeline failed to fill");
            reset = 1;
            @(negedge clk);
            if (dut.rvcpu.dp.execute.fp_busy || dut.rvcpu.dp.execute.csrs.fp_enabled ||
                dut.rvcpu.dp.execute.csrs.fcsr !== 0 || dut.rvcpu.dp.write_fpr)
                $fatal(1, "Reset left an FP operation or FP state active");
            reset = 0;
        end
        for (cycle = 0; cycle < 90; cycle++) begin
            @(negedge clk);
            if (interrupt_after != 0 && traps == 0 && dut.rvcpu.dp.execute.e.pc == retry_pc)
                irq.machine_software = 1;
            if (fault) begin
                if (!irq.machine_software || cause !== 64'h8000_0000_0000_0003 ||
                    fault_pc !== retry_pc || dut.rvcpu.dp.execute.csrs.fcsr !== 1)
                    $fatal(1, "Incorrect interrupt or missing accrued flags at %h", fault_pc);
                irq.machine_software = 0;
                traps++;
            end
            if (dut.rvcpu.dp.write_fpr && pc_w >= 40) begin
                if (pc_w !== 40 + 4 * 64'(writes) || result !== cpu_pkg::box_s(VALUES[mixed ? writes%7 : 0]) ||
                    dut.rvcpu.dp.w.wb.rd !== 5'(2+writes%30))
                    $fatal(1, "Incorrect arithmetic write %0d at PC %h: %h", writes, pc_w, result);
                if (writes != 0 && interrupt_after == 0 && cycle != last_cycle + 1)
                    $fatal(1, "Bubble in independent stream at PC %h", pc_w);
                last_cycle = cycle;
                writes++;
            end
        end
        if (writes != 32 || traps != int'(interrupt_after != 0))
            $fatal(1, "Stream wrote %d results with %d traps", writes, traps);
    endtask

    task automatic check_double;
        localparam logic [63:0] THREE = 64'h4008_0000_0000_0000;
        localparam logic [63:0] REPORTS[18] = '{
            6, THREE, 1, 64'hffff_ffff_4040_0000, THREE, 64'h7ff8_0000_0000_0000, 0,
            'h7f80_0001, 64'hffff_ffff_7f80_0001, 256, 64'hfff0_0000_0000_0042, 256,
            64'h3ff0_0000_0000_0000, 16, 24, 64'h3ff0_0000_0000_0001, 'h61, THREE
        };
        localparam logic [63:0] ADDRESSES[4] = '{56, 72, 80, 280};
        localparam logic [63:0] STORES[4] = '{64'h4000_0000_0000_0000, 'h7f80_0001, THREE, THREE};
        int reports, stores;
        reports = 0;
        stores = 0;
        check_trap(32'h02000053, 1); // FADD.D with FS Off
        check_trap(32'h0042b007, 1); // FS Off precedes FLD alignment
        check_trap(32'h0042b007, 0, 0, 4, 8196);
        check_trap(32'h0002b227, 0, 0, 6, 8196);
        check_trap(32'h42005053, 0); // reserved rounding on FCVT.D.S
        check_trap(32'h42100053, 0); // invalid FCVT source
        check_trap(32'h02007053, 0, 7);
        reset = 1;
        @(negedge clk);
        $readmemh("Output/rv64d_test.hex", dut.instrmem.instr_ram);
        reset = 0;
        repeat (350) begin
            @(negedge clk);
            if (fault) $fatal(1, "Unexpected RV64D trap PC %h tval %h", fault_pc, tval);
            if (store) begin
                if (stores >= $size(STORES) || address !== ADDRESSES[stores] || data !== STORES[stores])
                    $fatal(1, "Unexpected store %h at %h", data, address);
                stores++;
            end
            if (dut.rvcpu.dp.write_gpr && dut.rvcpu.dp.w.wb.rd == 31) begin
                if (reports >= $size(REPORTS) || result !== REPORTS[reports])
                    $fatal(1, "RV64D PC %h got %h expected %h", pc_w, result, REPORTS[reports]);
                reports++;
            end
        end
        if (reports != $size(REPORTS) || stores != $size(STORES))
            $fatal(1, "RV64D reports=%d stores=%d", reports, stores);
    endtask

    initial begin
        if (DOUBLE) check_double();
        else check_single();
        reset = 1;
        done = 1;
    end

    task automatic check_single;
        foreach (FP_ACCESS[i]) check_trap(FP_ACCESS[i], 1);
        foreach (UNSUPPORTED[i]) check_trap(UNSUPPORTED[i], 0);
        // Disabled FP access must trap as illegal before checking alignment.
        check_trap(32'hfff2a007, 1); // flw f0,-1(x5)
        check_trap(32'hfe02afa7, 1); // fsw f0,-1(x5)
        // x5 holds the FS enable mask (0x2000) and doubles as the base.
        for (int offset = 1; offset <= 3; offset++) begin
            check_trap(32'h0002a007 | (offset << 20), 0, 0, 4, 8192 + 64'(offset));
            check_trap(32'h0002a027 | (offset << 7), 0, 0, 6, 8192 + 64'(offset));
        end
        check_trap(32'hfff2a007, 0, 0, 4, 8191);
        check_trap(32'hfe02afa7, 0, 0, 6, 8191);
        for (int mode = 5; mode <= 7; mode++) begin
            check_trap(32'h0020f1d3, 0, 3'(mode)); // FADD.S
            check_trap(32'h1020f1d3, 0, 3'(mode)); // FMUL.S
            check_trap(32'h0020f1c3, 0, 3'(mode)); // FMADD.S
            check_trap(32'hc0007fd3, 0, 3'(mode)); // FCVT.W.S
            check_trap(32'hd03374d3, 0, 3'(mode)); // FCVT.S.LU
            check_trap(32'h181071d3, 0, 3'(mode)); // FDIV.S
            check_trap(32'h580172d3, 0, 3'(mode)); // FSQRT.S
        end
        check_retry();
        check_program();
        check_compare();
        check_conversions();
        check_divsqrt();
        check_arithmetic(0);
        check_arithmetic(1);
        check_stream(0, 0);
        for (int i = 0; i <= 4; i++) check_stream(i, 1);
    endtask
endmodule
