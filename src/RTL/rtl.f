# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

# Compile from src/RTL
cpu_pkg.sv
tilelink/tl_pkg.sv
tilelink/tl_interconnect.sv
common/fifo.sv
memory/tl_mem_slave.sv
memory/instr_rom.sv
memory/data_ram64.sv
common/adder.sv
common/mux2.sv
common/mux3.sv
common/mux4.sv
stage1/reset_ff.sv
stage1/branch_predictor.sv
stage1/tl_ifetch_master.sv
stage1/instruction_aligner.sv
stage1/fetch_stage.sv
stage2/alu_decoder.sv
stage2/controller.sv
stage2/imm_extend.sv
stage2/main_decoder.sv
stage2/reg_file.sv
stage2/compressed_decoder.sv
stage2/decode_stage.sv
stage3/alu.sv
stage3/muldiv_unit.sv
stage3/fp_divsqrt.sv
stage3/fp_arith.sv
stage3/fp_compare.sv
stage3/branching_unit.sv
stage3/csr_unit.sv
stage3/execute_stage.sv
stage4/data_mem.sv
stage4/load_store_unit.sv
stage4/memory_stage.sv
stage5/writeback.sv
datapath.sv
hazards_unit.sv
pl_riscv_cpu.sv
riscv_cpu.sv
