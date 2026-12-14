// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module memory_stage import cpu_pkg::*; (
    input logic clk, reset, issueM,
    output logic memory_ready, validM,
    input memory_t memory_data,
    output tl_pkg::tl_h2d_t d_req,
    input tl_pkg::tl_d2h_t d_rsp,
    output memory_fault_t memory_fault,
    output logic fp_load_commit, RegWriteM,
    output reg_tag_t RdM,
    output xword_t store_monitor, mem_forward,
    output writeback_t writeback_data
);
    memory_t m;
    logic slot_ready, occupied, access, complete, failed;
    xword_t load_data;
    fifo #(.T(memory_t)) execute_memory (
        .clk, .flush(reset), .in_valid(issueM), .in_ready(slot_ready), .in_data(memory_data),
        .out_ready(!access || complete), .out_valid(occupied), .out_data(m));

    assign access = occupied && (m.mem_write || m.wb.result_src == 1);
    load_store_unit lsu (
        .clk, .reset, .active(access), .store(m.mem_write), .funct3(m.funct3),
        .address(m.wb.alu), .store_data(m.wb.store_data),
        .d_req, .d_rsp, .complete, .failed, .load_data);

    assign memory_fault = '{valid: failed, store: m.mem_write, pc: m.wb.pc, address: m.wb.alu};
    // Commit FP dirty state only on success. Give that CSR update its own
    // cycle, so a younger CSR read or trap sees the new state.
    assign fp_load_commit = complete && !failed && m.wb.fp_write;
    assign memory_ready = slot_ready && !failed && !fp_load_commit;
    assign validM = occupied && (!access || complete) && !failed;
    assign store_monitor = m.wb.store_data;
    assign RdM = {m.wb.fp_write, m.wb.rd};
    assign RegWriteM = validM && !access && (m.wb.reg_write || m.wb.fp_write);
    assign mem_forward = m.wb.result_src[1] ? m.wb.link_or_upper : m.wb.alu;
    assign writeback_data = '{wb: m.wb, load_data:
        (m.wb.fp_write && m.funct3 == 2) ? box_s(load_data[31:0]) : load_data};
endmodule
