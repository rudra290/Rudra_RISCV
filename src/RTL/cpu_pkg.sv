// SPDX-FileCopyrightText: 2026 Rudra Patel
// SPDX-License-Identifier: BSD-3-Clause

`timescale 1ns/1ns
package cpu_pkg;
    parameter int XLEN = 64;
    typedef logic [XLEN-1:0] xword_t;
    localparam int PROGRAM_ROM_WORDS = 512;
    localparam xword_t BOOT_PC = xword_t'(4 * PROGRAM_ROM_WORDS);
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
    // Synchronous, level-sensitive platform interrupt lines.
    typedef struct packed {
        logic machine_external, machine_software, machine_timer;
        logic supervisor_external, supervisor_timer;
    } irq_inputs_t;

    typedef enum logic [1:0] {MODE_KEEP, MODE_TRAP, MODE_MRET, MODE_SRET} mode_action_t;

    typedef enum logic [11:0] {
        CSR_FFLAGS = 12'h001, CSR_FRM = 12'h002, CSR_FCSR = 12'h003,
        CSR_SSTATUS = 12'h100, CSR_SIE = 12'h104, CSR_STVEC = 12'h105,
        CSR_SSCRATCH = 12'h140, CSR_SEPC = 12'h141, CSR_SCAUSE = 12'h142, CSR_STVAL = 12'h143,
        CSR_SIP = 12'h144, CSR_SATP = 12'h180,
        CSR_MSTATUS = 12'h300, CSR_MISA = 12'h301, CSR_MEDELEG = 12'h302,
        CSR_MIDELEG = 12'h303, CSR_MIE = 12'h304, CSR_MTVEC = 12'h305,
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
        FP_MINMAX, FP_COMPARE, FP_CLASS, FP_TO_INT, FP_FROM_INT, FP_DIV, FP_SQRT
    } fp_op_t;

    function automatic logic fp_fused(input fp_op_t op);
        return op inside {FP_MADD, FP_MSUB, FP_NMSUB, FP_NMADD};
    endfunction

    function automatic logic fp_iterative(input fp_op_t op);
        return op inside {FP_DIV, FP_SQRT};
    endfunction

    function automatic logic fp_computes(input fp_op_t op);
        return op inside {FP_ADD, FP_SUB, FP_MUL, FP_TO_INT, FP_FROM_INT} || fp_fused(op) || fp_iterative(op);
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
        instr_t instr;
        xword_t pc, pc4;
    } fetch_t;

    typedef struct packed {
        csr_op_t csr_op;
        logic muldiv;
        fp_op_t fp_op;
        logic fp_write;
        logic [31:0] raw_instr;
        logic reg_write, mem_write, jump, jalr, branch_en, alu_src, word_op, upper_imm_only;
        logic [1:0] result_src;
        alu_fn_t alu_fn;
        reg_tag_t rs1, rs2, rs3;
        logic [31:0] c;
        reg_id_t rd;
        funct3_t funct3;
        xword_t a, b, imm, upper_imm, pc, pc4;
    } execute_t;

    typedef struct packed {
        logic reg_write, fp_write;
        logic [1:0] result_src;
        reg_id_t rd;
        xword_t alu, store_data, pc4, pc, upper_result;
    } wb_data_t;

    typedef struct packed {
        wb_data_t wb;
        logic mem_write;
        funct3_t funct3;
    } memory_t;

    typedef struct packed {
        wb_data_t wb;
        xword_t load_data;
    } writeback_t;
endpackage
