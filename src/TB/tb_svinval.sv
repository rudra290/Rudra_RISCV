// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

module tb_svinval;
    task automatic run;
        tb.priv.check_fence('h15c, "sinval.vma", 32'h16b50073);
        tb.priv.check_fence('h160, "sfence.w.inval", 32'h18000073);
        tb.priv.check_fence('h164, "sfence.inval.ir", 32'h18100073);
        tb.priv.check_fence('h168, "hinval.vvma", 32'h26b50073);
        tb.priv.check_fence('h16c, "hinval.gvma", 32'h66b50073);
    endtask
endmodule
