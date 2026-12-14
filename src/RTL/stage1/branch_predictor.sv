// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

// Fetch-stage branch predictor combining a PC-indexed BTB and 2-bit BHT.
// Indexing starts at PC[1] to avoid aliasing consecutive RV64C instructions.
module branch_predictor import cpu_pkg::*; #(
    parameter bit ENABLE_BPU = 1'b1,
    parameter int unsigned BTB_ENTRIES = 16,
    parameter int unsigned BHT_ENTRIES = 64
) (
    input logic clk, reset,
    input xword_t pc,
    output bpu_pred_t pred,
    input bpu_update_t update
);
    if (!ENABLE_BPU) begin : disabled
        /* verilator lint_off UNUSEDSIGNAL */
        logic unused_inputs;
        assign unused_inputs = &{1'b0, clk, reset, pc, update};
        /* verilator lint_on UNUSEDSIGNAL */
        assign pred = '0;
    end else begin : enabled
        localparam int BTB_IDX_BITS = $clog2(BTB_ENTRIES);
        localparam int BHT_IDX_BITS = $clog2(BHT_ENTRIES);
        localparam int TAG_BITS = XLEN - BTB_IDX_BITS - 1;

        typedef struct packed {
            logic valid;
            logic is_uncond;
            logic [TAG_BITS-1:0] tag;
            // Halfword-aligned instruction targets always clear bit 0.
            logic [XLEN-2:0] target;
        } btb_entry_t;

        btb_entry_t btb [BTB_ENTRIES];
        logic [1:0] bht [BHT_ENTRIES];

        logic [BTB_IDX_BITS-1:0] rd_btb_idx, wr_btb_idx;
        logic [BHT_IDX_BITS-1:0] rd_bht_idx, wr_bht_idx;
        logic [TAG_BITS-1:0] rd_tag, wr_tag;
        logic btb_hit;

        /* verilator lint_off UNUSEDSIGNAL */
        xword_t unused_pc_low, unused_upd_pc_low, unused_upd_target_low;
        assign unused_pc_low = pc;
        assign unused_upd_pc_low = update.pc;
        assign unused_upd_target_low = update.target;
        /* verilator lint_on UNUSEDSIGNAL */

        assign rd_btb_idx = pc[BTB_IDX_BITS:1];
        assign rd_tag     = pc[XLEN-1 : BTB_IDX_BITS+1];
        assign rd_bht_idx = pc[BHT_IDX_BITS:1];

        assign wr_btb_idx = update.pc[BTB_IDX_BITS:1];
        assign wr_tag     = update.pc[XLEN-1 : BTB_IDX_BITS+1];
        assign wr_bht_idx = update.pc[BHT_IDX_BITS:1];

        assign btb_hit = btb[rd_btb_idx].valid && (btb[rd_btb_idx].tag == rd_tag);
        assign pred.pred_taken = btb_hit && (btb[rd_btb_idx].is_uncond || bht[rd_bht_idx][1]);
        assign pred.pred_target = {btb[rd_btb_idx].target, 1'b0};

        always_ff @(posedge clk) begin
            if (reset) begin
                for (int i = 0; i < BTB_ENTRIES; i++) btb[i] <= '0;
                for (int i = 0; i < BHT_ENTRIES; i++) bht[i] <= 2'b01;
            end else if (update.valid) begin
                if (!update.is_ctrl) begin
                    // Invalidate false BTB hits from non-control instructions.
                    if (btb[wr_btb_idx].valid && (btb[wr_btb_idx].tag == wr_tag))
                        btb[wr_btb_idx].valid <= 1'b0;
                end else begin
                    if (update.taken) begin
                        btb[wr_btb_idx] <= '{
                            valid: 1'b1,
                            is_uncond: update.is_uncond,
                            tag: wr_tag,
                            target: update.target[XLEN-1:1]
                        };
                    end
                    if (update.is_branch) begin
                        if (update.taken) begin
                            if (bht[wr_bht_idx] != 2'b11)
                                bht[wr_bht_idx] <= bht[wr_bht_idx] + 2'd1;
                        end else begin
                            if (bht[wr_bht_idx] != 2'b00)
                                bht[wr_bht_idx] <= bht[wr_bht_idx] - 2'd1;
                        end
                    end
                end
            end
        end
    end
endmodule
