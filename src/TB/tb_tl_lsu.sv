// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_tl_lsu (output bit done);
    import tl_pkg::*;
    bit clk, reset = 1, active, store;
    logic [2:0] funct3;
    logic [63:0] address, store_data, load_data;
    logic complete, failed;
    tl_h2d_t d_req;
    tl_d2h_t d_rsp;
    always #5 clk = !clk;
    load_store_unit dut (.*);

    initial begin
        d_rsp = '0;
        @(negedge clk);
        reset = 0;
        active = 1;
        store_data = -64'd1;
        for (int s = 0; s <= 3; s++) begin
            for (int i = 0; i < 8; i += 1 << s) begin
                address = 64'(i);
                funct3 = 3'(s);
                store = 1;
                repeat (3) begin
                    @(negedge clk);
                    assert (d_req.a_valid && !complete && d_req.a.address == address);
                    assert (d_req.a.mask == 8'(((1 << (1 << s))-1) << i));
                    assert (d_req.a.data == (store_data << (8*i)));
                end
                d_rsp.a_ready = 1;
                d_rsp.d = reply(d_req.a, 0, 0);
                @(negedge clk);
                repeat (5) begin
                    assert (!d_req.a_valid && !complete);
                    @(negedge clk);
                end
                d_rsp.d_valid = 1;
                #1;
                assert (d_req.d_ready && complete && !failed);
                @(negedge clk);
                // Same-cycle load response, including the top byte lane.
                store = 0;
                #1;
                d_rsp.d = reply(d_req.a, 64'h80 << (8*i + (8 << s)-8), 0);
                #1;
                assert (complete && load_data == (64'hffffffffffffff80 << ((8 << s)-8)));
                @(negedge clk);
                if (s < 3) begin
                    funct3[2] = 1;
                    #1;
                    assert (load_data == (64'h80 << ((8 << s)-8)));
                    @(negedge clk);
                end
                d_rsp = '0;
            end
        end
        $display("PASS LSU size, lane, extension, wait and same-cycle response checks");
        done = 1;
    end
endmodule
