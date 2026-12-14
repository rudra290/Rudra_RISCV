// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1 ns/1 ns

module tb_rv64i(output logic done, output logic passed);
    import cpu_pkg::BOOT_PC;
    logic clk;
    logic reset;
    logic Ext_MemWrite;
    logic [63:0] Ext_WriteData, Ext_DataAdr;

    logic [63:0] PCW, Result, DataAdrW, WriteDataW;

    logic unused_fault_valid;
    logic [63:0] unused_fault_pc, unused_fault_cause, unused_fault_tval;
    logic [63:0] unused_write_data, unused_address, unused_read_data;
    logic unused_mem_write;
    pl_riscv_cpu uut (.irq('0), .ALUResultW(DataAdrW), .WriteData(unused_write_data),
        .DataAdr(unused_address), .ReadData(unused_read_data),
        .fault_valid(unused_fault_valid), .fault_pc(unused_fault_pc),
        .fault_cause(unused_fault_cause), .fault_tval(unused_fault_tval),
        .MemWrite(unused_mem_write), .*);

    localparam [63:0] SIGN_BIT = 64'h8000_0000_0000_0000;
    localparam [63:0] MEM_BASE = 64'hffff_ffff_8000_0000;
    localparam integer EXPECTED_CHECKS = 53;
    integer jal_visits = 0;
    bit flag = 0;
    int startup_steps = 0;

    // Generate clock to sequence tests
    always begin
        clk = 0; # 5; clk = 1; # 5;
    end

    // check results of simple RISC-V CPU (from Output/rv64i_test.s)
    // performing standard instructions
    initial begin
        done = 0;
        passed = 0;
        reset = 1;
        Ext_MemWrite = 0; Ext_DataAdr = 64'b0; Ext_WriteData = 64'b0; #10;
        if (uut.rvcpu.dp.fetch.PC !== BOOT_PC) $fatal(1, "Expected boot ROM at reset, got PC %h", uut.rvcpu.dp.fetch.PC);
        reset = 0;
    end

    `include "rv64i_scoreboard.svh"
    rv64i_scoreboard score = new;
    // Sample the same falling edge as register writeback.
    initial forever begin
        @(negedge clk);
        if (done !== 1'b0) continue;
        if (startup_steps < 3) begin
            if (unused_fault_valid) $fatal(1, "Fault during boot or handoff");
            if (uut.rvcpu.dp.validW) begin
                case (startup_steps)
                    0: if (PCW !== BOOT_PC || !uut.rvcpu.dp.write_gpr ||
                           uut.rvcpu.dp.w.wb.rd !== 5'd2 || Result !== 64'h100)
                        $fatal(1, "Boot did not initialize the stack pointer");
                    1: if (PCW !== BOOT_PC + 4) $fatal(1, "Missing boot jump");
                    2: if (PCW !== 0) $fatal(1, "Boot did not enter the test at PC zero");
                endcase
                startup_steps++;
            end
        end
        unique case (PCW)
            64'h8: score.check("addi_x0", PCW, Result === -64'sd3);
            64'h10: score.check("addi", PCW, Result === 9);
            64'h14: score.check("slli", PCW, Result === SIGN_BIT);
            64'h18: score.check("slti", PCW, Result === 64'd1);
            64'h1C: score.check("sltiu", PCW, Result === 1);
            64'h20: score.check("xori", PCW, Result === (SIGN_BIT | 64'd18));
            64'h24: score.check("srli", PCW, Result === 64'd1);
            64'h28: score.check("srai", PCW, Result === 64'hffff_ffff_8000_0000);
            64'h2C: score.check("ori", PCW, Result === -64'sd1);
            64'h30: score.check("andi", PCW, Result === 1);
            64'h34: score.check("add", PCW, Result === (SIGN_BIT + 64'd127));
            64'h38: score.check("sub", PCW, Result === (SIGN_BIT - 64'd127));
            64'h3C: score.check("sll", PCW, Result === SIGN_BIT);
            64'h40: score.check("slt", PCW, Result === 64'd1);
            64'h44: score.check("sltu", PCW, Result === 64'd0);
            64'h48: score.check("xor", PCW, Result === 64'h7fff_ffff_ffff_fffd);
            64'h4C: score.check("srl", PCW, Result === 64'd1);
            64'h50: score.check("sra", PCW, Result === -64'sd1);
            64'h54: score.check("or", PCW, Result === (SIGN_BIT | 64'd127));
            64'h58: score.check("and", PCW, Result === SIGN_BIT);
            64'h5C: score.check("lui", PCW, Result === MEM_BASE);
            64'h60: score.check("auipc", PCW, Result === (MEM_BASE + 64'h60));
            64'h64: score.check("sb", PCW, Result === (MEM_BASE + 64'd33) && WriteDataW === -64'sd3);
            64'h68: score.check("sh", PCW, Result === (MEM_BASE + 64'd38) && WriteDataW === -64'sd3);
            64'h6C: score.check("sw", PCW, Result === (MEM_BASE + 64'd40) && WriteDataW === (SIGN_BIT - 64'd127));
            64'h70: score.check("lb", PCW, DataAdrW === (MEM_BASE + 64'd33) && Result === -64'sd3);
            64'h74: score.check("lh", PCW, DataAdrW === (MEM_BASE + 64'd38) && Result === -64'sd3 );
            64'h78: score.check("lw", PCW, DataAdrW === (MEM_BASE + 64'd40) && Result === -64'sd127);
            64'h7C: score.check("lbu", PCW, DataAdrW === (MEM_BASE + 64'd33) && Result === 64'hfd);
            64'h80: score.check("lhu", PCW, DataAdrW === (MEM_BASE + 64'd38) && Result === 64'h0000FFFD);
            64'h90: if ((Result <= 64'hA) !== 1'b1) flag = 1;
            64'h9C: score.check("blt_out", PCW, Result === 5);
            64'hAC: if ((Result <= 64'hB) !== 1'b1) flag = 1;
            64'hB8: score.check("bge_out", PCW, Result === -64'sd6);
            64'hC8: if ((Result <= 4) !== 1'b1) flag = 1;
            64'hD4: score.check("bltu_out", PCW, Result === (SIGN_BIT + 64'd1));
            64'hE4: if ((Result <= 5) !== 1'b1) flag = 1;
            64'hF0: score.check("bgeu_out", PCW, Result === 0);
            64'h100: if ((Result <= 5) !== 1'b1) flag = 1;
            64'h10C: score.check("bne_out", PCW, Result === 5);
            64'h11C: if ((Result <=2) !== 1'b1) flag = 1;
            64'h128: score.check("beq_out", PCW, Result === 4);

            64'h130 : begin
                $display("JALR executed the skipped instruction at PC 0x130");
                flag = 1;
            end

            64'h134: score.check("jalr", PCW, Result === 64'h130);

            // word_cases in Output/rv64i_test.s
            64'h1b0: score.check("addw", PCW, uut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                         uut.rvcpu.dp.w.wb.rd === 5'd5 && Result === 64'd0);
            64'h1b4: score.check("addiw", PCW, uut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                         uut.rvcpu.dp.w.wb.rd === 5'd5 && Result === 64'h0000_0000_7fff_ffff);
            64'h1b8: score.check("addiw", PCW, uut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                         uut.rvcpu.dp.w.wb.rd === 5'd5 && Result === 64'hffff_ffff_8000_0000);
            64'h1bc: score.check("addw", PCW, uut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                         uut.rvcpu.dp.w.wb.rd === 5'd5 && Result === 64'hffff_ffff_8000_0010);
            64'h1c0: score.check("subw", PCW, uut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                         uut.rvcpu.dp.w.wb.rd === 5'd5 && Result === 64'h0000_0000_7fff_fff0);
            64'h1c8: score.check("sllw", PCW, uut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                         uut.rvcpu.dp.w.wb.rd === 5'd5 && Result === 64'd16);
            64'h1cc: score.check("srlw", PCW, uut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                         uut.rvcpu.dp.w.wb.rd === 5'd5 && Result === 64'd1);
            64'h1d0: score.check("sraw", PCW, uut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                         uut.rvcpu.dp.w.wb.rd === 5'd5 && Result === 64'hffff_ffff_ffff_ffff);
            64'h1d4: score.check("slliw", PCW, uut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                         uut.rvcpu.dp.w.wb.rd === 5'd5 && Result === 64'hffff_ffff_fe00_0000);
            64'h1d8: score.check("srliw", PCW, uut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                         uut.rvcpu.dp.w.wb.rd === 5'd5 && Result === 64'h0000_0000_0800_0000);
            64'h1dc: score.check("sraiw", PCW, uut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                         uut.rvcpu.dp.w.wb.rd === 5'd5 && Result === 64'hffff_ffff_f800_0000);

            64'h1e4: score.check("ld", PCW, uut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                         uut.rvcpu.dp.w.wb.rd === 5'd5 && Result === 64'h0000_0010_ffff_ff81);
            64'h1e8: score.check("lwu", PCW, uut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                         uut.rvcpu.dp.w.wb.rd === 5'd5 && Result === 64'h0000_0000_ffff_ff81);

            64'h1f0: score.check("sd low word", PCW, uut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                         uut.rvcpu.dp.w.wb.rd === 5'd5 && Result === 64'h0000_0000_8000_0000);
            64'h1f4: score.check("sd high word", PCW, uut.rvcpu.dp.w.wb.reg_write === 1'b1 &&
                         uut.rvcpu.dp.w.wb.rd === 5'd5 && Result === 64'h0000_0000_ffff_ffff);
            64'h138: begin
                jal_visits = jal_visits + 1;
                score.check("jal", PCW, Result === 64'h13C, jal_visits == 1);
            end

            default: ;
        endcase
        if (jal_visits == 2 || flag == 1) begin
            passed = (score.errors == 0 && flag == 0 && score.checked == EXPECTED_CHECKS);
            done = 1;
        end
    end
endmodule
