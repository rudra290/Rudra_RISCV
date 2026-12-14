// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module hazards_unit import cpu_pkg::*; (
    input reg_tag_t Rs1D, Rs2D, Rs3D, Rs1E, Rs2E, Rs3E, RdE,
    input logic PCSrc, memory_ready, muldiv_wait, fp_wait,
    input logic [1:0] ResultSrcE,
    input reg_tag_t RdM,
    input logic RegWriteM,
    input reg_tag_t RdW,
    input logic RegWriteW,
    output logic StallF, StallD, FlushD, FlushE,
    output logic [1:0] ForwardAE, ForwardBE, ForwardCE
);
    // Prefer the younger writer when both stages target the same register.
    function automatic logic [1:0] forward_select(input reg_tag_t rs);
        if (rs != 0 && rs == RdM && RegWriteM) return 2'b10;
        if (rs != 0 && rs == RdW && RegWriteW) return 2'b01;
        return 2'b00;
    endfunction

    assign ForwardAE = forward_select(Rs1E);
    assign ForwardBE = forward_select(Rs2E);
    assign ForwardCE = forward_select(Rs3E);
    // A load in execute needs one bubble before writeback can forward its data.
    logic lwStall;
    assign lwStall = (ResultSrcE == 2'b01) & (RdE != 0) &
                     ((Rs1D == RdE) | (Rs2D == RdE) | (Rs3D == RdE));
    assign StallF = !memory_ready || lwStall || muldiv_wait || fp_wait;
    assign StallD = !memory_ready || lwStall || muldiv_wait || fp_wait;
    assign FlushD = PCSrc;
    assign FlushE = (lwStall && memory_ready && !fp_wait) || PCSrc;
endmodule
