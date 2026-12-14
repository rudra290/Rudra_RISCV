// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1 ns/1 ns

module tb_privileged;
    // Entry and signature addresses in Output/rv64i_test.s.
    localparam [11:0] SLOT = 'h200, START = 'h210, GUEST = 'h280,
                      MRET = 'h2a0, SRET = 'h2e0, MNRET = 'h320, WFI = 'h360,
                      CTR = 'h3a0, FENCE_M = 'h400, FENCE_U = 'h410, REPORT = 'h4c0;
    localparam [63:0] INITIAL_MEMORY = 64'h12345678_89ab80fe;
    localparam [63:0] STORE_DATA = -64'd86;

    bit clk;
    always #5 clk = ~clk;
    logic reset = 1;
    logic ext_write = 0;
    logic [63:0] ext_address = 0, ext_data = 0;
    logic [63:0] pc_w, result;
    logic unused_fault_valid;
    logic [63:0] unused_fault_pc, unused_fault_cause, unused_fault_tval;
    cpu_pkg::irq_inputs_t irq = '0;
    logic unused_mem_write;
    logic [63:0] unused_write_data, unused_address, unused_read_data, unused_alu_w, unused_data_w;
    pl_riscv_cpu dut(.irq, .clk, .reset, .Ext_MemWrite(ext_write),
        .Ext_WriteData(ext_data), .Ext_DataAdr(ext_address),
        .PCW(pc_w), .Result(result),
        .fault_valid(unused_fault_valid), .fault_pc(unused_fault_pc),
        .fault_cause(unused_fault_cause), .fault_tval(unused_fault_tval),
        .MemWrite(unused_mem_write), .WriteData(unused_write_data),
        .DataAdr(unused_address), .ReadData(unused_read_data), .ALUResultW(unused_alu_w),
        .WriteDataW(unused_data_w));

    integer checks = 0, failures = 0;
    logic [63:0] memory_value;
    assign memory_value = {dut.datamem.data_ram[17], dut.datamem.data_ram[16]};

    task automatic seed_word(input logic [63:0] address, input logic [31:0] data);
        assert (address[1:0] == 0) else $fatal(1, "Unaligned seed address %h", address);
        ext_address = address;
        ext_data = 64'(data);
        ext_write = 1;
        @(negedge clk);
    endtask

    task automatic run_case(input integer source_pc, input string mnemonic,
                            input logic [31:0] expected_word, input logic [11:0] setup_pc,
                            input logic [63:0] expected_result, input logic [63:0] expected_memory);
        logic fetched, reported;
        integer cycles;
        logic [31:0] word_from_image;
        @(negedge clk);
        reset = 1;
        // Drain older instructions while the reset vector supplies NOPs.
        dut.instrmem.instr_ram[0] = 32'h00000013;
        repeat (6) @(negedge clk);
        word_from_image = dut.instrmem.instr_ram[source_pc >> 2];
        dut.instrmem.instr_ram[SLOT[11:2]] = word_from_image;
        seed_word(0, {20'b0, setup_pc});
        seed_word(64, INITIAL_MEMORY[31:0]);
        seed_word(68, INITIAL_MEMORY[63:32]);
        ext_write = 0;
        dut.instrmem.instr_ram[0] = {START, 20'h00067}; // jalr x0, START(x0)
        reset = 0;

        fetched = 0;
        reported = 0;
        cycles = 0;
        // Optional setup CSR probes now execute real trap handlers and returns.
        while (!reported && cycles < 500) begin
            @(negedge clk);
            cycles = cycles + 1;
            if (dut.rvcpu.dp.fetch.PC === {52'b0, SLOT} && dut.rvcpu.dp.fetch.valid && dut.rvcpu.dp.fetch.instr === expected_word)
                fetched = 1;
            if (pc_w === {52'b0, REPORT} && dut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                dut.rvcpu.dp.w.wb.rd === 5'd31)
                reported = 1;
        end

        checks = checks + 1;
        if (fetched && reported && result === expected_result && memory_value === expected_memory)
            $display("PASS %s", mnemonic);
        else begin
            failures = failures + 1;
            if (word_from_image !== expected_word)
                $display("Image PC %h: found %h, expected %h", source_pc, word_from_image, expected_word);
            $display("FAIL %s: fetched=%b reported=%b result=%h expected=%h memory[64]=%h expected=%h",
                     mnemonic, fetched, reported, result, expected_result, memory_value, expected_memory);
        end
    endtask

    // Expected trap sequence for Output/modes_test.s. Verify each destination
    // and its previous-mode/interrupt-enable stack, including horizontal traps.
    typedef struct packed {
        logic [11:0] pc;
        logic is_irq;
        logic [3:0] code;
        cpu_pkg::privilege_mode_t origin, destination;
        logic previous_ie;
    } trap_case_t;
    localparam trap_case_t TRAPS[22] = '{
        '{'h38,0,11,cpu_pkg::PRIV_M,cpu_pkg::PRIV_M,0},
        '{'h3c,0, 3,cpu_pkg::PRIV_M,cpu_pkg::PRIV_M,0},
        '{'h44,1,11,cpu_pkg::PRIV_M,cpu_pkg::PRIV_M,1},
        '{'h44,1, 3,cpu_pkg::PRIV_M,cpu_pkg::PRIV_M,1},
        '{'h44,1, 7,cpu_pkg::PRIV_M,cpu_pkg::PRIV_M,1},
        '{'h8c,1, 9,cpu_pkg::PRIV_S,cpu_pkg::PRIV_S,1},
        '{'h8c,1, 1,cpu_pkg::PRIV_S,cpu_pkg::PRIV_S,1},
        '{'h8c,1, 5,cpu_pkg::PRIV_S,cpu_pkg::PRIV_S,1},
        '{'h8c,0, 9,cpu_pkg::PRIV_S,cpu_pkg::PRIV_M,0},
        '{'h90,0, 2,cpu_pkg::PRIV_S,cpu_pkg::PRIV_S,1},
        '{'hc4,1, 7,cpu_pkg::PRIV_U,cpu_pkg::PRIV_M,0},
        '{'hc4,1, 9,cpu_pkg::PRIV_U,cpu_pkg::PRIV_S,0},
        '{'hc8,0, 2,cpu_pkg::PRIV_U,cpu_pkg::PRIV_S,0},
        '{'hcc,0, 2,cpu_pkg::PRIV_U,cpu_pkg::PRIV_S,0},
        '{'hd0,0, 2,cpu_pkg::PRIV_U,cpu_pkg::PRIV_S,0},
        '{'hd4,0, 2,cpu_pkg::PRIV_U,cpu_pkg::PRIV_S,0},
        '{'hd8,0, 2,cpu_pkg::PRIV_U,cpu_pkg::PRIV_S,0},
        '{'hdc,0, 2,cpu_pkg::PRIV_U,cpu_pkg::PRIV_S,0},
        '{'he0,0, 8,cpu_pkg::PRIV_U,cpu_pkg::PRIV_S,0},
        '{'he4,0, 3,cpu_pkg::PRIV_U,cpu_pkg::PRIV_S,0},
        '{'he8,0, 4,cpu_pkg::PRIV_U,cpu_pkg::PRIV_S,0},
        '{'hec,0, 6,cpu_pkg::PRIV_U,cpu_pkg::PRIV_S,0}
    };

    task automatic verify_trap(input trap_case_t expected, input bit use_vectors);
        logic to_s;
        logic [63:0] epc, cause, tval, expected_tval, status, handler_pc;
        logic [1:0] previous_mode;
        logic ie, previous_ie;
        to_s = expected.destination == cpu_pkg::PRIV_S;
        status = dut.rvcpu.dp.execute.csrs.status;
        if (to_s) begin
            epc = dut.rvcpu.dp.execute.csrs.sepc;
            cause = dut.rvcpu.dp.execute.csrs.scause;
            tval = dut.rvcpu.dp.execute.csrs.stval;
            previous_mode = {1'b0,status[8]};
            {previous_ie, ie} = {status[5],status[1]};
        end else begin
            epc = dut.rvcpu.dp.execute.csrs.mepc;
            cause = dut.rvcpu.dp.execute.csrs.mcause;
            tval = dut.rvcpu.dp.execute.csrs.mtval;
            previous_mode = status[12:11];
            {previous_ie, ie} = {status[7],status[3]};
        end
        handler_pc = to_s ? 64'h180 : 64'h140;
        if (use_vectors) begin
            handler_pc = to_s ? 64'h33c : 64'h2fc;
            if (expected.is_irq) handler_pc += 4 * 64'(expected.code);
        end
        expected_tval = 0;
        if (!expected.is_irq) begin
            case (expected.code)
                2: expected_tval = 64'(dut.instrmem.instr_ram[expected.pc[11:2]]);
                3: expected_tval = 64'(expected.pc);
                4: expected_tval = 2; // FLW address
                6: expected_tval = 6; // FSW address
                default: ;
            endcase
        end
        if (dut.rvcpu.dp.fetch.PC !== handler_pc)
            $fatal(1, "Trap at %h expected handler %h, got %h", expected.pc, handler_pc, dut.rvcpu.dp.fetch.PC);
        if (!(epc === 64'(expected.pc) && cause === {expected.is_irq,59'd0,expected.code} &&
              tval === expected_tval && previous_mode === expected.origin &&
              ie === 0 && previous_ie === expected.previous_ie &&
              dut.rvcpu.dp.execute.privilege === expected.destination &&
              dut.fault_pc === epc && dut.fault_cause === cause && dut.fault_tval === tval))
            $fatal(1, "Trap expected PC=%h cause=%d interrupt=%b, observed EPC=%h cause=%h status=%h",
                   expected.pc, expected.code, expected.is_irq, epc, cause, status);
    endtask

    task automatic run_transitions(input bit use_vectors);
        int traps, stores;
        bit injected;
        @(negedge clk);
        reset = 1;
        irq = '1;
        $readmemh("Output/modes_test.hex", dut.instrmem.instr_ram);
        if (use_vectors) dut.instrmem.instr_ram[0] = 32'h20000067; // jalr x0, vectored_start(x0)
        repeat (2) @(negedge clk);
        reset = 0;
        traps = 0;
        stores = 0;
        injected = 0;
        repeat (1800) begin
            @(negedge clk);
            // Interrupt a store before its E/M transfer. Both levels stay high
            // until acknowledged, and M must preempt the delegated S interrupt.
            if (!injected && dut.rvcpu.dp.execute.validE && dut.rvcpu.dp.execute.e.pc == 'hc4) begin
                irq.machine_timer = 1;
                irq.supervisor_external = 1;
                injected = 1;
            end
            if (dut.fault_valid) begin
                if (traps >= $size(TRAPS)) $fatal(1, "Unexpected extra trap");
                verify_trap(TRAPS[traps], use_vectors);
                if (TRAPS[traps].is_irq) begin
                    case (TRAPS[traps].code)
                        11: irq.machine_external = 0;
                        3: irq.machine_software = 0;
                        7: irq.machine_timer = 0;
                        9: irq.supervisor_external = 0;
                        5: irq.supervisor_timer = 0;
                        default: ; // The S handler clears SSIP in software.
                    endcase
                end
                traps++;
            end
            if (dut.MemWrite) begin
                if (dut.DataAdr !== 64'(stores * 4) || dut.WriteData !== 7 || stores >= 2)
                    $fatal(1, "Unexpected store %0d at %h with %h", stores, dut.DataAdr, dut.WriteData);
                stores++;
            end
        end
        if (traps != $size(TRAPS) || stores != 2 || !injected ||
            dut.rvcpu.dp.execute.privilege !== cpu_pkg::PRIV_U)
            $fatal(1, "M/S/U program failed: %0d traps, %0d stores", traps, stores);
        $display("PASS %0d ordered traps and interrupted store retry", traps);
    endtask

    task automatic check_fence(input integer source_pc, input string mnemonic,
                               input logic [31:0] expected_word);
        run_case(source_pc, {mnemonic, " (M-mode)"}, expected_word, FENCE_M,
                 STORE_DATA, INITIAL_MEMORY);
        run_case(source_pc, {mnemonic, " (U-mode trap)"}, expected_word, FENCE_U,
                 64'h402, INITIAL_MEMORY);
    endtask
endmodule
