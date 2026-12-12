`timescale 1ns/1ns
module rv64f_checks #(parameter bit HAS_F = 0) (input bit clk, output bit done);
    localparam logic [63:0] NAN_BITS = 64'hffff_ffff_ff80_0123;
    // x31 reports from Output/rv64f_test.s, including UXL, SXL and SD.
    localparam logic [63:0] EXPECTED[22] = '{
        0, 64'h2_0000_2000, 'hff, 'h7a, 3, 'h1a, 64'h8000_000a_0000_6000, 64'ha_0000_4000,
        NAN_BITS, 64'h8000_0002_0000_6000, NAN_BITS, 37, NAN_BITS, 64'h7f80_0123, NAN_BITS,
        'h7a, 64'h2_0000_0000, NAN_BITS, 'h7a, 64'ha_0000_4000, 'h61, NAN_BITS
    };
    localparam logic [31:0] FP_ACCESS[9] = '{
        32'h00002007, 32'h00002027, // FLW, FSW
        32'hf0040053, 32'he0000fd3, 32'h20100153, // moves and sign injection
        32'h00102ff3, 32'h00202ff3, 32'h00302ff3, 32'h0030d073 // CSR reads and write
    };
    localparam logic [31:0] UNSUPPORTED[10] = '{
        32'h002081d3, // FADD.S
        32'h00000043, 32'h00000047, 32'h0000004b, 32'h0000004f, // fused opcodes
        32'h00003007, 32'h00003027, // FLD, FSD
        32'hf0140053, 32'he0001fd3, 32'h20103153 // bad rs2, FCLASS.S, reserved sign op
    };

    cpu_pkg::irq_inputs_t irq = '0;
    logic reset = 1;
    logic fault, store;
    logic [63:0] unused_read_data, unused_alu, unused_store;
    logic [63:0] fault_pc, cause, tval, address, data, result, pc_w;
    pl_riscv_cpu #(.HAS_F(HAS_F)) dut (
        .clk, .reset, .irq, .Ext_MemWrite(1'b0), .Ext_WriteData('0), .Ext_DataAdr('0),
        .MemWrite(store), .DataAdr(address), .WriteData(data), .ReadData(unused_read_data),
        .PCW(pc_w), .Result(result), .ALUResultW(unused_alu), .WriteDataW(unused_store),
        .fault_valid(fault), .fault_pc, .fault_cause(cause), .fault_tval(tval));

    task automatic check_trap(input logic [31:0] instruction, input bit disable_fs);
        int traps;
        traps = 0;
        reset = 1;
        @(negedge clk);
        dut.instrmem.instr_ram[0] = 32'h000022b7; // lui x5,2
        dut.instrmem.instr_ram[1] = 32'h3002a073; // csrs mstatus,x5
        dut.instrmem.instr_ram[2] = disable_fs ? 32'h3002b073 : 32'h00000013;
        dut.instrmem.instr_ram[3] = instruction;
        dut.instrmem.instr_ram[4] = 32'h00002023; // younger store must be flushed
        reset = 0;
        repeat (9) begin
            @(negedge clk);
            if (fault) begin
                traps++;
                if (fault_pc !== 12 || cause !== 2 || tval !== 64'(instruction))
                    $fatal(1, "HAS_F=%d: bad trap pc=%h cause=%h tval=%h", HAS_F, fault_pc, cause, tval);
                if (dut.rvcpu.dp.execute.csrs.status[14:13] !== (HAS_F && !disable_fs ? 2'd1 : 2'd0) ||
                    dut.rvcpu.dp.execute.csrs.fcsr !== 0)
                    $fatal(1, "Unexpected FP state after trap on %h", instruction);
            end
            if (store || dut.rvcpu.dp.write_fpr || (dut.rvcpu.dp.write_gpr && pc_w == 12))
                $fatal(1, "Side effect after illegal instruction %h", instruction);
        end
        if (traps != 1) $fatal(1, "HAS_F=%d: expected one trap on %h, got %d", HAS_F, instruction, traps);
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
                if (traps != 1 || pc_w !== 24 || result !== 8192)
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
            if (dut.rvcpu.dp.StallD) stalls++;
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

    initial begin
        foreach (FP_ACCESS[i]) check_trap(FP_ACCESS[i], HAS_F);
        foreach (UNSUPPORTED[i]) check_trap(UNSUPPORTED[i], 0);
        if (HAS_F) begin
            check_retry();
            check_program();
        end
        reset = 1;
        done = 1;
    end
endmodule
