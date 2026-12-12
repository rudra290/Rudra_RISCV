// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

module tb_h;
    task automatic run;
        tb.priv.check_fence('h154, "hfence.vvma", 32'h22b50073);
        tb.priv.check_fence('h158, "hfence.gvma", 32'h62b50073);
        tb.priv.run_case('h170, "hlv.b", 32'h60054673, tb.priv.GUEST,
                         64'hffffffff_fffffffe, tb.priv.INITIAL_MEMORY);
        tb.priv.run_case('h174, "hlv.bu", 32'h60154673, tb.priv.GUEST,
                         64'h00000000_000000fe, tb.priv.INITIAL_MEMORY);
        tb.priv.run_case('h178, "hlv.h", 32'h64054673, tb.priv.GUEST,
                         64'hffffffff_ffff80fe, tb.priv.INITIAL_MEMORY);
        tb.priv.run_case('h17c, "hlv.hu", 32'h64154673, tb.priv.GUEST,
                         64'h00000000_000080fe, tb.priv.INITIAL_MEMORY);
        tb.priv.run_case('h180, "hlv.w", 32'h68054673, tb.priv.GUEST,
                         64'hffffffff_89ab80fe, tb.priv.INITIAL_MEMORY);
        tb.priv.run_case('h184, "hlv.wu", 32'h68154673, tb.priv.GUEST,
                         64'h00000000_89ab80fe, tb.priv.INITIAL_MEMORY);
        tb.priv.run_case('h188, "hlv.d", 32'h6c054673, tb.priv.GUEST,
                         64'h12345678_89ab80fe, tb.priv.INITIAL_MEMORY);
        tb.priv.run_case('h18c, "hlvx.hu", 32'h64354673, tb.priv.GUEST,
                         64'h00000000_000080fe, tb.priv.INITIAL_MEMORY);
        tb.priv.run_case('h190, "hlvx.wu", 32'h68354673, tb.priv.GUEST,
                         64'h00000000_89ab80fe, tb.priv.INITIAL_MEMORY);
        tb.priv.run_case('h194, "hsv.b", 32'h62c54073, tb.priv.GUEST,
                         tb.priv.STORE_DATA, 64'h12345678_89ab80aa);
        tb.priv.run_case('h198, "hsv.h", 32'h66c54073, tb.priv.GUEST,
                         tb.priv.STORE_DATA, 64'h12345678_89abffaa);
        tb.priv.run_case('h19c, "hsv.w", 32'h6ac54073, tb.priv.GUEST,
                         tb.priv.STORE_DATA, 64'h12345678_ffffffaa);
        tb.priv.run_case('h1a0, "hsv.d", 32'h6ec54073, tb.priv.GUEST,
                         tb.priv.STORE_DATA, 64'hffffffff_ffffffaa);
    endtask
endmodule
