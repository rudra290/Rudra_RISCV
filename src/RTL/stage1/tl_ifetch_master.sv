// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
// Each 64-bit read reserves its own slot. Allocate IDs in stream order and
// let D fill them in any order. Only the head is visible to the aligner.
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
    logic [63:0] request_pc, words [4];
    logic [3:0] pending, stale, filled, errors;
    logic [1:0] head, tail, response_id;
    logic send, receive_word;

    assign i_req.a_valid = !reset && !pending[tail] && !filled[tail];
    assign i_req.a = '{opcode: Get, source: {1'b0, tail}, size: 3, mask: '1,
                       address: request_pc, default: '0};
    assign i_req.d_ready = !reset;
    assign send = i_req.a_valid && i_rsp.a_ready;
    assign receive_word = i_req.d_ready && i_rsp.d_valid;
    assign response_id = i_rsp.d.source[1:0];
    assign word_valid = filled[head];
    assign word_data = words[head];
    assign word_fault = errors[head];

    always_ff @(posedge clk) begin
        if (reset) begin
            request_pc <= RESET_PC & ~64'd7;
            head <= 0;
            tail <= 0;
            pending <= 0;
            stale <= 0;
            filled <= 0;
        end else begin
            if (send) begin
                pending[tail] <= 1;
                tail <= tail + 1'b1;
                request_pc <= request_pc + 8;
            end
            if (consume) begin
`ifndef SYNTHESIS
                assert (word_valid);
`endif
                filled[head] <= 0;
                head <= head + 1'b1;
            end
            if (receive_word) begin
`ifndef SYNTHESIS
                assert (!i_rsp.d.source[2] && i_rsp.d.opcode == AccessAckData && i_rsp.d.size == 3);
                assert (pending[response_id] || (send && response_id == tail));
`endif
                pending[response_id] <= 0;
                stale[response_id] <= 0;
                filled[response_id] <= !stale[response_id];
                words[response_id] <= i_rsp.d.data;
                errors[response_id] <= i_rsp.d.denied || i_rsp.d.corrupt;
            end
            // Include an A handshake coincident with a redirect. Stale IDs
            // remain reserved across any number of subsequent redirects.
            if (restart) begin
                request_pc <= target & ~64'd7;
                head <= tail + 2'(send);
                filled <= 0;
                stale <= (pending | (4'(send) << tail)) & ~(4'(receive_word) << response_id);
            end
        end
    end
endmodule
