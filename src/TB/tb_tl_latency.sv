// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_tl_latency (output bit done);
    import tl_pkg::*;
    bit clk, reset = 1;
    always #5 clk = !clk;
    int delay_cycles;
    logic fault_valid, mapped;
    logic [63:0] fault_pc, fault_cause, fault_tval;
    logic [63:0] pc, result, rom_data, ram_data;
    tl_h2d_t i_req, d_req, rom_req, ram_req;
    tl_d2h_t i_rsp, d_rsp, rom_rsp, ram_rsp;
    logic [63:0] unused_store_monitor, unused_alu_w, unused_data_w;
    riscv_cpu #(.RESET_PC(cpu_pkg::BOOT_PC)) cpu (
        .clk, .reset, .irq('0), .i_req, .i_rsp, .d_req, .d_rsp,
        .fault_valid, .fault_pc, .fault_cause, .fault_tval,
        .store_monitor(unused_store_monitor), .Result(result), .PCW(pc), .ALUResultW(unused_alu_w),
        .WriteDataW(unused_data_w));
    tl_interconnect fabric (.*);
    instr_rom rom (.address(rom_req.a.address), .data(rom_data), .mapped);
    logic [7:0] enables;
    assign enables = ram_req.a_valid && ram_rsp.a_ready && ram_req.a.opcode != Get ? ram_req.a.mask : 0;
    data_ram64 ram (.clk, .address(ram_req.a.address), .write_data(ram_req.a.data),
                    .write_mask(enables), .data(ram_data));
    tb_tl_delay imem (.clk, .reset, .delay_cycles, .req(rom_req), .rsp(rom_rsp), .data(rom_data), .mapped);
    tb_tl_delay dmem (.clk, .reset, .delay_cycles, .req(ram_req), .rsp(ram_rsp), .data(ram_data), .mapped(1'b1));

    typedef struct packed {
        logic [63:0] pc;
        logic write;
        logic [4:0] rd;
        logic [63:0] value;
    } retired_t;
    retired_t reference [512];
    a_t transactions [32];
    int expected_wb, expected_tx;
    task automatic replay(input int latency);
        int visits, wb, tx;
        retired_t entry;
        reset = 1;
        delay_cycles = latency;
        visits = 0;
        wb = 0;
        tx = 0;
        repeat (3) @(negedge clk);
        reset = 0;
        repeat (10000) begin
            @(negedge clk);
            if (fault_valid)
                $fatal(1, "Unexpected fault at PC %h cause %h tval %h", fault_pc, fault_cause, fault_tval);
            if (d_req.a_valid && d_rsp.a_ready) begin
                assert (tx < 32);
                if (latency == 0) transactions[tx] = d_req.a;
                else begin
                    assert (d_req.a.address == transactions[tx].address &&
                            d_req.a.opcode == transactions[tx].opcode &&
                            d_req.a.size == transactions[tx].size);
                    if (d_req.a.opcode != Get) assert (d_req.a.data == transactions[tx].data);
                end
                tx++;
            end
            if (cpu.dp.validW) begin
                assert (wb < 512);
                entry = '{pc, cpu.dp.write_gpr, cpu.dp.RdW.index, cpu.dp.write_gpr ? result : 64'b0};
                if (latency == 0) reference[wb] = entry;
                else if (entry !== reference[wb])
                    $fatal(1, "Delay %0d WB %0d mismatch at PC %h", latency, wb, pc);
                wb++;
                if (pc == 'h138) visits++;
                if (visits == 2) begin
                    if (latency == 0) begin
                        expected_wb = wb;
                        expected_tx = tx;
                    end
                    assert (wb == expected_wb && tx == expected_tx && tx > 0);
                    $display("PASS delay %0d: %0d retired, %0d data operations", latency, wb, tx);
                    return;
                end
            end
        end
        $fatal(1, "CPU timeout for delay %0d", latency);
    endtask
    initial begin
        replay(0);
        replay(1);
        replay(2);
        replay(5);
        replay(-1);
        repeat (5) replay(-2);
        reset = 1;
        done = 1;
    end
endmodule
