# Checkpoints

Project roadmap and milestone tracker for **Rudra_RISCV** (a 5-stage pipelined 64-bit RISC-V processor).

---

## Completed

- [x] **Directory structure of the project**
  - Organized the repository into clean functional boundaries:
    - `src/RTL/` — SystemVerilog package (`cpu_pkg.sv`), top-level CPU (`riscv_cpu.sv`, `pl_riscv_cpu.sv`), shared modules under `common/`, and pipeline stages under `stage1/` through `stage5/`, with `rtl.f`.
    - `src/TB/` — SystemVerilog simulation testbenches (`tb_rv64i.sv`, `tb_rv64m.sv`, `tb_privileged.sv`, `tb_machine.sv`, `tb_supervisor.sv`, etc.) and `tb.f`.
    - `script/` & root runners — Python automation (`run.py`, `setup.py`, `script/sim.py`, `script/tools.py`).
    - `Docs/` & `Output/` — RISC-V specifications/cheat sheets and generated assembly, hex images, and VCD waveforms.

- [x] **SystemVerilog (SV) transformation**
  - Migrated the RTL and testbenches to `.sv`, with no Verilog `.v` sources remaining under `src/RTL/` or `src/TB/`.
  - Added shared opcode, `funct3`/`funct7`, ALU-control, privilege-mode, and CSR-address types in `src/RTL/cpu_pkg.sv`.
  - Replaced Verilog nets and procedural blocks with `logic`, `always_comb`, and `always_ff`; packed structs carry the inter-stage pipeline data.
  - Verified warning-free RTL lint with Verilator using `cd src/RTL && verilator --lint-only --sv -Wall --top-module pl_riscv_cpu -f rtl.f`.

- [x] **Python test environment**
  - Set up a `uv`-managed Python environment (`pyproject.toml`, `uv.lock`, `setup.py`) with a CLI entrypoint (`run.py` / `uv run sim <ISA>`).
  - Supports ISA-selector parsing (e.g., `RV64I`, `RV64M`, `RV64IM`, `RV64IMAC_Zicsr`), automated Verilator compilation/simulation, summary reporting in `results.txt`, and VCD waveform generation under `Output/`.

- [x] **RV32I to RV64I**
  - Widened the datapath, ALU, pipeline registers, and 32-entry register file (`src/RTL/stage2/reg_file.sv`) to 64 bits (`WIDTH = 64`).
  - Updated shift logic in `src/RTL/stage3/alu.sv` to use 6-bit shift amounts (`SHAMT_BITS = $clog2(WIDTH)`).
  - Added 64-bit load/store support (`LD`, `SD`, `LWU`) in `src/RTL/stage2/main_decoder.sv` and `src/RTL/stage4/data_mem.sv`.
  - Verified against `src/TB/tb_rv64i.sv` (`53/53` integer execution checks passing).

- [x] **Add extra instructions for RV64I which are not present in RV32I**
  - Implemented RV64I 32-bit word (`*W`) arithmetic and shift instructions: `ADDIW`, `SLLIW`, `SRLIW`, `SRAIW`, `ADDW`, `SUBW`, `SLLW`, `SRLW`, `SRAW`.
  - Added opcode decode for `OP-IMM-32` (`7'b0011011`) and `OP-32` (`7'b0111011`) in `src/RTL/stage2/main_decoder.sv` and `word_op` 32-bit execution with sign-extension to 64 bits in `src/RTL/stage3/alu.sv`.
  - Added RV64I memory instructions (`LD`, `SD`, `LWU`).

- [x] **Control and status registers (Zicsr)**
  - Implemented all six instructions, 21 CSR addresses and M/S/U access checks. Access checks use the current hardware privilege mode.
  - Run `uv run sim RV64Zicsr` for the bank and pipeline checks. See [the CSR implementation contract](Docs/CSR.md) for the register map and privilege boundary.

- [x] **Machine, supervisor and user modes with Bare addressing**
  - Reset in M, enter traps in M/S, return to M/S/U, and enforce SYSTEM and CSR privilege checks in execute.
  - Implement ECALL, EBREAK, MRET, SRET, immediate-resume WFI, Bare SFENCE.VMA and software/timer/external interrupt delivery with delegation.
  - Run `uv run sim MODES` for the existing machine/supervisor cases and a directed three-mode program with 20 verified trap entries. Integer illegal-encoding and misaligned-address exceptions are outside this milestone.

- [x] **M extension (RV64M)**
  - Implemented all 13 register-register multiply, divide and remainder instructions, including signed/unsigned high products, division edge cases and sign-extended word results.
  - Execute holds the instruction during modified Booth multiplication with Dadda reduction (nine stall cycles, five for MULW) or restoring division and forwards the completed result through the memory stage. An interrupt discards partial work and saves the instruction PC for retry.
  - Run `uv run sim RV64M` for 34 writeback checks and a load/divide/store sequence interrupted by reset and a machine software interrupt.

- [x] **Compressed integer instructions (RV64C)**
  - Expand all 33 compressed integer instruction forms into the existing 32-bit decoder. Fetch supports mixed instruction lengths and trap returns preserve halfword addresses.
  - Run `uv run sim RV64C` for the mixed-width program and its store and trap checks.

---

## Upcoming

- [ ] **Floating-Point Unit for F extension (RV64F)**
  - Add a 32-entry floating-point register file (`f0`–`f31`, NaN-boxed 32-bit values in 64-bit registers when paired with `D` or stored as 32-bit for `F`-only) and `fcsr` (`frm` rounding mode + `fflags` exception flags: `NV`, `DZ`, `OF`, `UF`, `NX`).
  - Implement IEEE-754 single-precision FPU datapath and decode support (`src/RTL/stage2/main_decoder.sv` / FP decoder):
    - Load/Store: `FLW`, `FSW` (`opcode = 7'b0000111` / `7'b0100111`, `funct3 = 3'b010`).
    - Fused Multiply-Add: `FMADD.S`, `FMSUB.S`, `FNMSUB.S`, `FNMADD.S`.
    - Arithmetic & Sqrt: `FADD.S`, `FSUB.S`, `FMUL.S`, `FDIV.S`, `FSQRT.S`.
    - Sign-injection, Min/Max, Compare, Classify: `FSGNJ.S`, `FSGNJN.S`, `FSGNJX.S`, `FMIN.S`, `FMAX.S`, `FEQ.S`, `FLT.S`, `FLE.S`, `FCLASS.S`.
    - Int ↔ Float conversions & moves (RV64F): `FCVT.W.S`, `FCVT.WU.S`, `FCVT.L.S`, `FCVT.LU.S`, `FCVT.S.W`, `FCVT.S.WU`, `FCVT.S.L`, `FCVT.S.LU`, `FMV.X.W`, `FMV.W.X`.
  - Integrate multi-cycle FPU latency/stall signals with `src/RTL/hazards_unit.sv` and add an `RV64F` testbench (`src/TB/tb_rv64f.sv`) wired into `script/sim.py`.
