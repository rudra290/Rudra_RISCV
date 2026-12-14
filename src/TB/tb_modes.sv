// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
module tb_modes;
    bit privilege_cases_done;
    tb #(.MODES_ONLY(1)) suite (.privilege_cases_done);

    initial begin
        wait (privilege_cases_done);
        // Replay identical exceptions and interrupts with both vector modes.
        suite.priv.run_transitions(0);
        suite.priv.run_transitions(1);
        suite.finish_suite(1, "5 privileged cases and 22 ordered M/S/U traps in each of Direct and Vectored modes passed");
    end
endmodule
