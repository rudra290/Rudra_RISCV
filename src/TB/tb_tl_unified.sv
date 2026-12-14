// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_tl_unified (output bit done);
    import cpu_pkg::*;
    bit clk, reset = 1, seed = 1;
    always #5 clk = !clk;
    xword_t address, value, fault_pc, fault_cause, fault_tval;
    logic fault_valid;
    xword_t pc_w;
    logic unused_mem_write;
    logic [63:0] unused_write_data, unused_address, unused_read_data, unused_result, unused_alu_w;
    logic [63:0] unused_data_w;
    pl_riscv_cpu #(.UNIFIED(1), .I_LATENCY(2), .D_LATENCY(5)) dut (
        .clk, .reset, .irq('0), .Ext_MemWrite(seed), .Ext_DataAdr(address), .Ext_WriteData(value),
        .MemWrite(unused_mem_write), .WriteData(unused_write_data), .DataAdr(unused_address),
        .ReadData(unused_read_data), .PCW(pc_w), .Result(unused_result), .ALUResultW(unused_alu_w),
        .WriteDataW(unused_data_w),
        .fault_valid, .fault_pc, .fault_cause, .fault_tval);

    initial begin
        address = RAM_BASE;
        value = 'h00230313; // addi t1,t1,2
        @(negedge clk);
        address = RAM_BASE+4;
        value = 'h00008067; // ret
        @(negedge clk);
        address = 0; // An invalid external address must not alias RAM.
        value = 0;
        @(negedge clk);
        seed = 0;
        reset = 0;
        // The default linked program runs without any RAM routine.
        wait (dut.rvcpu.dp.validW && pc_w == 24);
        @(negedge clk);
        assert (!fault_valid && dut.datamem.data_ram[2] == 42);
        reset = 1;
        repeat (2) @(negedge clk);
        // Replace the increment with a call to the seeded RAM routine.
        // The unmapped load must squash the younger store.
        dut.instrmem.instr_ram[4] = 32'h000380e7; // jalr ra,0(t2)
        dut.instrmem.instr_ram[6] = 32'h1003be03; // ld t3,256(t2)
        dut.instrmem.instr_ram[7] = 32'h0003b423; // sd zero,8(t2)
        reset = 0;
        wait (fault_valid);
        @(negedge clk);
        assert (fault_pc == 'h18 && fault_cause == 5 && fault_tval == RAM_BASE+256);
        assert (dut.datamem.data_ram[62] == 41 && dut.datamem.data_ram[63] == 0);
        assert (dut.datamem.data_ram[2] == 43 && dut.datamem.data_ram[3] == 0);
        // A data-side store to ROM must be denied, with no RAM alias.
        reset = 1;
        dut.instrmem.instr_ram[0] = 32'h00003023; // sd zero,0(zero)
        repeat (2) @(negedge clk);
        reset = 0;
        wait (fault_valid);
        @(negedge clk);
        assert (fault_pc == 0 && fault_cause == 7 && fault_tval == 0);
        assert (dut.datamem.data_ram[0] == 32'h00230313);
        reset = 1;
        done = 1;
        $display("PASS unified boot, ROM data, RAM execution and unmapped access");
    end
endmodule
