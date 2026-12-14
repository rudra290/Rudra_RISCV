// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_tl_memory (output bit done);
    import tl_pkg::*;
    bit clk, reset = 1;
    always #5 clk = !clk;
    tl_h2d_t req;
    tl_d2h_t rsp;
    logic [63:0] data;
    logic [7:0] write_mask;
    logic mapped = 1;
    tl_mem_slave slave (.*);
    data_ram64 ram (.address(req.a.address), .write_data(req.a.data), .*);

    task automatic transfer(a_opcode_t op, logic [7:0] mask, logic [63:0] value,
                            logic [63:0] expected, bit denied = 0);
        d_t held;
        req.a = '{opcode: op, source: DATA_ID, size: 3, mask: mask, data: value, default: '0};
        req.a_valid = 1;
        #1;
        assert (rsp.a_ready && write_mask == (denied || op == Get ? 0 : mask));
        @(negedge clk);
        req.a_valid = 0;
        assert (rsp.d_valid && rsp.d == reply(req.a, expected, denied));
        held = rsp.d;
        repeat (3) begin
            @(negedge clk);
            assert (rsp.d_valid && rsp.d == held && !rsp.a_ready && write_mask == 0);
        end
        req.d_ready = 1;
        @(negedge clk);
        req.d_ready = 0;
        assert (!rsp.d_valid);
    endtask

    initial begin
        req = '0;
        @(negedge clk);
        reset = 0;
        transfer(PutFullData, '1, 64'h1122334455667788, 0);
        transfer(PutPartialData, 8'h81, '1, 0);
        transfer(PutFullData, 8'h01, 0, 0, 1);
        transfer(Get, '1, 0, 64'hff223344556677ff);
        mapped = 0;
        transfer(Get, '1, 0, 0, 1);
        $display("PASS TL memory masks, denied requests and D stalls");
        done = 1;
    end
endmodule
