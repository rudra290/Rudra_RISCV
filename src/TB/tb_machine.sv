// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

module tb_machine;
    task automatic run;
        tb.priv.run_case('h140, "mret", 32'h30200073, tb.priv.MRET,
                         64'h88, tb.priv.INITIAL_MEMORY);
        tb.priv.run_case('h148, "wfi", 32'h10500073, tb.priv.WFI,
                         64'h2, tb.priv.INITIAL_MEMORY);
    endtask
endmodule
