# Checkpoints

Project roadmap and milestone tracker for **Rudra_RISCV** (a 5-stage pipelined 64-bit RISC-V processor).

---

## Completed

- [x] **Directory structure of the project**
  - Organized the repository into clean functional boundaries:
    - `src/RTL/` — Top-level CPU (`riscv_cpu.v`, `pl_riscv_cpu.v`), memories (`instr_mem.v`, `data_mem.v`), file list (`rtl.f`), and modular pipeline components under `src/RTL/components/` (fetch/decode/execute/memory/writeback stages, pipeline registers `pl_reg_*`, `hazards_unit.v`, `branching_unit.v`, `alu.v`, `main_decoder.v`, `alu_decoder.v`, `imm_extend.v`, `reg_file.v`).
    - `src/TB/` — Simulation testbenches (`tb_rv64i.v`, `tb_rv64m.v`, `tb_privileged.v`, `tb_machine.v`, `tb_supervisor.v`, etc.) and `tb.f`.
    - `script/` & root runners — Python automation (`run.py`, `setup.py`, `script/sim.py`, `script/tools.py`).
    - `Docs/` & `Output/` — RISC-V specifications/cheat sheets and generated assembly, hex images, and VCD waveforms.

- [x] **Python test environment**
  - Set up a `uv`-managed Python environment (`pyproject.toml`, `uv.lock`, `setup.py`) with a CLI entrypoint (`run.py` / `uv run sim <ISA>`).
  - Supports ISA-selector parsing (e.g., `RV64I`, `RV64M`, `RV64IM`, `RV64IMAC_Zicsr`), automated Verilator compilation/simulation, summary reporting in `results.txt`, and VCD waveform generation under `Output/`.

- [x] **RV32I to RV64I**
  - Widened the datapath, ALU, pipeline registers, and 32-entry register file (`reg_file.v`) to 64 bits (`WIDTH = 64`).
  - Updated shift logic in `alu.v` to use 6-bit shift amounts (`SHAMT_BITS = $clog2(WIDTH)`).
  - Added 64-bit load/store support (`LD`, `SD`, `LWU`) in `main_decoder.v` and `data_mem.v`.
  - Verified against `src/TB/tb_rv64i.v` (`53/53` integer execution checks passing).

- [x] **Add extra instructions for RV64I which are not present in RV32I**
  - Implemented RV64I 32-bit word (`*W`) arithmetic and shift instructions: `ADDIW`, `SLLIW`, `SRLIW`, `SRAIW`, `ADDW`, `SUBW`, `SLLW`, `SRLW`, `SRAW`.
  - Added opcode decode for `OP-IMM-32` (`7'b0011011`) and `OP-32` (`7'b0111011`) in `main_decoder.v` and `word_op` 32-bit execution with sign-extension to 64 bits in `alu.v`.
  - Added RV64I memory instructions (`LD`, `SD`, `LWU`).

---

## Upcoming

- [ ] **Modes [Machine mode, Supervisor mode, User mode]**
  - Implement the RISC-V Privileged Architecture supporting **M-mode**, **S-mode**, and **U-mode** transitions and privilege checks.
  - Add a **CSR (Control and Status Register) unit** and `Zicsr` instructions (`CSRRW`, `CSRRS`, `CSRRC`, `CSRRWI`, `CSRRSI`, `CSRRCI`), including core CSRs (`mstatus`, `misa`, `medeleg`, `mideleg`, `mie`, `mtvec`, `mepc`, `mcause`, `mtval`, `mip`, and Supervisor equivalents `sstatus`, `sie`, `stvec`, `sepc`, `scause`, `stval`, `sip`, `satp`).
  - Implement trap/exception/interrupt handling, pipeline flush/redirect on traps, and privileged instructions (`ECALL`, `EBREAK`, `MRET`, `SRET`, `WFI`, `SFENCE.VMA`).
  - Wire up and verify against the privileged testbenches in `src/TB/` (`tb_privileged.v`, `tb_machine.v`, `tb_supervisor.v`, etc.).

- [ ] **SystemVerilog (SV) transformation**
  - Migrate RTL sources (`src/RTL/*.v` and `src/RTL/components/*.v`) from Verilog-2001 to SystemVerilog (`.sv`) to improve readability, type safety, and maintainability as the core grows.
  - Introduce shared packages (`package`) for opcodes, `funct3`/`funct7` encodings, ALU control enums (`enum`), privilege modes, and CSR addresses.
  - Replace plain `reg`/`wire` and `always @(*)` / `always @(posedge clk)` blocks with `logic`, `always_comb`, and `always_ff`.
  - Group inter-stage signals into `struct packed` pipeline bundles (`F->D`, `D->E`, `E->M`, `M->W`) and use `interface`/`modport` where beneficial.
  - Resolve existing Verilator lint warnings so `--lint-only -Wall` passes cleanly without `-Wno-fatal`.

- [ ] **M extension (RV64M)**
  - Implement the 13 integer multiply/divide instructions:
    - 64-bit: `MUL`, `MULH`, `MULHSU`, `MULHU`, `DIV`, `DIVU`, `REM`, `REMU` (`opcode = 7'b0110011`, `funct7 = 7'b0000001`).
    - 32-bit word (`*W`, sign-extended to 64 bits): `MULW`, `DIVW`, `DIVUW`, `REMW`, `REMUW` (`opcode = 7'b0111011`, `funct7 = 7'b0000001`).
  - Handle RISC-V division edge cases (divide-by-zero returning `-1` / dividend, signed `INT_MIN / -1` overflow) and integrate stall/ready handshaking with `hazards_unit.v` if implemented as a multi-cycle unit.
  - Update `main_decoder.v` and `alu_decoder.v` to decode `funct7 = 7'b0000001` and pass `uv run sim RV64M` (`src/TB/tb_rv64m.v`, currently `3/34` checks passing).

- [ ] **Floating-Point Unit for F extension (RV64F)**
  - Add a 32-entry floating-point register file (`f0`–`f31`, NaN-boxed 32-bit values in 64-bit registers when paired with `D` or stored as 32-bit for `F`-only) and `fcsr` (`frm` rounding mode + `fflags` exception flags: `NV`, `DZ`, `OF`, `UF`, `NX`).
  - Implement IEEE-754 single-precision FPU datapath and decode support (`main_decoder.v` / FP decoder):
    - Load/Store: `FLW`, `FSW` (`opcode = 7'b0000111` / `7'b0100111`, `funct3 = 3'b010`).
    - Fused Multiply-Add: `FMADD.S`, `FMSUB.S`, `FNMSUB.S`, `FNMADD.S`.
    - Arithmetic & Sqrt: `FADD.S`, `FSUB.S`, `FMUL.S`, `FDIV.S`, `FSQRT.S`.
    - Sign-injection, Min/Max, Compare, Classify: `FSGNJ.S`, `FSGNJN.S`, `FSGNJX.S`, `FMIN.S`, `FMAX.S`, `FEQ.S`, `FLT.S`, `FLE.S`, `FCLASS.S`.
    - Int ↔ Float conversions & moves (RV64F): `FCVT.W.S`, `FCVT.WU.S`, `FCVT.L.S`, `FCVT.LU.S`, `FCVT.S.W`, `FCVT.S.WU`, `FCVT.S.L`, `FCVT.S.LU`, `FMV.X.W`, `FMV.W.X`.
  - Integrate multi-cycle FPU latency/stall signals with `hazards_unit.v` and add an `RV64F` testbench (`src/TB/tb_rv64f.v`) wired into `script/sim.py`.
