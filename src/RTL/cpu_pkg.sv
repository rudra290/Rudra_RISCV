`timescale 1ns/1ns
package cpu_pkg;
    parameter int XLEN = 64;
    typedef logic [XLEN-1:0] xword_t;
    typedef logic [4:0] reg_id_t;
    typedef logic [2:0] funct3_t;
    typedef logic [5:0] funct6_t;

    typedef enum logic [6:0] {
        FUNCT7_BASE = 7'h00, FUNCT7_MULDIV = 7'h01
    } funct7_t;
    typedef enum logic [1:0] {
        PRIV_U = 2'b00, PRIV_S = 2'b01, PRIV_M = 2'b11
    } privilege_mode_t;
    typedef enum logic [11:0] {
        CSR_SSTATUS = 12'h100, CSR_SIE = 12'h104, CSR_STVEC = 12'h105,
        CSR_SEPC = 12'h141, CSR_SCAUSE = 12'h142, CSR_STVAL = 12'h143,
        CSR_SIP = 12'h144, CSR_SATP = 12'h180,
        CSR_MSTATUS = 12'h300, CSR_MISA = 12'h301, CSR_MEDELEG = 12'h302,
        CSR_MIDELEG = 12'h303, CSR_MIE = 12'h304, CSR_MTVEC = 12'h305,
        CSR_MEPC = 12'h341, CSR_MCAUSE = 12'h342, CSR_MTVAL = 12'h343,
        CSR_MIP = 12'h344
    } csr_addr_t;

    typedef enum logic [6:0] {
        LOAD = 7'h03, OP_IMM = 7'h13, AUIPC = 7'h17, OP_IMM_W = 7'h1b,
        STORE = 7'h23, OP = 7'h33, LUI = 7'h37, OP_W = 7'h3b,
        BRANCH = 7'h63, JALR = 7'h67, JAL = 7'h6f
    } opcode_t;
    typedef enum logic [3:0] {
        ALU_ADD, ALU_SUB, ALU_AND, ALU_OR, ALU_XOR, ALU_SLT, ALU_SLTU,
        ALU_SLL, ALU_SRL, ALU_SRA
    } alu_fn_t;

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
        logic reg_write, mem_write, jump, jalr, branch_en, alu_src, word_op, upper_imm_only;
        logic [1:0] result_src;
        alu_fn_t alu_fn;
        reg_id_t rs1, rs2, rd;
        funct3_t funct3;
        xword_t a, b, imm, upper_imm, pc, pc4;
    } execute_t;

    typedef struct packed {
        logic reg_write;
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
