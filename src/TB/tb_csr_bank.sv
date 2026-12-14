// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_csr_bank import cpu_pkg::*; (input logic clk, output bit done, output int checked, failures);
    localparam xword_t HART = 64'hfeed_beef_7654_3210;
    logic reset, accept, write_intent, illegal;
    logic [11:0] addr;
    privilege_mode_t privilege;
    xword_t operand, old_value;
    privilege_mode_t unused_target_mode;
    supervisor_traps_t unused_supervisor_traps;
    xword_t unused_target_pc;
    logic unused_irq_pending, unused_fp_enabled;
    funct3_t unused_frm;
    logic [3:0] unused_irq_code;
    csr_unit #(.HART_ID(HART)) bank (.irq('0), .irq_pending(unused_irq_pending), .irq_code(unused_irq_code), .clk, .reset, .accept, .privilege, .addr,
        .fp_enabled(unused_fp_enabled), .fp_write(1'b0), .fp_flags('0), .frm(unused_frm),
        .mode_action(MODE_KEEP), .trap_pc('0), .trap_value('0), .trap_cause('0),
        .target_mode(unused_target_mode), .target_pc(unused_target_pc), .supervisor_traps(unused_supervisor_traps),
        .op(CSR_WRITE), .read_intent(1'b1), .write_intent, .operand, .old_value, .illegal);

    // Independent numeric addresses, writable masks and fixed readback bits.
    typedef struct packed {logic [11:0] addr; xword_t mask, fixed_bits;} row_t;
    localparam row_t MAP[25] = '{
        '{12'h100, 'h6122, 64'd2 << 32}, '{12'h104, 'h222, 0}, '{12'h105, ~64'd2, 0},
        '{12'h106, 0, 0}, '{12'h10a, 0, 0},
        '{12'h140, '1, 0}, '{12'h141, ~64'd1, 0}, '{12'h142, '1, 0},
        '{12'h143, '1, 0}, '{12'h144, 2, 0}, '{12'h180, 0, 0},
        '{12'h300, 'h7079aa, 64'd10 << 32}, '{12'h301, 0, 0}, '{12'h302, 'h3ff, 0},
        '{12'h303, 'h222, 0}, '{12'h304, 'haaa, 0}, '{12'h305, ~64'd2, 0},
        '{12'h306, 0, 0}, '{12'h30a, 0, 0},
        '{12'h340, '1, 0}, '{12'h341, ~64'd1, 0}, '{12'h342, '1, 0},
        '{12'h343, '1, 0}, '{12'h344, 'h222, 0}, '{12'hf14, 0, HART}
    };
    localparam xword_t PATTERNS[3] = '{'1, '0, 64'haaaa_aaaa_aaaa_aaaa};

    task automatic check(input logic ok, input string what);
        checked++;
        if (ok !== 1'b1) begin
            failures++;
            $display("FAIL bank %s addr=%h mode=%d operand=%h read=%h", what, addr, privilege, operand, old_value);
        end
    endtask

    task automatic clear_bank;
        reset = 1;
        accept = 0;
        privilege = PRIV_M;
        write_intent = 0;
        @(posedge clk);
        @(negedge clk);
        reset = 0;
    endtask

    task automatic write_value(input logic [11:0] address, input xword_t value);
        addr = address;
        operand = value;
        accept = 1;
        write_intent = 1;
        @(negedge clk);
        accept = 0;
        write_intent = 0;
    endtask

    task automatic expect_value(input logic [11:0] address, input xword_t value);
        addr = address;
        #1;
        check(!illegal && old_value === value, $sformatf("expected %h", value));
    endtask

    task automatic sweep(input row_t row, input privilege_mode_t mode);
        xword_t expected, next_value;
        bit allowed, writable;
        clear_bank();
        if (row.addr inside {12'h104, 12'h144}) write_value(12'h303, '1);
        expected = row.fixed_bits;
        expect_value(row.addr, expected);
        allowed = mode >= row.addr[9:8] && mode != 2;
        writable = allowed && row.addr != 12'hf14;
        foreach (PATTERNS[i]) begin
            privilege = mode;
            #1;
            check(illegal == !allowed, "read permission");
            operand = PATTERNS[i];
            write_intent = 1;
            accept = 1;
            #1;
            check(illegal == !writable, "write permission");
            @(negedge clk);
            accept = 0;
            write_intent = 0;
            privilege = PRIV_M;
            next_value = (operand & row.mask) | row.fixed_bits;
            if (row.addr inside {12'h105, 12'h305} && operand[1]) next_value[1:0] = 0;
            if (row.addr == 12'h300 && operand[12:11] == 2) next_value[12:11] = expected[12:11];
            if (row.addr inside {12'h100, 12'h300}) next_value[63] = next_value[14:13] == 2'b11;
            // Only zero among the sweep patterns is a supported cause.
            if (writable && (!(row.addr inside {12'h142,12'h342}) || operand == 0))
                expected = next_value;
            expect_value(row.addr, expected);
        end
    endtask

    initial begin
        for (int m = 0; m < 4; m++) begin
            foreach (MAP[i]) sweep(MAP[i], privilege_mode_t'(m));
            for (int a = 0; a < 4; a++) begin
                addr = 12'h055 + (12'(a) << 8);
                privilege = privilege_mode_t'(m);
                #1;
                check(illegal, "unknown read");
                write_intent = 1;
                #1;
                check(illegal, "unknown write");
                write_intent = 0;
            end
        end
        clear_bank();
        write_value(12'h300, '1);
        expect_value(12'h100, 64'h8000_0002_0000_6122);
        write_value(12'h100, 0);
        expect_value(12'h300, 64'ha_0070_1888);
        write_value(12'h300, 'h1002); // Reserved MPP preserves previous MPP.
        expect_value(12'h300, 64'ha_0000_1802);
        expect_value(12'h100, 64'h2_0000_0002);

        write_value(12'h305, 64'h1_0000_00fd);
        write_value(12'h105, 64'h2_0000_003d);
        expect_value(12'h305, 64'h1_0000_00fd);
        expect_value(12'h105, 64'h2_0000_003d);

        write_value(12'h304, 'haaa);
        write_value(12'h344, 2);
        write_value(12'h104, 0);
        write_value(12'h144, 0);
        expect_value(12'h144, 0);
        write_value(12'h303, 2);
        expect_value(12'h104, 2);
        expect_value(12'h144, 2);
        write_value(12'h104, 0);
        write_value(12'h144, 0);
        expect_value(12'h304, 64'haa8);
        expect_value(12'h344, 0);

        for (int i = 0; i < 64; i++) begin
            xword_t cause;
            cause = {i[5], 58'd0, i[4:0]};
            write_value(12'h142, cause);
            expect_value(12'h142, cause);
        end
        write_value(12'h142, 32);
        expect_value(12'h142, 64'h8000_0000_0000_001f);
        for (int code = 0; code < 12; code++) begin
            if (code inside {0,2,3,4,6,8,9,11}) begin
                write_value(12'h342, 64'(code));
                expect_value(12'h342, 64'(code));
            end
            if (code inside {1,3,5,7,9,11}) begin
                write_value(12'h342, (64'd1 << 63) | 64'(code));
                expect_value(12'h342, (64'd1 << 63) | 64'(code));
            end
        end
        write_value(12'h342, 1);
        expect_value(12'h342, 64'h8000_0000_0000_000b);
        write_value(12'h180, 64'h8000_0000_0000_0123);
        expect_value(12'h180, 0);

        clear_bank();
        write_value(12'h300, 64'h7 << 20); // TSR, TW, TVM
        #1;
        check(unused_supervisor_traps === 3'b000, "M bypasses TSR/TW/TVM");
        expect_value(12'h180, 0);
        privilege = PRIV_S;
        #1;
        check(unused_supervisor_traps === 3'b111, "S exposes TSR/TW/TVM");
        addr = 12'h180;
        write_intent = 0;
        #1;
        check(illegal, "TVM blocks satp read in S");
        write_intent = 1;
        #1;
        check(illegal, "TVM blocks satp write in S");
        expect_value(12'h106, 0);
        expect_value(12'h10a, 0);
        privilege = PRIV_U;
        #1;
        check(unused_supervisor_traps === 3'b000, "U clears supervisor_traps");

        check(checked == 1132, "completed all bank cases");
        done = 1;
    end
endmodule
