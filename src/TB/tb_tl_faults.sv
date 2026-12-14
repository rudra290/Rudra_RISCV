// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_tl_faults (output bit done);
    import tl_pkg::*;
    bit clk, reset = 1, fault_valid, deny_i, corrupt_d;
    always #5 clk = !clk;
    logic [63:0] fault_pc, fault_cause, fault_tval, program_word;
    tl_h2d_t i_req, d_req;
    tl_d2h_t i_rsp, d_rsp, response;
    logic [63:0] unused_store_monitor, unused_result, unused_pc_w, unused_alu_w, unused_data_w;
    logic [7:0] unused_write_mask_rom, unused_write_mask_ram;
    riscv_cpu cpu (.clk, .reset, .irq('0), .i_req, .i_rsp, .d_req, .d_rsp,
        .fault_valid, .fault_pc, .fault_cause, .fault_tval,
        .store_monitor(unused_store_monitor), .Result(unused_result), .PCW(unused_pc_w),
        .ALUResultW(unused_alu_w), .WriteDataW(unused_data_w));
    tl_mem_slave #(.READ_ONLY(1)) rom (
        .clk, .reset, .req(i_req), .rsp(i_rsp), .mapped(!deny_i && i_req.a.address == 0),
        .data(program_word), .write_mask(unused_write_mask_rom));
    tl_mem_slave #(.LATENCY(5)) ram (
        .clk, .reset, .req(d_req), .rsp(response), .mapped(corrupt_d),
        .data('1), .write_mask(unused_write_mask_ram));
    always_comb begin
        d_rsp = response;
        if (corrupt_d) d_rsp.d.corrupt = 1;
    end

    task automatic check_fault(input logic [63:0] code, pc, cause, tval,
                               input bit deny_first = 0, corrupt = 0);
        int requests;
        reset = 1;
        program_word = code;
        deny_i = deny_first;
        corrupt_d = corrupt;
        requests = 0;
        repeat (2) @(negedge clk);
        reset = 0;
        repeat (50) begin
            @(negedge clk);
            if (d_req.a_valid && d_rsp.a_ready) requests++;
            assert ((!cpu.dp.write_gpr || cpu.dp.RdW.index == 0) && !cpu.dp.write_fpr);
            if (fault_valid) begin
                assert (fault_pc == pc && fault_cause == cause && fault_tval == tval);
                assert (cpu.dp.execute.csrs.mepc == pc && cpu.dp.execute.csrs.mtval == tval);
                assert (cpu.dp.execute.csrs.mscratch == 0);
                assert (requests == int'(cause == 5 || cause == 7));
                return;
            end
        end
        $fatal(1, "Missing trap for %h", code);
    endtask
    initial begin
        // The younger CSRRWI must not commit alongside a failed data access.
        check_fault(64'h3400d073_00803083, 0, 5, 8);
        check_fault(64'h3400d073_00803083, 0, 5, 8, 0, 1);
        check_fault(64'h3400d073_00003423, 0, 7, 8);
        check_fault(64'h3400d073_00103083, 0, 4, 1);
        check_fault(64'h3400d073_00003123, 0, 6, 2);
        check_fault(0, 0, 1, 0, 1);
        check_fault(64'h0093_0001_0001_0001, 6, 1, 8);
        reset = 1;
        $display("PASS precise fetch, split, misalignment, denied and corrupt traps");
        done = 1;
    end
endmodule
