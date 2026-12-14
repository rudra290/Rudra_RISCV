// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
package cpu_pkg;
    parameter int XLEN = 64;
    typedef logic [XLEN-1:0] xword_t;
    localparam int PROGRAM_ROM_WORDS = 512;
    localparam xword_t BOOT_PC = xword_t'(4 * PROGRAM_ROM_WORDS);
    localparam xword_t RAM_BASE = 64'h1000_0000;
    localparam int RAM_WORDS = 64;
    function automatic xword_t rom_limit(input logic unified);
        return BOOT_PC + (unified ? 64'd16 : 64'd8);
    endfunction
    function automatic logic in_ram(input xword_t address);
        return address >= RAM_BASE && address < RAM_BASE + 4*RAM_WORDS;
    endfunction
    typedef logic [4:0] reg_id_t;
    // Hazard comparisons include the bank. Only the all-zero tag denotes x0.
    typedef struct packed {logic fp; reg_id_t index;} reg_tag_t;
    typedef logic [2:0] funct3_t;
    typedef logic [5:0] funct6_t;

    typedef enum logic [6:0] {
        FUNCT7_BASE = 7'h00, FUNCT7_MULDIV = 7'h01
    } funct7_t;
    typedef enum logic [1:0] {
        PRIV_U = 2'b00, PRIV_S = 2'b01, PRIV_M = 2'b11
    } privilege_mode_t;
    // Machine controls for S-mode instructions, in mstatus[22:20] order.
    typedef struct packed {
        logic tsr, tw, tvm;
    } supervisor_traps_t;
    // Synchronous, level-sensitive platform interrupt lines.
    typedef struct packed {
        logic machine_external, machine_software, machine_timer;
        logic supervisor_external, supervisor_timer;
    } irq_inputs_t;

    typedef enum logic [1:0] {MODE_KEEP, MODE_TRAP, MODE_MRET, MODE_SRET} mode_action_t;

    typedef enum logic [11:0] {
        CSR_FFLAGS = 12'h001, CSR_FRM = 12'h002, CSR_FCSR = 12'h003,
        CSR_SSTATUS = 12'h100, CSR_SIE = 12'h104, CSR_STVEC = 12'h105,
        CSR_SCOUNTEREN = 12'h106, CSR_SENVCFG = 12'h10a,
        CSR_SSCRATCH = 12'h140, CSR_SEPC = 12'h141, CSR_SCAUSE = 12'h142, CSR_STVAL = 12'h143,
        CSR_SIP = 12'h144, CSR_SATP = 12'h180,
        CSR_MSTATUS = 12'h300, CSR_MISA = 12'h301, CSR_MEDELEG = 12'h302,
        CSR_MIDELEG = 12'h303, CSR_MIE = 12'h304, CSR_MTVEC = 12'h305,
        CSR_MCOUNTEREN = 12'h306, CSR_MENVCFG = 12'h30a,
        CSR_MSCRATCH = 12'h340, CSR_MEPC = 12'h341, CSR_MCAUSE = 12'h342, CSR_MTVAL = 12'h343,
        CSR_MIP = 12'h344, CSR_MHARTID = 12'hf14
    } csr_addr_t;

    typedef enum logic [6:0] {
        LOAD = 7'h03, OP_IMM = 7'h13, AUIPC = 7'h17, OP_IMM_W = 7'h1b,
        STORE = 7'h23, OP = 7'h33, LUI = 7'h37, OP_W = 7'h3b,
        LOAD_FP = 7'h07, STORE_FP = 7'h27, OP_FP = 7'h53,
        MADD = 7'h43, MSUB = 7'h47, NMSUB = 7'h4b, NMADD = 7'h4f,
        BRANCH = 7'h63, JALR = 7'h67, JAL = 7'h6f, SYSTEM = 7'h73
    } opcode_t;
    typedef enum logic [3:0] {
        ALU_ADD, ALU_SUB, ALU_AND, ALU_OR, ALU_XOR, ALU_SLT, ALU_SLTU,
        ALU_SLL, ALU_SRL, ALU_SRA
    } alu_fn_t;

    typedef enum logic [2:0] {
        CSR_NONE, CSR_WRITE, CSR_SET, CSR_CLEAR, CSR_RESERVED
    } csr_op_t;

    typedef enum logic [4:0] {
        FP_NONE, FP_UNSUPPORTED, FP_LOAD, FP_STORE, FP_TO_X, FP_FROM_X, FP_SIGN,
        FP_ADD, FP_SUB, FP_MUL, FP_MADD, FP_MSUB, FP_NMSUB, FP_NMADD,
        FP_MINMAX, FP_COMPARE, FP_CLASS, FP_TO_INT, FP_FROM_INT, FP_DIV, FP_SQRT, FP_CVT
    } fp_op_t;

    localparam xword_t QNAN_D = 64'h7ff8_0000_0000_0000;
    localparam xword_t QNAN_S = 64'hffff_ffff_7fc0_0000;

    function automatic xword_t box_s(input logic [31:0] bits);
        return {32'hffff_ffff, bits};
    endfunction

    function automatic xword_t fp_operand(input xword_t bits, input logic single_fmt);
        return single_fmt && !(&bits[63:32]) ? QNAN_S : bits;
    endfunction

    // Shared internal format. Subnormals have no hidden bit and use emin.
    typedef logic signed [12:0] fp_exp_t;
    typedef struct packed {
        logic sign, zero, inf, nan, snan;
        fp_exp_t exponent;
        logic [52:0] sig;
    } fp_value_t;

    function automatic fp_value_t unpack_fp(input xword_t bits, input logic dbl);
        fp_value_t v;
        logic [10:0] field;
        logic [51:0] fraction;
        logic special;
        field = dbl ? bits[62:52] : {3'b0, bits[30:23]};
        fraction = dbl ? bits[51:0] : {bits[22:0], 29'b0};
        special = field == (dbl ? 11'd2047 : 11'd255);
        v.sign = dbl ? bits[63] : bits[31];
        v.zero = field == 0 && fraction == 0;
        v.inf = special && fraction == 0;
        v.nan = special && fraction != 0;
        v.snan = v.nan && !fraction[51];
        v.exponent = (field == 0 ? 13'sd1 : fp_exp_t'(field)) - (dbl ? 13'sd1023 : 13'sd127);
        v.sig = {field != 0, fraction};
        return v;
    endfunction

    function automatic logic fp_fused(input fp_op_t op);
        return op inside {FP_MADD, FP_MSUB, FP_NMSUB, FP_NMADD};
    endfunction

    function automatic logic fp_iterative(input fp_op_t op);
        return op inside {FP_DIV, FP_SQRT};
    endfunction

    function automatic logic fp_computes(input fp_op_t op);
        return op inside {FP_ADD, FP_SUB, FP_MUL, FP_TO_INT, FP_FROM_INT, FP_CVT} || fp_fused(op) || fp_iterative(op);
    endfunction

    typedef union packed {
        logic [31:0] raw;
        struct packed {
            funct7_t funct7;
            reg_id_t rs2, rs1;
            funct3_t funct3;
            reg_id_t rd;
            opcode_t opcode;
        } r;
    } instr_t;

    typedef struct packed {
        csr_op_t csr_op;
        logic muldiv;
        fp_op_t fp_op;
        logic reg_write;
        logic [1:0] imm_src;
        logic alu_src, mem_write;
        logic [1:0] result_src;
        logic jump, jalr, branch_en;
    } decode_t;

    typedef struct packed {
        logic pred_taken;
        xword_t pred_target;
    } bpu_pred_t;

    typedef struct packed {
        logic valid;
        logic is_ctrl;
        logic is_branch;
        logic is_uncond;
        logic taken;
        xword_t pc;
        xword_t target;
    } bpu_update_t;

    typedef struct packed {
        logic fetch_fault, fault_upper;
        instr_t instr;
        xword_t pc, pc4;
        bpu_pred_t pred;
    } fetch_t;

    typedef struct packed {
        logic fetch_fault, fault_upper;
        csr_op_t csr_op;
        logic muldiv;
        fp_op_t fp_op;
        logic fp_write;
        logic [31:0] raw_instr;
        logic reg_write, mem_write, jump, jalr, branch_en, alu_src, word_op;
        logic [1:0] result_src;
        alu_fn_t alu_fn;
        reg_tag_t rs1, rs2, rs3;
        xword_t c;
        reg_id_t rd;
        funct3_t funct3;
        xword_t a, b, imm, pc, pc4;
        bpu_pred_t pred;
    } execute_t;

    typedef struct packed {
        logic reg_write, fp_write;
        logic [1:0] result_src;
        reg_id_t rd;
        xword_t alu, store_data, pc, link_or_upper;
    } wb_data_t;

    typedef struct packed {
        wb_data_t wb;
        logic mem_write;
        funct3_t funct3;
    } memory_t;

    typedef struct packed {
        logic valid, store;
        xword_t pc, address;
    } memory_fault_t;

    typedef struct packed {
        wb_data_t wb;
        xword_t load_data;
    } writeback_t;
endpackage
