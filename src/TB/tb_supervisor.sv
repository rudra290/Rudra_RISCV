// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

module tb_supervisor;
    task automatic run;
        tb.priv.run_case('h13c, "sret", 32'h10200073, tb.priv.SRET,
                         64'h22, tb.priv.INITIAL_MEMORY);
        tb.priv.check_fence('h150, "sfence.vma", 32'h12b50073);
    endtask
endmodule
