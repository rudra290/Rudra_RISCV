// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

module tb_smctr;
    task automatic run;
        tb.priv.run_case('h14c, "sctrclr", 32'h10400073, tb.priv.CTR,
                         64'h0, tb.priv.INITIAL_MEMORY);
    endtask
endmodule
