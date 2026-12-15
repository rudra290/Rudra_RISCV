// SPDX-License-Identifier: BSD-3-Clause
`timescale 1ns/1ns
module tb_verify import cpu_pkg::*; #(
    parameter int unsigned I_LATENCY = 1, D_LATENCY = 1
);
    bit clk, reset = 1;
    always #5 clk = !clk;
    logic fault_valid, unused_store;
    xword_t fault_pc, fault_cause, fault_tval, PCW, Result;
    xword_t unused_data, unused_address, unused_read, unused_alu, unused_out;
    pl_riscv_cpu #(.UNIFIED(1), .I_LATENCY(I_LATENCY), .D_LATENCY(D_LATENCY)) dut (
        .clk, .reset, .irq('0), .Ext_MemWrite(1'b0), .Ext_DataAdr('0), .Ext_WriteData('0),
        .MemWrite(unused_store), .WriteData(unused_data), .DataAdr(unused_address),
        .ReadData(unused_read), .ALUResultW(unused_alu), .WriteDataW(unused_out),
        .PCW, .Result, .fault_valid, .fault_pc, .fault_cause, .fault_tval
    );

    // Verification-only sideband. Mirror D/E holds and FP ordering without
    // widening the synthesized pipeline. Each field occupies whole hex digits.
    `define DP dut.rvcpu.dp
    `define EX dut.rvcpu.dp.execute
    `define BANK dut.rvcpu.dp.execute.csrs
    typedef struct packed {
        xword_t pc;
        logic [31:0] insn;
        logic [3:0] mode;
        xword_t next_pc;
        logic [3:0] next_mode;
        logic [7:0] rd;
        xword_t value, address;
        logic [7:0] rmask, wmask;
        xword_t data;
        logic [11:0] csr;
        xword_t csr_value;
        logic [7:0] fcsr;
        logic [3:0] fs, trap;
        xword_t cause, tval;
    } trace_t;
    trace_t mem, wb, trapped, fp_queue[$];
    logic [31:0] raw_e;
    tl_pkg::a_t request;
    int reference_fd, trace_fd, cycles, retired, traps, events, expected_count;
    int max_cycles, watchdog, last_progress;
    int last_retire, longest_gap, fetch_wait, data_wait, load_use, muldiv_wait, fp_wait;
    int branches, mispredicts, redirects, forward_mem, forward_wb;
    bit stopped;
    bit fp_load_w;
    xword_t last_pc;

    initial begin
        string path;
        if (!$value$plusargs("data=%s", path)) $fatal(1, "Missing data image");
        $readmemh(path, dut.datamem.data_ram);
        if (!$value$plusargs("expected=%s", path)) $fatal(1, "Missing reference");
        reference_fd = $fopen(path, "r");
        if (!$value$plusargs("trace=%s", path)) $fatal(1, "Missing trace path");
        trace_fd = $fopen(path, "w");
        if (reference_fd == 0 || trace_fd == 0 || !$value$plusargs("count=%d", expected_count) ||
            !$value$plusargs("max_cycles=%d", max_cycles) || !$value$plusargs("watchdog=%d", watchdog))
            $fatal(1, "Invalid verification configuration");
        if ($value$plusargs("waveform=%s", path)) begin
            $dumpfile(path);
            $dumpvars(0, tb_verify);
        end
        repeat (3) @(negedge clk);
        reset = 0;
    end

    function automatic xword_t csr_after(input logic [11:0] addr);
        case (addr)
            CSR_MSTATUS: return `BANK.status | `BANK.UXL64 | `BANK.SXL64 | `BANK.dirty_summary;
            CSR_MTVEC: return `BANK.mtvec;
            CSR_STVEC: return `BANK.stvec;
            CSR_MEPC: return `BANK.mepc;
            CSR_SEPC: return `BANK.sepc;
            CSR_MSCRATCH: return `BANK.mscratch;
            CSR_SSCRATCH: return `BANK.sscratch;
            CSR_MCAUSE: return `BANK.mcause;
            CSR_SCAUSE: return `BANK.scause;
            CSR_MTVAL: return `BANK.mtval;
            CSR_STVAL: return `BANK.stval;
            CSR_MEDELEG: return `BANK.medeleg;
            CSR_MIDELEG: return `BANK.mideleg;
            CSR_MIE: return `BANK.mie;
            CSR_MIP: return `BANK.pending;
            CSR_SIE: return `BANK.mie & `BANK.mideleg;
            CSR_SIP: return `BANK.pending & `BANK.mideleg;
            default: return '0;
        endcase
    endfunction

    task automatic stop_run(input string reason);
        if (stopped) return;
        stopped = 1;
        $display("METRICS fetch_wait=%0d data_wait=%0d load_use=%0d muldiv_wait=%0d fp_wait=%0d longest_gap=%0d",
                 fetch_wait, data_wait, load_use, muldiv_wait, fp_wait, longest_gap);
        $display("METRICS branches=%0d mispredicts=%0d redirects=%0d forward_mem=%0d forward_wb=%0d",
                 branches, mispredicts, redirects, forward_mem, forward_wb);
        $display("RESULT %s cycles=%0d retired=%0d traps=%0d events=%0d last_pc=%h fetch_pending=%b data_pending=%b",
                 reason, cycles, retired, traps, events, last_pc,
                 `DP.fetch.reader.pending, `DP.memory.lsu.pending);
        $fclose(trace_fd);
        $fclose(reference_fd);
        $finish;
    endtask

    task automatic check_event(input trace_t observed);
        trace_t expected;
        if (stopped) return;
        events++;
        $fdisplay(trace_fd, "%0d %h", cycles, observed);
        if ($fscanf(reference_fd, "%h", expected) != 1)
            stop_run(expected_count == 0 ? "MISSING_EXIT" : "REFERENCE_EOF");
        else if (observed !== expected) stop_run("MISMATCH");
        else begin
            last_pc = observed.pc;
            last_progress = cycles;
            if (observed.trap != 0) traps++;
            else begin
                retired++;
                last_retire = cycles;
            end
            if (events == expected_count) begin
                if (observed.address == RAM_BASE && observed.wmask == '1 && observed.data == 1)
                    stop_run("PASS");
                else stop_run("MISSING_EXIT");
            end
        end
    endtask

    // Independent event counters can overlap. Count bypass use only when E
    // accepts the consumer, even if it held its operands for several cycles.
    task automatic count_cycles;
        cycles++;
        if (!`DP.validW && cycles - last_retire > longest_gap)
            longest_gap = cycles - last_retire;
        if (!`DP.fetch_valid && !`DP.StallF && !`DP.redirect) fetch_wait++;
        if (`DP.memory.access && !`DP.memory.complete) data_wait++;
        if (`DP.hu.lwStall && `DP.validD && `EX.acceptE && !`DP.redirect) load_use++;
        if (`DP.muldiv_wait) muldiv_wait++;
        if (`DP.fp_wait) fp_wait++;
        if (`DP.bpu_update.valid && `DP.bpu_update.is_ctrl) branches++;
        if (`EX.bu.mispredict) mispredicts++;
        if (`DP.redirect) redirects++;
        if (`EX.acceptE && !`EX.fault_now) begin
            if (`DP.ForwardAE == 2 || `DP.ForwardBE == 2 || `DP.ForwardCE == 2) forward_mem++;
            if (`DP.ForwardAE == 1 || `DP.ForwardBE == 1 || `DP.ForwardCE == 1) forward_wb++;
        end
    endtask

    // Sample the A beat once, then associate it with the successful D response.
    // validM excludes denied/corrupt transfers. Only validW retires an instruction.
    task automatic capture_memory;
        if (dut.d_req.a_valid && dut.d_rsp.a_ready) request = dut.d_req.a;
        if (`DP.validM) begin
            wb = mem;
            wb.fcsr = `BANK.fcsr;
            wb.fs = 4'(`BANK.status[14:13]);
            fp_load_w = `DP.fp_load_commit;
            wb.csr_value = csr_after(mem.csr);
            if (`DP.memory.access) begin
                wb.address = request.address;
                if (request.opcode == tl_pkg::Get) wb.rmask = request.mask;
                else wb.wmask = request.mask;
                for (int lane = 0; lane < 8; lane++)
                    if (request.mask[lane])
                        wb.data[lane*8 +: 8] = request.opcode == tl_pkg::Get ?
                            dut.d_rsp.d.data[lane*8 +: 8] : request.data[lane*8 +: 8];
            end
        end
    endtask

    task automatic capture_execute;
        trace_t issued;
        issued = '0;
        issued.pc = `EX.e.pc;
        issued.insn = raw_e;
        issued.mode = 4'(`EX.privilege);
        issued.next_mode = 4'(`EX.target_mode);
        issued.next_pc = `DP.branch_target;
        if (`EX.csr_access && `EX.write_intent && raw_e[31:20] > 3)
            issued.csr = raw_e[31:20];
        // Spike logs the backing machine CSR for supervisor status writes.
        if (issued.csr == CSR_SSTATUS || `EX.mode_action inside {MODE_MRET, MODE_SRET})
            issued.csr = CSR_MSTATUS;
        if (`EX.fp_done) begin
            assert (fp_queue.size() > 0);
            mem = fp_queue.pop_front();
        end
        if (`EX.fp_issue) fp_queue.push_back(issued);
        if (`EX.normal_issue) mem = issued;
        if (`EX.fault_now) begin
            trapped = `DP.memory_fault.valid ? mem : issued;
            trapped.next_pc = `EX.target_pc;
            trapped.next_mode = 4'(`EX.target_mode);
            trapped.csr = 0;
            trapped.trap = 1;
        end
        if (`DP.memory_ready && !`DP.muldiv_wait && !`DP.fp_wait)
            raw_e = `DP.decode.d.instr.raw;
    endtask

    always @(posedge clk) if (!reset) begin
        count_cycles();
        if (`DP.validW) begin
            wb.pc = PCW;
            if (fp_load_w) wb.fs = 4'(`BANK.status[14:13]);
            if (`DP.write_fpr || (`DP.write_gpr && `DP.RdW.index != 0)) begin
                wb.rd = 8'(`DP.RdW);
                wb.value = Result;
            end
            check_event(wb);
        end
        // An older instruction can reach W on the same edge as trap entry.
        if (fault_valid) begin
            trapped.pc = fault_pc;
            trapped.cause = fault_cause;
            trapped.tval = fault_tval;
            trapped.fcsr = `BANK.fcsr;
            trapped.fs = 4'(`BANK.status[14:13]);
            check_event(trapped);
        end
        capture_memory();
        capture_execute();
        if (cycles - last_progress >= watchdog) stop_run("NO_PROGRESS");
        else if (cycles >= max_cycles) stop_run("CYCLE_LIMIT");
    end
    `undef BANK
    `undef EX
    `undef DP
endmodule
