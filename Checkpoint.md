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

- [x] **Optional RV64F state and data transfers**
  - Default-on hardware with runtime FS Off at reset, shared `mstatus.FS` / `sstatus.FS`, SD, `fcsr` aliases and 32 × 32-bit FP registers.
  - FLW, FSW, FMV.W.X, FMV.X.W and all three single-precision sign-injection forms use bank-aware forwarding and load-use checks.
  - Run `uv run sim RV64F` for both builds. See the [implementation and verification notes](Docs/RV64F.md).

- [x] **Pipelined FADD.S and FSUB.S**
  - Four stages handle all five rounding modes, dynamic rounding, accrued exceptions and special values.
  - Independent operations issue each cycle. Tests check 32 consecutive results, dependency stalls, reset and interrupts during pipeline drain.

- [x] **Pipelined FMUL.S, FMADD.S, FMSUB.S, FNMSUB.S and FNMADD.S**
  - Add a third FP source with load-use detection and forwarding. Share one four-stage arithmetic pipeline with add and subtract.
  - Keep the full 48-bit product through alignment and round once. Verify fused cancellation, tiny inexact products, invalid operations and 32 consecutive mixed writebacks.

- [x] **FMIN.S, FMAX.S, FEQ.S, FLT.S, FLE.S and FCLASS.S**
  - Use forwarded operands in execute and route results to the FP or integer register file.
  - Check all ten classes, signed zeros, NaNs, accrued NV with an x0 destination and interrupt retry.

- [x] **Pipelined RV64F integer conversions**
  - Share the alignment shifter, adder and normalizer for all eight FCVT instructions.
  - Check rounding, clipping, WU sign extension, register bank dependencies and eight consecutive conversion writebacks.

- [x] **Complete RV64F single-precision arithmetic**
  - FDIV.S and FSQRT.S share an iterative unit and feed the existing pipeline for rounding and writeback.
  - All 30 instructions respect runtime FS control. Misaligned FLW and FSW trap before modifying architectural state.
  - Verified both builds, all rounding modes, flags, mixed dependencies, interrupts and reset. See the [SoftFloat cross-check and pre-layout timing results](Docs/RV64F.md#verification).

- [x] **Internal S-extension trap controls, vectored traps, and configuration CSRs**
  - Added `mstatus` `TSR`[22], `TW`[21], and `TVM`[20] trap controls for S-mode `SRET`, `WFI`, `SFENCE.VMA`, and `satp` accesses (with M-mode bypass).
  - Added Direct (`0`) and Vectored (`1`) trap vector support for `mtvec` and `stvec`, expanded `medeleg` to `0x35d`, and added `scounteren` (`0x106`), `senvcfg` (`0x10A`), `mcounteren` (`0x306`), and `menvcfg` (`0x30A`) as WARL-zero CSRs (virtual memory/`satp` translation deferred to the upcoming MMU milestone).
  - Verified with Verilator lint, `uv run sim RV64Zicsr`, `uv run sim MODES` (Direct and Vectored replays), and full regressions.

- [x] **Branch prediction unit (BTB + 2-bit BHT)**
  - Added a parameterized fetch-stage `branch_predictor` (`ENABLE_BPU = 1`, 16-entry `PC[k:1]`-indexed BTB + 64-entry 2-bit saturating BHT) carrying prediction metadata through `fetch_t`/`execute_t` and unifying `JALR` recovery with branch misprediction and trap priority in `branching_unit`.
  - Verified standalone predictor transitions, RV64C halfword indexing, dynamic `JALR` target recovery, loop cycle speedup vs. `ENABLE_BPU=0`, and trap/interrupt priority via `uv run sim BPU`.

- [x] **Spike differential verification and simulation metrics**
  - Run `uv run verify` for the assembly regression or `uv run sim RV64IM` for differential checks followed by the dedicated benches. See [assembly verification](README.md#assembly-verification-against-spike).
  - [Build one ELF](script/program.py) per program and load the corresponding program, boot and data segments into the unified RTL map. Compare [Spike events](script/reference.py) at [RTL retirement and synchronous trap entry](src/TB/tb_verify.sv).
  - Stop at the first difference, missing completion marker, watchdog or cycle limit. Record cycle and stall metrics, IPC, CPI, functional coverage, JSON and JUnit. Exercise the checker with [fault and timeout tests](tests/test_verify.py).

---

## Upcoming

- [ ] **Hardware performance counters**
  - Implement hardware performance counters in `src/RTL/cpu_pkg.sv` and `src/RTL/stage3/csr_unit.sv` (`mcycle`/`cycle` for elapsed clock cycles and `minstret`/`instret` for retired instructions, gated by `mcountinhibit` and exposed to S/U modes through `mcounteren`/`scounteren`).
  - Cross-check the hardware counts against the existing simulation metrics over matching measurement windows.

- [ ] **2-stage fetch, decoupled memory writes, and buffered decode**
  - Split instruction fetch (`src/RTL/stage1/`) into two pipelined stages—Fetch 1 (PC generation, `branch_predictor` lookup, and TileLink `i_req` issue) and Fetch 2 (`i_rsp` capture, `instruction_aligner` assembly, and fault tracking)—feeding a buffered decode queue (`fetch_decode` / instruction buffer in `src/RTL/stage2/decode_stage.sv`) to decouple front-end memory latency from decode and execute stalls.
  - Divide memory read and write handling in `src/RTL/stage4/` (`memory_stage.sv` and `load_store_unit.sv`) with a posted store buffer / non-blocking write stage so the CPU continues executing without waiting for TileLink store `AccessAck` completion, while preserving load-after-store ordering, store-to-load forwarding or hazard stalls, and precise fault/drain boundaries.

- [ ] **Virtual memory (Sv39 MMU with PTE translation)**
  - Extend `satp` in `src/RTL/stage3/csr_unit.sv` from Bare-only to Sv39 translation (`MODE = 8`, `ASID`, and root `PPN`), add `mstatus` translation controls (`MPRV`, `SUM`, `MXR`), and enable instruction/load/store page-fault exception codes (`12`, `13`, `15`) across `medeleg`, `mcause`, `scause`, and `mtval`/`stval`.
  - Implement a hardware 3-level Sv39 Page Table Walker (PTW) over TileLink plus instruction and data TLBs (ITLB/DTLB) handling Page Table Entries (PTEs) for 4 KiB, 2 MiB, and 1 GiB pages, leaf `R`/`W`/`X`/`U`/`G`/`A`/`D` permission checks, and `SFENCE.VMA` invalidation.

- [ ] **SRAM implementation**
  - Replace the combinational-read, register-mapped `instr_rom` and `data_ram64` arrays in `src/RTL/memory/` with synchronous single-cycle-read SRAM wrappers supporting byte-level write enables (`write_mask`) and scaled capacities for larger workloads and Sv39 page tables behind `tl_mem_slave`.
  - Support selectable behavioral simulation SRAM models and Sky130/OpenRAM SRAM macro blackboxes for `uv run synth` so memories do not inflate standard-cell flip-flop area and timing reports.

- [ ] **Atomic extension (RV64A)**
  - Decode and execute `AMO` (`7'b0101111`) 32-bit (`.W`) and 64-bit (`.D`) instructions covering `Zalrsc` (`LR.W`, `LR.D`, `SC.W`, `SC.D` with per-hart reservation tracking and invalidation) and `Zaamo` (`AMOSWAP`, `AMOADD`, `AMOXOR`, `AMOAND`, `AMOOR`, `AMOMIN`, `AMOMAX`, `AMOMINU`, `AMOMAXU`).
  - Handle atomic read-modify-write sequencing, store-buffer draining, `aq`/`rl` ordering, and alignment/access/page-fault exceptions in `src/RTL/stage4/load_store_unit.sv` and TileLink memory targets, and add `src/TB/tb_rv64a.sv` to `script/sim.py` (`uv run sim RV64A` / `RV64IMAC`).
