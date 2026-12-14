// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
package tl_pkg;
    // Single-beat TL-UL link. Source bit 2 identifies the data master.
    typedef enum logic [2:0] {PutFullData = 0, PutPartialData = 1, Get = 4} a_opcode_t;
    typedef enum logic [2:0] {AccessAck = 0, AccessAckData = 1} d_opcode_t;
    typedef logic [2:0] source_t;
    localparam source_t DATA_ID = 3'b100;

    typedef struct packed {
        a_opcode_t opcode;
        logic [2:0] param;
        logic [1:0] size;
        source_t source;
        logic [63:0] address;
        logic [7:0] mask;
        logic [63:0] data;
        logic corrupt;
    } a_t;

    typedef struct packed {
        d_opcode_t opcode;
        logic [1:0] param, size;
        source_t source;
        logic sink, denied;
        logic [63:0] data;
        logic corrupt;
    } d_t;

    typedef struct packed {
        logic a_valid;
        a_t a;
        logic d_ready;
    } tl_h2d_t;

    typedef struct packed {
        logic a_ready, d_valid;
        d_t d;
    } tl_d2h_t;

    function automatic logic [7:0] lanes(input logic [1:0] size, input logic [2:0] offset);
        case (size)
            0: return 8'h01 << offset;
            1: return 8'h03 << offset;
            2: return 8'h0f << offset;
            default: return 8'hff;
        endcase
    endfunction

    function automatic logic aligned(input logic [1:0] size, input logic [2:0] offset);
        return (offset & ((3'b001 << size) - 3'd1)) == 0;
    endfunction

    function automatic d_t reply(input a_t unused_request, input logic [63:0] data, input logic denied);
        return '{opcode: unused_request.opcode == Get ? AccessAckData : AccessAck,
                 size: unused_request.size, source: unused_request.source, data: data,
                 denied: denied, corrupt: denied && unused_request.opcode == Get, default: '0};
    endfunction
endpackage
