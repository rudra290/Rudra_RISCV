`timescale 1 ns/1 ns

module tb_rv64i(output reg done, output reg passed);

// registers to send data
reg clk;
reg reset;
reg Ext_MemWrite;
reg [63:0] Ext_WriteData, Ext_DataAdr;

// Wire Ouputs from Instantiated Modules
wire [63:0] WriteData, DataAdr, ReadData;
wire MemWrite;
wire [63:0] PCW, Result, DataAdrW, WriteDataW;

// Initialize Top Module
pl_riscv_cpu uut (clk, reset, Ext_MemWrite, Ext_WriteData, Ext_DataAdr, MemWrite, WriteData, DataAdr, ReadData, PCW, Result, DataAdrW, WriteDataW);

localparam [63:0] SIGN_BIT = 64'h8000_0000_0000_0000;
localparam [63:0] MEM_BASE = 64'hffff_ffff_8000_0000;
localparam integer EXPECTED_CHECKS = 53;
integer jal_visits = 0;
integer fault_instrs = 0, i = 0, flag = 0;

// Test the RISC-V processor:

localparam ADDI_x0  =   64'h8;
localparam ADDI     =   64'h10;
localparam SLLI     =   64'h14;
localparam SLTI     =   64'h18;
localparam SLTIU    =   64'h1C;
localparam XORI     =   64'h20;
localparam SRLI     =   64'h24;
localparam SRAI     =   64'h28;
localparam ORI      =   64'h2C;
localparam ANDI     =   64'h30;

localparam ADD      =   64'h34;
localparam SUB      =   64'h38;
localparam SLL      =   64'h3C;
localparam SLT      =   64'h40;
localparam SLTU     =   64'h44;
localparam XOR      =   64'h48;
localparam SRL      =   64'h4C;
localparam SRA      =   64'h50;
localparam OR       =   64'h54;
localparam AND      =   64'h58;

localparam LUI      =   64'h5C;
localparam AUIPC    =   64'h60;

localparam SB       =   64'h64;
localparam SH       =   64'h68;
localparam SW       =   64'h6C;

localparam LB       =   64'h70;
localparam LH       =   64'h74;
localparam LW       =   64'h78;
localparam LBU      =   64'h7C;
localparam LHU      =   64'h80;

localparam BLT_IN   =   64'h90;
localparam BLT_OUT  =   64'h9C;

localparam BGE_IN   =   64'hAC;
localparam BGE_OUT  =   64'hB8;

localparam BLTU_IN  =   64'hC8;
localparam BLTU_OUT =   64'hD4;

localparam BGEU_IN  =   64'hE4;
localparam BGEU_OUT =   64'hF0;

localparam BNE_IN   =   64'h100;
localparam BNE_OUT  =   64'h10C;

localparam BEQ_IN   =   64'h11C;
localparam BEQ_OUT  =   64'h128;

localparam JALR     =   64'h134;
localparam JAL      =   64'h138;

// generate clock to sequence tests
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
    reset = 0;
end

task automatic check_x5(input string mnemonic, input [63:0] expected);
    i = i + 1;
    if (uut.rvcpu.dp.RegWriteW !== 1'b1 || uut.rvcpu.dp.RdW !== 5'd5 ||
        Result !== expected) begin
        fault_instrs = fault_instrs + 1;
        $display("FAIL %s PC=%h RegWrite=%b rd=%d result=%h expected x5=%h",
                 mnemonic, PCW, uut.rvcpu.dp.RegWriteW, uut.rvcpu.dp.RdW, Result, expected);
    end else
        $display("PASS %s PC=%h x5=%h", mnemonic, PCW, Result);
endtask

always @(negedge clk) if (!done) begin
    case(PCW)
        ADDI_x0 : begin
            i = i + 1'b1;
            if(Result === -64'sd3)  $display("1. addi implementation is correct for x0 ");
            else begin
                $display("1. addi implementation for x0 is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        ADDI    : begin
            i = i + 1'b1;
            if(Result === 9) $display("2. addi implementation is correct ");
            else begin
                $display("2. addi implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        SLLI    : begin
            i = i + 1'b1;
            if(Result === SIGN_BIT) $display("3. slli implementation is correct ");
            else begin
                $display("3. slli implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        SLTI    : begin
            i = i + 1'b1;
            if(Result === 64'd1) $display("4. slti implementation is correct ");
            else begin
                $display("4. slti implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        SLTIU    : begin
            i = i + 1'b1;
            if(Result === 1) $display("5. sltiu implementation is correct ");
            else begin
                $display("5. sltiu implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        XORI    : begin
            i = i + 1'b1;
            if(Result === (SIGN_BIT | 64'd18)) $display("6. xori implementation is correct ");
            else begin
                $display("6. xori implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        SRLI    : begin
            i = i + 1'b1;
            if(Result === 64'd1) $display("7. srli implementation is correct ");
            else begin
                $display("7. srli implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        SRAI    : begin
            i = i + 1'b1;
            if(Result === 64'hffff_ffff_8000_0000) $display("8. srai implementation is correct ");
            else begin
                $display("8. srai implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        ORI    : begin
            i = i + 1'b1;
            if(Result === -64'sd1) $display("9. ori implementation is correct ");
            else begin
                $display("9. ori implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        ANDI    : begin
            i = i + 1'b1;
            if(Result === 1) $display("10. andi implementation is correct");
            else begin
                $display("10. andi implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        ADD    : begin
            i = i + 1'b1;
            if(Result === (SIGN_BIT + 64'd127)) $display("11. add implementation is correct ");
            else begin
                $display("11. add implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        SUB    : begin
            i = i + 1'b1;
            if(Result === (SIGN_BIT - 64'd127)) $display("12. sub implementation is correct ");
            else begin
                $display("12. sub implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end


        SLL    : begin
            i = i + 1'b1;
            if(Result === SIGN_BIT) $display("13. sll implementation is correct ");
            else begin
                $display("13. sll implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        SLT    : begin
            i = i + 1'b1;
            if(Result === 64'd1) $display("14. slt implementation is correct ");
            else begin
                $display("14. slt implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        SLTU    : begin
            i = i + 1'b1;
            if(Result === 64'd0) $display("15. sltu implementation is correct ");
            else begin
                $display("15. sltu implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        XOR    : begin
            i = i + 1'b1;
            if(Result === 64'h7fff_ffff_ffff_fffd) $display("16. xor implementation is correct ");
            else begin
                $display("16. xor implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        SRL    : begin
            i = i + 1'b1;
            if(Result === 64'd1) $display("17. srl implementation is correct ");
            else begin
                $display("17. srl implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        SRA    : begin
            i = i + 1'b1;
            if(Result === -64'sd1) $display("18. sra implementation is correct ");
            else begin
                $display("18. sra implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        OR    : begin
            i = i + 1'b1;
            if(Result === (SIGN_BIT | 64'd127)) $display("19. or implementation is correct ");
            else begin
                $display("19. or implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        AND    : begin
            i = i + 1'b1;
            if(Result === SIGN_BIT) $display("20. and implementation is correct ");
            else begin
                $display("20. and implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        LUI    : begin
            i = i + 1'b1;
            if(Result === MEM_BASE) $display("21. lui implementation is correct ");
            else begin
                $display("21. lui implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        AUIPC    : begin
            i = i + 1'b1;
            if(Result === (MEM_BASE + 64'h60)) $display("22. auipc implementation is correct ");
            else begin
                $display("22. auipc implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end


        SB      : begin
            i = i + 1'b1;
            if(Result === (MEM_BASE + 64'd33) && WriteDataW === -64'sd3)
                $display("23. sb implementation is correct");
            else begin
                $display("23. sb implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        SH      : begin
            i = i + 1'b1;
            if(Result === (MEM_BASE + 64'd38) && WriteDataW === -64'sd3)
                $display("24. sh implementation is correct");
            else begin
                $display("24. sh implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        SW      : begin
            i = i + 1'b1;
            if(Result === (MEM_BASE + 64'd40) && WriteDataW === (SIGN_BIT - 64'd127))
                $display("25. sw implementation is correct");
            else begin
                $display("25. sw implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        LB      : begin
            i = i + 1'b1;
            if(DataAdrW === (MEM_BASE + 64'd33) & Result === -64'sd3) $display ("26. lb implementation is correct");
            else begin
                $display("26. lb implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        LH      : begin
            i = i + 1'b1;
            if(DataAdrW === (MEM_BASE + 64'd38) & Result === -64'sd3 ) $display ("27. lh implementation is correct");
            else begin
                $display("27. lh implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        LW      : begin
            i = i + 1'b1;
            if(DataAdrW === (MEM_BASE + 64'd40) & Result === -64'sd127) $display ("28. lw implementation is correct");
            else begin
                $display("28. lw implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        LBU      : begin
            i = i + 1'b1;
            if(DataAdrW === (MEM_BASE + 64'd33) & Result === 64'hfd) $display ("29. lbu implementation is correct");
            else begin
                $display("29. lbu implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        LHU     : begin
            i = i + 1'b1;
            if(DataAdrW === (MEM_BASE + 64'd38) & Result === 64'h0000FFFD) $display ("30. lhu implementation is correct");
            else begin
                $display("30. lhu implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        BLT_IN : begin
            if(Result <= 64'hA) $display("31. blt is executing");
            else begin
                $display("blt struck in loop");
                flag = 1;
            end
        end

        BLT_OUT : begin
            i = i + 1'b1;
            if(Result === 5) $display("31. blt implementation is correct ");
            else begin
                $display("31. blt implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        BGE_IN : begin
            if(Result <= 64'hB) $display("32. bge is executing");
            else begin
                $display("bge struck in loop");
                flag = 1;
            end
        end

        BGE_OUT : begin
            i = i + 1'b1;
            if(Result === -64'sd6) $display("32. bge implementation is correct");
            else begin
                $display("32. bge implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        BLTU_IN : begin
            if(Result <= 4) $display("33. bltu is executing");
            else begin
                $display("bltu struck in loop");
                flag = 1;
            end
        end

        BLTU_OUT : begin
            i = i + 1'b1;
            if(Result === (SIGN_BIT + 64'd1)) $display("33. bltu implementation is correct ");
            else begin
                $display("33. bltu implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        BGEU_IN : begin
            if(Result <= 5) $display("34. bgeu is executing");
            else begin
                $display("bgeu struck in loop");
                flag = 1;
            end
        end

        BGEU_OUT : begin
            i = i + 1'b1;
            if(Result === 0) $display("34. bgeu implementation is correct ");
            else begin
                $display("34. bgeu implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        BNE_IN : begin
            if(Result <= 5) $display("35. bne is executing");
            else begin
                $display("bne struck in loop");
                flag = 1;
            end
        end

        BNE_OUT : begin
            i = i + 1'b1;
            if(Result === 5) $display("35. bne implementation is correct ");
            else begin
                $display("35. bne implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        BEQ_IN : begin
            if(Result <=2) $display("36. beq is executing");
            else begin
                $display("beq struck in loop");
                flag = 1;
            end
        end

        BEQ_OUT : begin
            i = i + 1'b1;
            if(Result === 4) $display("36. beq implementation is correct ");
            else begin
                $display("36. beq implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        64'h130 : begin
            $display("JALR executed the skipped instruction at PC 0x130");
            flag = 1;
        end

        JALR     : begin
            i = i + 1'b1;
            if (Result === 64'h130) $display("37. jalr implementation is correct ");
            else begin
                $display("37. jalr implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

        // word_cases in Output/rv64i_test.s
        64'h1b0: check_x5("addw",  64'd0);
        64'h1b4: check_x5("addiw", 64'h0000_0000_7fff_ffff);
        64'h1b8: check_x5("addiw", 64'hffff_ffff_8000_0000);
        64'h1bc: check_x5("addw",  64'hffff_ffff_8000_0010);
        64'h1c0: check_x5("subw",  64'h0000_0000_7fff_fff0);
        64'h1c8: check_x5("sllw",  64'd16);
        64'h1cc: check_x5("srlw",  64'd1);
        64'h1d0: check_x5("sraw",  64'hffff_ffff_ffff_ffff);
        64'h1d4: check_x5("slliw", 64'hffff_ffff_fe00_0000);
        64'h1d8: check_x5("srliw", 64'h0000_0000_0800_0000);
        64'h1dc: check_x5("sraiw", 64'hffff_ffff_f800_0000);

        64'h1e4: check_x5("ld",  64'h0000_0010_ffff_ff81);
        64'h1e8: check_x5("lwu", 64'h0000_0000_ffff_ff81);

        64'h1f0: check_x5("sd low word",  64'h0000_0000_8000_0000);
        64'h1f4: check_x5("sd high word", 64'h0000_0000_ffff_ffff);

        JAL     : begin
            jal_visits = jal_visits + 1;
            if (jal_visits == 1) i = i + 1;
            if (Result === 64'h13C ) $display("38. jal implementation is correct ");
            else begin
                $display("38. jal implementation is incorrect");
                fault_instrs = fault_instrs + 1'b1;
            end
        end

    endcase
    if (jal_visits == 2 || flag == 1) begin
        passed = (fault_instrs == 0 && flag == 0 && i == EXPECTED_CHECKS);
        done = 1;
    end
end
endmodule
