// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
// Two masters, two targets. The memory adapters deny addresses outside
// their windows. Each A and D output arbitrates independently.
module tl_interconnect import tl_pkg::*; #(
    parameter bit UNIFIED = 0
) (
    input logic clk, reset,
    input tl_h2d_t i_req, d_req,
    output tl_d2h_t i_rsp, d_rsp,
    output tl_h2d_t rom_req, ram_req,
    input tl_d2h_t rom_rsp, ram_rsp
);
    logic i_ram, d_ram;
    assign i_ram = UNIFIED && i_req.a.address >= cpu_pkg::rom_limit(UNIFIED);
    assign d_ram = !UNIFIED || d_req.a.address >= cpu_pkg::rom_limit(UNIFIED);

    logic rom_turn, ram_turn, i_turn, d_turn;
    logic rom_d, ram_d, i_from_ram, d_from_ram;
    assign rom_d = d_req.a_valid && !d_ram && (rom_turn || !i_req.a_valid || i_ram);
    assign ram_d = d_req.a_valid && d_ram && (ram_turn || !i_req.a_valid || !i_ram);
    assign rom_req.a_valid = (i_req.a_valid && !i_ram) || (d_req.a_valid && !d_ram);
    assign ram_req.a_valid = (i_req.a_valid && i_ram) || (d_req.a_valid && d_ram);
    assign rom_req.a = rom_d ? d_req.a : i_req.a;
    assign ram_req.a = ram_d ? d_req.a : i_req.a;
    assign i_rsp.a_ready = i_ram ? ram_rsp.a_ready && !ram_d : rom_rsp.a_ready && !rom_d;
    assign d_rsp.a_ready = d_ram ? ram_rsp.a_ready && ram_d : rom_rsp.a_ready && rom_d;

    logic rom_i_valid, rom_d_valid, ram_i_valid, ram_d_valid;
    assign rom_i_valid = rom_rsp.d_valid && !rom_rsp.d.source[2];
    assign rom_d_valid = rom_rsp.d_valid && rom_rsp.d.source[2];
    assign ram_i_valid = ram_rsp.d_valid && !ram_rsp.d.source[2];
    assign ram_d_valid = ram_rsp.d_valid && ram_rsp.d.source[2];
    assign i_from_ram = ram_i_valid && (i_turn || !rom_i_valid);
    assign d_from_ram = ram_d_valid && (d_turn || !rom_d_valid);
    assign i_rsp.d_valid = rom_i_valid || ram_i_valid;
    assign d_rsp.d_valid = rom_d_valid || ram_d_valid;
    assign i_rsp.d = i_from_ram ? ram_rsp.d : rom_rsp.d;
    assign d_rsp.d = d_from_ram ? ram_rsp.d : rom_rsp.d;
    assign rom_req.d_ready = rom_rsp.d.source[2] ? d_req.d_ready && !d_from_ram :
                                                   i_req.d_ready && !i_from_ram;
    assign ram_req.d_ready = ram_rsp.d.source[2] ? d_req.d_ready && d_from_ram :
                                                   i_req.d_ready && i_from_ram;

    always_ff @(posedge clk) begin
        if (reset) begin
            {rom_turn, ram_turn, i_turn, d_turn} <= '0;
        end else begin
            if (rom_req.a_valid && rom_rsp.a_ready) rom_turn <= !rom_d;
            if (ram_req.a_valid && ram_rsp.a_ready) ram_turn <= !ram_d;
            if (i_rsp.d_valid && i_req.d_ready) i_turn <= !i_from_ram;
            if (d_rsp.d_valid && d_req.d_ready) d_turn <= !d_from_ram;
        end
    end
endmodule
