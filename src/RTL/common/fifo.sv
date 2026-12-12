// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
// Single-clock FIFO with a registered head (one cycle from push to visibility).
// A synchronous flush discards all entries and overrides both handshakes.
module fifo #(
    parameter type T = logic [31:0],
    parameter int unsigned DEPTH = 1
) (
    input logic clk, flush,
    input logic in_valid,
    output logic in_ready,
    input T in_data,
    input logic out_ready,
    output logic out_valid,
    output T out_data
);
    if (DEPTH == 0) begin : invalid_depth
        $error("fifo DEPTH must be at least one");
    end else if (DEPTH == 1) begin : single_entry
        // The pipeline starts with a bubble before its first clock.
        /* verilator lint_off PROCASSINIT */
        logic valid = 1'b0;
        T head = '0;
        /* verilator lint_on PROCASSINIT */
        assign in_ready = !valid || out_ready;
        assign out_valid = valid;
        assign out_data = head;

        always_ff @(posedge clk) begin
            if (flush) begin
                valid <= 1'b0;
                head <= '0;
            end else if (in_valid && in_ready) begin
                valid <= 1'b1;
                head <= in_data;
            end else if (out_ready) begin
                valid <= 1'b0;
                head <= '0;
            end
        end
    end else begin : ring
        typedef logic [$clog2(DEPTH)-1:0] index_t;
        typedef logic [$clog2(DEPTH+1)-1:0] count_t;
        T entries [DEPTH];
        /* verilator lint_off PROCASSINIT */
        index_t rd = '0, wr = '0;
        count_t count = '0;
        /* verilator lint_on PROCASSINIT */
        logic push, pop;

        function automatic index_t advance(index_t index);
            return index == index_t'(DEPTH-1) ? '0 : index + 1'b1;
        endfunction

        assign out_valid = count != '0;
        assign out_data = out_valid ? entries[rd] : '0;
        assign in_ready = count != count_t'(DEPTH) || out_ready;
        assign push = in_valid && in_ready;
        assign pop = out_valid && out_ready;

        always_ff @(posedge clk) begin
            if (flush) begin
                rd <= '0;
                wr <= '0;
                count <= '0;
            end else begin
                if (push) begin
                    entries[wr] <= in_data;
                    wr <= advance(wr);
                end
                if (pop) rd <= advance(rd);
                if (push && !pop) count <= count + 1'b1;
                else if (pop && !push) count <= count - 1'b1;
            end
        end
    end
endmodule
