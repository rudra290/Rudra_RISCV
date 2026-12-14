// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns

module tb_bpu;
    import cpu_pkg::*;

    bit clk;
    always #5 clk = ~clk;

    int checked = 0, failures = 0;
    task automatic check(input logic ok, input string what);
        checked++;
        if (ok !== 1'b1) begin
            $display("FAIL %s", what);
            failures++;
        end
    endtask

    // -------------------------------------------------------------------------
    // 1. Standalone branch_predictor unit verification
    // -------------------------------------------------------------------------
    logic unit_reset;
    xword_t unit_pc;
    bpu_pred_t unit_pred;
    bpu_update_t unit_update;

    branch_predictor dut_unit (
        .clk, .reset(unit_reset), .pc(unit_pc), .pred(unit_pred), .update(unit_update)
    );

    task automatic apply_update(input logic is_ctrl, input logic is_branch, input logic is_uncond,
                                input logic taken, input xword_t pc, input xword_t target);
        unit_update = '{
            valid: 1'b1, is_ctrl: is_ctrl, is_branch: is_branch,
            is_uncond: is_uncond, taken: taken, pc: pc, target: target
        };
        @(negedge clk);
        unit_update = '0;
    endtask

    task automatic expect_pred(input xword_t pc, input logic exp_taken, input xword_t exp_target,
                               input string what);
        unit_pc = pc;
        #1;
        check(unit_pred.pred_taken === exp_taken &&
              (!exp_taken || unit_pred.pred_target === exp_target), what);
    endtask

    task automatic test_predictor_unit;
        unit_reset = 1;
        unit_pc = '0;
        unit_update = '0;
        repeat (2) @(negedge clk);
        unit_reset = 0;

        // Cold reset predicts not taken.
        expect_pred(64'h100, 1'b0, '0, "cold reset predicts not taken");

        // 2-bit BHT saturation: WNT(01) -> WT(10) -> ST(11) -> WT(10) -> WNT(01) -> SNT(00).
        apply_update(1'b1, 1'b1, 1'b0, 1'b1, 64'h100, 64'h200); // 01 -> 10
        expect_pred(64'h100, 1'b1, 64'h200, "WNT + taken transitions to WT (predicts taken)");

        // Adjacent 2-byte compressed address must not alias in BTB or BHT.
        expect_pred(64'h102, 1'b0, '0, "adjacent RV64C address 0x102 does not alias 0x100");
        // Tag aliasing check (index 0x00, different tag).
        expect_pred(64'h120, 1'b0, '0, "different tag at same BTB index misses");

        apply_update(1'b1, 1'b1, 1'b0, 1'b1, 64'h100, 64'h200); // 10 -> 11
        apply_update(1'b1, 1'b1, 1'b0, 1'b1, 64'h100, 64'h200); // stay 11
        apply_update(1'b1, 1'b1, 1'b0, 1'b0, 64'h100, 64'h104); // 11 -> 10
        expect_pred(64'h100, 1'b1, 64'h200, "ST + not-taken stays WT (still predicts taken)");

        apply_update(1'b1, 1'b1, 1'b0, 1'b0, 64'h100, 64'h104); // 10 -> 01
        expect_pred(64'h100, 1'b0, '0, "WT + not-taken transitions to WNT (predicts not taken)");

        apply_update(1'b1, 1'b1, 1'b0, 1'b0, 64'h100, 64'h104); // 01 -> 00
        apply_update(1'b1, 1'b1, 1'b0, 1'b0, 64'h100, 64'h104); // stay 00
        apply_update(1'b1, 1'b1, 1'b0, 1'b1, 64'h100, 64'h200); // 00 -> 01
        expect_pred(64'h100, 1'b0, '0, "SNT + taken moves to WNT (still predicts not taken)");

        // Unconditional jump predicts taken regardless of BHT state.
        apply_update(1'b1, 1'b0, 1'b1, 1'b1, 64'h102, 64'h302);
        expect_pred(64'h102, 1'b1, 64'h302, "unconditional jump predicts taken at halfword PC");

        // False BTB hit invalidates the stale entry.
        apply_update(1'b0, 1'b0, 1'b0, 1'b0, 64'h102, 64'h104);
        expect_pred(64'h102, 1'b0, '0, "false BTB hit invalidates entry");
    endtask

    // -------------------------------------------------------------------------
    // 2. Side-by-side pipeline runs (ENABLE_BPU=1 vs ENABLE_BPU=0)
    // -------------------------------------------------------------------------
    logic cpu_reset = 1'b1;
    logic [31:0] rom [0:31];

    tl_pkg::tl_h2d_t i_bpu, i_nobpu;
    tl_pkg::tl_d2h_t ir_bpu, ir_nobpu;
    function automatic tl_pkg::tl_d2h_t fetch_rom(input tl_pkg::tl_h2d_t req);
        logic [3:0] idx;
        idx = req.a.address[6:3];
        return '{a_ready: req.d_ready, d_valid: req.a_valid, d: tl_pkg::reply(req.a,
                 {rom[{idx,1'b1}], rom[{idx,1'b0}]}, 0)};
    endfunction
    assign ir_bpu = fetch_rom(i_bpu);
    assign ir_nobpu = fetch_rom(i_nobpu);

    logic mw_bpu, mw_nobpu;
    xword_t addr_bpu, addr_nobpu, wdata_bpu, wdata_nobpu;
    xword_t ram_bpu[4], ram_nobpu[4];
    xword_t rdata_bpu, rdata_nobpu;
    assign rdata_bpu   = addr_bpu < 32 ? ram_bpu[addr_bpu[4:3]] : '0;
    assign rdata_nobpu = addr_nobpu < 32 ? ram_nobpu[addr_nobpu[4:3]] : '0;

    logic fv_bpu, fv_nobpu;
    xword_t fpc_bpu, fpc_nobpu, fcause_bpu, fcause_nobpu, ftval_bpu, ftval_nobpu;
    irq_inputs_t irq_bpu = '0, irq_nobpu = '0;

    tl_pkg::tl_h2d_t d_bpu;
    tl_pkg::tl_d2h_t dr_bpu;
    tb_tl_data mem_bpu (.req(d_bpu), .rsp(dr_bpu), .store(mw_bpu),
        .address(addr_bpu), .value(wdata_bpu), .data(rdata_bpu));
    xword_t unused_store_monitor_bpu, unused_result_bpu, unused_pc_w_bpu, unused_alu_w_bpu, unused_data_w_bpu;
    riscv_cpu #(.RESET_PC(64'h0), .ENABLE_BPU(1'b1)) cpu_bpu (
        .clk, .reset(cpu_reset), .i_req(i_bpu), .i_rsp(ir_bpu),
        .d_req(d_bpu), .d_rsp(dr_bpu), .store_monitor(unused_store_monitor_bpu), .Result(unused_result_bpu),
        .PCW(unused_pc_w_bpu), .ALUResultW(unused_alu_w_bpu), .WriteDataW(unused_data_w_bpu),
        .fault_valid(fv_bpu), .fault_pc(fpc_bpu), .fault_cause(fcause_bpu), .fault_tval(ftval_bpu),
        .irq(irq_bpu)
    );

    xword_t unused_store_monitor_nobpu, unused_result_nobpu, unused_pc_w_nobpu;
    xword_t unused_alu_w_nobpu, unused_data_w_nobpu;
    tl_pkg::tl_h2d_t d_nobpu;
    tl_pkg::tl_d2h_t dr_nobpu;
    tb_tl_data mem_nobpu (.req(d_nobpu), .rsp(dr_nobpu), .store(mw_nobpu),
        .address(addr_nobpu), .value(wdata_nobpu), .data(rdata_nobpu));
    riscv_cpu #(.RESET_PC(64'h0), .ENABLE_BPU(1'b0)) cpu_nobpu (
        .clk, .reset(cpu_reset), .i_req(i_nobpu), .i_rsp(ir_nobpu),
        .d_req(d_nobpu), .d_rsp(dr_nobpu), .store_monitor(unused_store_monitor_nobpu),
        .Result(unused_result_nobpu), .PCW(unused_pc_w_nobpu), .ALUResultW(unused_alu_w_nobpu),
        .WriteDataW(unused_data_w_nobpu),
        .fault_valid(fv_nobpu), .fault_pc(fpc_nobpu), .fault_cause(fcause_nobpu), .fault_tval(ftval_nobpu),
        .irq(irq_nobpu)
    );

    int cycles_bpu, cycles_nobpu, redirects_bpu, redirects_nobpu;
    int stores_bpu, stores_nobpu;
    always @(posedge clk) begin
        if (cpu_reset) begin
            cycles_bpu <= 0;
            cycles_nobpu <= 0;
            redirects_bpu <= 0;
            redirects_nobpu <= 0;
            stores_bpu <= 0;
            stores_nobpu <= 0;
            for (int i = 0; i < 4; i++) begin
                ram_bpu[i] <= '0;
                ram_nobpu[i] <= '0;
            end
        end else begin
            cycles_bpu <= cycles_bpu + 1;
            cycles_nobpu <= cycles_nobpu + 1;
            if (cpu_bpu.dp.redirect) redirects_bpu <= redirects_bpu + 1;
            if (cpu_nobpu.dp.redirect) redirects_nobpu <= redirects_nobpu + 1;
            if (mw_bpu) begin
                if (addr_bpu < 32) ram_bpu[addr_bpu[4:3]] <= wdata_bpu;
                stores_bpu <= stores_bpu + 1;
            end
            if (mw_nobpu) begin
                if (addr_nobpu < 32) ram_nobpu[addr_nobpu[4:3]] <= wdata_nobpu;
                stores_nobpu <= stores_nobpu + 1;
            end
        end
    end

    task automatic start_cpus;
        @(negedge clk);
        cpu_reset = 1'b1;
        irq_bpu = '0;
        irq_nobpu = '0;
        repeat (2) @(negedge clk);
        cpu_reset = 1'b0;
    endtask

    task automatic test_loop_speedup;
        int done_cyc_bpu = 0, done_cyc_nobpu = 0;
        for (int i = 0; i < 32; i++) rom[i] = 32'h00000013;
        rom[0] = 32'h00800293; // 0x00: addi x5, x0, 8
        rom[1] = 32'h00000313; // 0x04: addi x6, x0, 0
        rom[2] = 32'h00130313; // 0x08: addi x6, x6, 1
        rom[3] = 32'hfff28293; // 0x0c: addi x5, x5, -1
        rom[4] = 32'hfe029ce3; // 0x10: bne x5, x0, -8 (0x08)
        rom[5] = 32'h00603023; // 0x14: sd x6, 0(x0)
        rom[6] = 32'h0000006f; // 0x18: j .
        start_cpus();

        repeat (100) begin
            @(negedge clk);
            if (stores_bpu == 1 && done_cyc_bpu == 0) done_cyc_bpu = cycles_bpu;
            if (stores_nobpu == 1 && done_cyc_nobpu == 0) done_cyc_nobpu = cycles_nobpu;
            if (done_cyc_bpu != 0 && done_cyc_nobpu != 0) break;
        end

        check(ram_bpu[0] === 64'd8 && ram_nobpu[0] === 64'd8, "loop result matches baseline");
        // BPU: 1 cold miss + 1 loop-exit miss + 1 cold j. Baseline: 7 taken bne + 1 j.
        check(redirects_bpu < redirects_nobpu && redirects_bpu <= 3,
              $sformatf("BPU reduced redirects (%0d vs %0d)", redirects_bpu, redirects_nobpu));
        check(done_cyc_bpu < done_cyc_nobpu,
              $sformatf("BPU completed loop faster (%0d vs %0d cycles)", done_cyc_bpu, done_cyc_nobpu));
    endtask

    task automatic test_compressed_and_dynamic_jalr;
        int done_cyc_bpu = 0, done_cyc_nobpu = 0;
        for (int i = 0; i < 32; i++) rom[i] = 32'h00000013;
        rom[ 0] = 32'h4481440d; // 0x00: c.li x8, 3;      0x02: c.li x9, 0
        rom[ 1] = 32'h02000393; // 0x04: addi x7, x0, 0x20
        rom[ 2] = 32'h9382147d; // 0x08: c.addi x8, -1;   0x0a: c.jalr x7
        rom[ 3] = 32'h0001fc75; // 0x0c: c.bnez x8, -4;   0x0e: c.nop
        rom[ 4] = 32'h00903023; // 0x10: sd x9, 0(x0)
        rom[ 5] = 32'h00103423; // 0x14: sd x1, 8(x0)
        rom[ 6] = 32'h0000006f; // 0x18: j .
        rom[ 8] = 32'h00a48493; // 0x20: addi x9, x9, 10
        rom[ 9] = 32'h02c00393; // 0x24: addi x7, x0, 0x2c (switch dynamic target)
        rom[10] = 32'h00018082; // 0x28: c.jr x1;         0x2a: c.nop
        rom[11] = 32'h06448493; // 0x2c: addi x9, x9, 100
        rom[12] = 32'h00018082; // 0x30: c.jr x1;         0x32: c.nop
        start_cpus();

        repeat (150) begin
            @(negedge clk);
            if (stores_bpu == 2 && done_cyc_bpu == 0) done_cyc_bpu = cycles_bpu;
            if (stores_nobpu == 2 && done_cyc_nobpu == 0) done_cyc_nobpu = cycles_nobpu;
            if (done_cyc_bpu != 0 && done_cyc_nobpu != 0) break;
        end

        check(ram_bpu[0] === 64'd210 && ram_nobpu[0] === 64'd210,
              "dynamic JALR target change matches baseline");
        check(ram_bpu[1] === 64'h0c && ram_nobpu[1] === 64'h0c,
              "compressed C.JALR preserves PC+2 link address");
        check(redirects_bpu < redirects_nobpu && done_cyc_bpu < done_cyc_nobpu,
              $sformatf("RV64C + JALR BPU speedup (%0d vs %0d cycles, %0d vs %0d redirects)",
                        done_cyc_bpu, done_cyc_nobpu, redirects_bpu, redirects_nobpu));
    endtask

    task automatic test_interrupt_overrides_prediction;
        bit armed_bpu, armed_nobpu, irq_seen;
        for (int i = 0; i < 32; i++) rom[i] = 32'h00000013;
        rom[ 0] = 32'h00500293; // 0x00: addi x5, x0, 5
        rom[ 1] = 32'h04000313; // 0x04: addi x6, x0, 0x40
        rom[ 2] = 32'h30531073; // 0x08: csrw mtvec, x6
        rom[ 3] = 32'h00001337; // 0x0c: lui x6, 1
        rom[ 4] = 32'h80030313; // 0x10: addi x6, x6, -2048 (0x800)
        rom[ 5] = 32'h30431073; // 0x14: csrw mie, x6
        rom[ 6] = 32'h30046073; // 0x18: csrsi mstatus, 8
        rom[ 7] = 32'hfff28293; // 0x1c: addi x5, x5, -1
        rom[ 8] = 32'hfe029ee3; // 0x20: bne x5, x0, -4 (0x1c)
        rom[ 9] = 32'h00503023; // 0x24: sd x5, 0(x0)
        rom[10] = 32'h0000006f; // 0x28: j .
        rom[16] = 32'h341023f3; // 0x40: csrr x7, mepc
        rom[17] = 32'h00703423; // 0x44: sd x7, 8(x0)
        rom[18] = 32'h30200073; // 0x48: mret
        start_cpus();

        armed_bpu = 1'b0;
        armed_nobpu = 1'b0;
        irq_seen = 1'b0;
        repeat (150) begin
            @(negedge clk);
            // Wait until the loop branch has trained and predicted taken at least once.
            if (!armed_bpu && !irq_seen && cpu_bpu.dp.execute.validE &&
                cpu_bpu.dp.execute.e.pc == 64'h20 && cpu_bpu.dp.execute.e.pred.pred_taken) begin
                irq_bpu.machine_external = 1'b1;
                armed_bpu = 1'b1;
            end
            if (!armed_nobpu && cpu_nobpu.dp.execute.validE &&
                cpu_nobpu.dp.execute.e.pc == 64'h20) begin
                irq_nobpu.machine_external = 1'b1;
                armed_nobpu = 1'b1;
            end
            if (fv_bpu) begin
                irq_seen = 1'b1;
                check(fcause_bpu === ((64'd1 << 63) | 64'd11) && fpc_bpu === 64'h20 && ftval_bpu === 0,
                      "IRQ overrides predicted-taken branch at PC 0x20");
                irq_bpu.machine_external = 1'b0;
            end
            if (fv_nobpu) begin
                assert (fcause_nobpu == 64'h8000_0000_0000_000b && fpc_nobpu == 64'h20 && ftval_nobpu == 0);
                irq_nobpu.machine_external = 1'b0;
            end
            if (stores_bpu == 2 && stores_nobpu == 2) break;
        end

        check(irq_seen, "predicted-taken branch interrupted");
        check(ram_bpu[0] === 64'd0 && ram_bpu[1] === 64'h20 &&
              ram_nobpu[0] === 64'd0 && ram_nobpu[1] === 64'h20,
              "handler recorded mepc=0x20 and loop resumed cleanly");
    endtask

    string waveform, path, summary;
    integer report;
    initial begin
        if (!$value$plusargs("waveform=%s", waveform)) waveform = "Output/waveform.vcd";
        $dumpfile(waveform);
        $dumpvars(0, tb_bpu);

        test_predictor_unit();
        test_loop_speedup();
        test_compressed_and_dynamic_jalr();
        test_interrupt_overrides_prediction();

        check(checked == 18, "completed all BPU checks");
        summary = $sformatf("BPU: %0d/%0d unit and pipeline checks passed", checked - failures, checked);
        if (!$value$plusargs("report=%s", path)) path = "results.txt";
        report = $fopen(path, "w");
        if (report == 0) $fatal(1, "Could not open %s", path);
        $fdisplay(report, "%s", summary);
        $fclose(report);
        if (failures != 0) $fatal(1, "%s", summary);
        $display("PASS %s", summary);
        $finish;
    end

    initial begin
        #50000;
        $fatal(1, "BPU test timed out");
    end
endmodule
