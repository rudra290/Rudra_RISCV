// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
// Sequential, aligned 8-byte reads. A redirect cannot cancel an accepted
// request, so drain its response before reusing the source.
module tl_ifetch_master import tl_pkg::*; #(
    parameter logic [63:0] RESET_PC = 0
) (
    input logic clk, reset, restart,
    input logic [63:0] target,
    output tl_h2d_t i_req,
    input tl_d2h_t i_rsp,
    output logic word_valid, word_fault,
    output logic [63:0] word_data,
    input logic consume
);
    logic [63:0] request_pc;
    logic pending, stale, send, receive_word;
    assign i_req.a_valid = !reset && !pending && !word_valid;
    assign i_req.a = '{opcode: Get, size: 3, mask: '1, address: request_pc, default: '0};
    assign i_req.d_ready = !reset;
    assign send = i_req.a_valid && i_rsp.a_ready;
    assign receive_word = i_req.d_ready && i_rsp.d_valid;
    always_ff @(posedge clk) begin
        if (reset) begin
            request_pc <= RESET_PC & ~64'd7;
            pending <= 0;
            stale <= 0;
            word_valid <= 0;
        end else begin
            pending <= (pending || send) && !receive_word;
            if (send) request_pc <= request_pc + 8;
            if (consume) word_valid <= 0;
            if (receive_word) begin
                assert ((pending || send) && i_rsp.d.source == 0 && i_rsp.d.opcode == AccessAckData);
                stale <= 0;
                word_valid <= !stale;
                word_data <= i_rsp.d.data;
                word_fault <= i_rsp.d.denied || i_rsp.d.corrupt;
            end
            if (restart) begin
                request_pc <= target & ~64'd7;
                word_valid <= 0;
                stale <= (pending || send) && !receive_word;
            end
        end
    end
endmodule
