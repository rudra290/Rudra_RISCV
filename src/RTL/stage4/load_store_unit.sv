// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
// The M register owns the request until D completes. After A fires, inhibit
// new requests even if the same store remains at the head for many cycles.
module load_store_unit import cpu_pkg::*; import tl_pkg::*; (
    input logic clk, reset, active, store,
    input funct3_t funct3,
    input xword_t address, store_data,
    output tl_h2d_t d_req,
    input tl_d2h_t d_rsp,
    output logic complete, failed,
    output xword_t load_data
);
    logic pending, send;
    logic [5:0] shift;
    xword_t shifted;
    assign shift = {address[2:0], 3'b0};
    assign d_req.a_valid = active && !pending && !reset;
    assign d_req.a = '{opcode: store ? PutFullData : Get, size: funct3[1:0], source: DATA_ID,
                       address: address, mask: lanes(funct3[1:0], address[2:0]),
                       data: store_data << shift, default: '0};
    assign d_req.d_ready = !reset;
    assign send = d_req.a_valid && d_rsp.a_ready;
    assign complete = d_req.d_ready && d_rsp.d_valid;
    assign failed = complete && (d_rsp.d.denied || d_rsp.d.corrupt);

    always_ff @(posedge clk) begin
        if (reset) pending <= 0;
        else begin
            pending <= (pending || send) && !complete;
`ifndef SYNTHESIS
            if (send) assert (aligned(funct3[1:0], address[2:0]));
            if (complete) begin
                assert (active && (pending || send) && d_rsp.d.source == DATA_ID);
                assert (d_rsp.d.opcode == (store ? AccessAck : AccessAckData));
                assert (d_rsp.d.size == funct3[1:0]);
            end
`endif
        end
    end

    assign shifted = d_rsp.d.data >> shift;
    always_comb begin
        case (funct3)
            0: load_data = XLEN'($signed(shifted[7:0]));
            1: load_data = XLEN'($signed(shifted[15:0]));
            2: load_data = XLEN'($signed(shifted[31:0]));
            4: load_data = XLEN'(shifted[7:0]);
            5: load_data = XLEN'(shifted[15:0]);
            6: load_data = XLEN'(shifted[31:0]);
            default: load_data = shifted;
        endcase
    end
endmodule
