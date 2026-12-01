`timescale 1ns/1ns
package cpu_pkg;
    parameter int XLEN = 64;
    typedef logic [XLEN-1:0] xword_t;
    typedef logic [4:0] reg_id_t;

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
            logic [6:0] funct7;
            reg_id_t rs2, rs1;
            logic [2:0] funct3;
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
        logic [2:0] funct3;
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
        logic [2:0] funct3;
    } memory_t;

    typedef struct packed {
        wb_data_t wb;
        xword_t load_data;
    } writeback_t;
endpackage
