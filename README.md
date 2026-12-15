# Rudra_RISCV

A 5-stage pipelined **64-bit RISC-V** processor implemented in SystemVerilog, featuring full data forwarding, load-use hazard stalling, control-hazard flushing, and independent TileLink instruction and data ports.

The core implements the existing 37 integer instruction mnemonics with RV64I semantics. The register file has 32 × 64-bit registers. Instructions occupy two or four bytes, and register and immediate shifts use six-bit shift counts.

The combinational RV64C decoder expands 16-bit integer instructions and C.FLD, C.FSD, C.FLDSP and C.FSDSP into ordinary 32-bit instructions before the existing controller. The instruction ROM packs halfwords low first. Fetch assembles each instruction from aligned 64-bit responses, including 32-bit instructions that cross a beat boundary. Unsupported compressed encodings raise an illegal-instruction trap.

The RV64M extension adds all 13 multiply, divide and remainder instructions. The modified Booth multiplier processes four radix-4 digits (eight bits) per clock. A Dadda tree reduces the four partial products, the sign corrections and the accumulator to two rows before a single final addition. The unit reuses this tree each cycle and isolates the divider input during multiplication. Including operand capture, MUL, MULH, MULHSU and MULHU stall execute for nine cycles and MULW for five. Restoring division and remainder take 64 iterations, including word operations. Division by zero takes a short path. While the unit runs, decode stalls and older instructions drain. Fetch can keep filling its queue. An interrupt can preempt the operation and return to its PC for retry.

---

## Source file list

[`src/RTL/rtl.f`](src/RTL/rtl.f) lists RTL source paths relative to `src/RTL`. Invoke tools from that directory to resolve the file list. Run the resulting simulation from the repository root so the selected instruction image under `Output/` resolves correctly.

---

## Architecture Overview

| RTL directory | Stage | Responsibility |
| --- | --- | --- |
| [stage1](src/RTL/stage1/) | Fetch | Predict branches, issue TL-UL reads, align instructions and buffer four entries. |
| [stage2](src/RTL/stage2/) | Decode | Decode instructions, read operands, and extend immediates. |
| [stage3](src/RTL/stage3/) | Execute | Execute integer and floating-point operations, branches and CSR accesses. |
| [stage4](src/RTL/stage4/) | Memory | Issue TL-UL loads and stores and wait for acknowledgment. |
| [tilelink](src/RTL/tilelink/) | Interconnect | Route A requests and D responses between two masters and two targets. |
| [memory](src/RTL/memory/) | External memory | Provide ROM and byte-enabled RAM with configurable response latency. |
| [stage5](src/RTL/stage5/) | Writeback | Select the value returned to the register file. |

The [datapath](src/RTL/datapath.sv) connects the stages and handles cross-stage forwarding.
The four-entry instruction FIFO feeds the decode register. The remaining stage
boundaries use depth-one [synchronous FIFOs](src/RTL/common/fifo.sv).
Flush takes priority over both handshakes.

### TileLink memory system

The bare `riscv_cpu` exposes two 64-bit TL-UL v1.9.3 links, `i_req/i_rsp`
and `d_req/d_rsp`. The [wrapper](src/RTL/pl_riscv_cpu.sv) connects these
to a crossbar and external memories. Set `I_LATENCY` and `D_LATENCY` to
choose ROM and RAM response pipeline depths (default 1, zero permits a
same-cycle response). Reset the core and fabric together.

The default mode preserves separate instruction and data address spaces for
the existing software. With `UNIFIED=1`, both ports use the same physical
map and RAM starts at `0x10000000`. The [TileLink guide](Docs/TileLink.md)
covers interface migration, memory maps, boot images and verification.

### Hazard Handling (`hazards_unit`)
- **Data Forwarding**: Forwards results from Memory (ALU, upper-immediate, or link result) and Writeback (`Result`) stages to Execute stage ALU operands (`ForwardAE`, `ForwardBE`).
- **Load-Use Stall**: Detects load-use dependencies (`ResultSrcE == 2'b01`) and stalls Fetch/Decode (`StallF`, `StallD`) while flushing Execute (`FlushE`).
- **Control Hazards & Branch Prediction**: Stage 1 (`branch_predictor.sv`) predicts branches and jumps using a 16-entry PC-indexed BTB and 64-entry 2-bit saturating BHT (`PC[k:1]` indexing for RV64C). Stage 3 flushes Fetch/Decode (`FlushD`, `FlushE` via `PCSrc`) only on mispredictions, traps, or `MRET`/`SRET`.

---

## Control and status registers

The RV64 core resets in M and executes in M, S or U after trap returns. Its 25 machine and supervisor CSR addresses (plus 3 FP CSRs) implement Zicsr, delegated status and interrupt views, direct and vectored `mtvec`/`stvec` trap delivery, `mstatus` `TSR`/`TW`/`TVM` supervisor trap controls, WARL-zero `mcounteren`/`scounteren` and `menvcfg`/`senvcfg`, Bare-only `satp` and a parameterized `mhartid`. ECALL, EBREAK and illegal SYSTEM accesses update the destination trap CSRs and redirect to mtvec or stvec. MRET and SRET restore privilege and interrupt enables. WFI resumes immediately in M/S (unless trapped by `TW` in S), and SFENCE.VMA completes with Bare addressing (unless trapped by `TVM` in S). Both trap in U. [Register map and trap behavior](Docs/CSR.md)

Connect the core or wrapper's `irq` port to synchronous machine software/timer/external and supervisor timer/external levels. Tie unused lines low. M-mode software can also set supervisor pending bits in mip. On trap entry, `fault_valid` pulses for one cycle with the saved PC, cause and trap value. Memory uses the existing Bare model. Misaligned integer and FP loads and stores trap before issue. Denied or corrupt responses raise precise access faults.

## RV64F and RV64D floating point

Both CPU tops implement RV64F and RV64D with one 32 × 64-bit floating-point register file and one `fcsr`. Reset sets `mstatus.FS` to Off. Enable access in M-mode with the following instructions. S-mode can use `sstatus` instead. U-mode inherits the setting.

```asm
li      t0, 0x2000
csrs    mstatus, t0       # Off -> Initial
li      t1, 0x3f800000
fmv.w.x f0, t1            # 1.0
fadd.s  f1, f0, f0, rne   # 2.0
fmadd.s f2, f1, f1, f0, rne  # 2.0 * 2.0 + 1.0
flt.s   t2, f1, f2        # 1 because 2.0 < 5.0
li      t0, 0x6000
csrc    mstatus, t0       # Off, retains FP contents
```

The four-stage pipeline accepts one independent add, subtract, multiply, fused operation or conversion per cycle. Single and double precision share one multiplier, alignment path, adder and rounder. Division and square root use a shared radix-2 unit before entering this pipeline. Comparisons, classification, sign injection, min/max and moves use the single-cycle execute path.

Single-precision writes fill bits 63–32 with ones. Single-precision computations check those bits after forwarding. FLD and FSD use the existing doubleword memory path and preserve all 64 bits. Both precisions use the same FS checks, interrupt handling and sticky exception flags.

Use `uv run sim RV64FD` for both precisions. See [floating-point instructions, pipeline and verification](Docs/RV64F.md).

## Compilation & Linting

### Assembly verification against Spike

Run these commands from the repository root. Install Verilator 5, GNU Make, a
C++20 compiler, Spike and GNU `riscv64-unknown-elf-` binutils on `PATH`.
The reference runner uses Spike's `-l --log-commits`, `--instructions`,
`--disable-dtb`, `--no-dm` and `--wfi-as-nop` options. The tested build is
Spike 1.1.1-dev.

```bash
python3 setup.py
uv run verify --suite smoke
uv run verify
uv run verify --suite rv64i rv64m --i-latency 2 --d-latency 5
uv run verify --source tests/asm/compressed.s --wave
uv run verify --coverage
uv run python -B -m unittest discover -s tests -v
```

`uv run verify` runs all 14 assembly programs. Select one or more suites with
`--suite smoke rv64i rv64m rv64c rv64f rv64d zicsr modes`. Each invocation
builds one RTL simulator and runs each program in a fresh process.
`uv run sim RV64IM` checks the corresponding assembly suites first, then
runs the dedicated I and M benches. `MODES` also runs both checks.
Use `uv run sim RV64IM --rtl-only` for the existing RTL benches alone.
FIFO, BPU and TILELINK run independently.

#### Writing a program

Create a GNU assembly file with a global `_start`. Initialize every register
you read. The shared [runtime](tests/asm/runtime.s) sets the stack pointer
and provides the exit labels. For example, save the following as `add.s`
and run `uv run verify --source add.s`.

```asm
    .text
    .globl _start
_start:
    li t0, 40
    addi t0, t0, 2
    li t1, 42
    bne t0, t1, test_fail
    j test_pass
```

The [linker](tests/asm/link.ld) selects the unified TileLink map. Code and
read-only constants share 2 KiB starting at zero with the exit routine.
The separate 16-byte boot segment starts at `0x800` in M mode. RAM spans
`0x10000000–0x100000ff`. Reserve its first 16 bytes for `tohost` and
`fromhost`. Data and BSS grow upward from `0x10000010` and the stack grows
downward from `0x10000100`. Leave enough space for the stack.

[The builder](script/program.py) links once with relaxation disabled, runs
the ELF on Spike, and packs its three load segments into little-endian
32-bit HEX words for the RTL memories. It zero-fills BSS and unused space.
Use `.option norvc` when fixed instruction lengths matter. The reference
profile is one hart, `rv64imfdc_zicsr`, M/S/U, Bare addressing, zero PMP
regions and immediate-resume WFI. The suite selector chooses programs.
Every suite uses this same ISA configuration.

#### Reading a run

Each run has a unique directory under `Output/verify/`. Set `--output` to
choose another parent. [The checker](src/TB/tb_verify.sv) compares one
packed architectural event at a time against [normalized Spike records](script/reference.py).
It compares original instruction bits, current and next PC and privilege,
GPR or FPR effects including NaN boxing, memory address, active byte masks
and data, explicit supported CSR writes, FS, fcsr, and synchronous trap
cause, EPC and trap value. It reconstructs load bytes from the initial
image and Spike stores. An older retirement precedes a simultaneous trap.
Only a matching committed 64-bit store of 1 to `tohost` passes.

- The terminal reports RTL cycles from reset release through the exit store,
  matched retirements, traps, IPC and CPI. Trap events do not retire.
- `results.json` includes the replay command, seed, versions, ELF SHA-256,
  longest gap without retirement, fetch and data waits, load-use stalls,
  multiply/divide and FP waits, forwarding, control transfers, prediction
  misses and redirects. Counts can overlap. Functional bins record observed
  Spike mnemonics, instruction lengths, privilege, trap causes and lane masks.
- `junit.xml` reports the executed tests for CI. `--coverage` adds per-test
  Verilator data, merged line, branch and toggle counters in `merged.dat`
  and LCOV output in `coverage.info` with paths relative to `src/RTL`.
- Each program directory contains `test.elf`, `test.dis`, memory images,
  `spike.log`, `instructions.txt`, `expected.hex`, `rtl.log` and
  `simulation.log`. `--wave` adds `waveform.vcd`. Each RTL row starts
  with the decimal cycle followed by the packed event. Decode either packed
  trace with `script.reference.unpack`.

The first difference stops the suite with a nonzero exit status and reports
the event, cycle, PC, instruction and differing fields with XOR values.
`--watchdog 256` limits cycles without a matched event. `--max-cycles 1000000`
bounds retiring loops. `--max-instructions 100000` bounds the Spike reference
and `--timeout 60` limits each simulator process in seconds. An exhausted
trace without a pass marker fails. Increase the watchdog for long-latency
experiments. Use `--seed` for the Verilator seed.

Spike maps whole 4 KiB pages and implements additional CSRs. Keep ROM
protection, unmapped accesses, externally injected interrupts, reset/retry,
and Rudra-specific WARL behavior in the dedicated benches. Spike can mark
FS Dirty on exact conversions and quiet comparisons. The differential
cases enter those operations Dirty and the RTL benches check precise Clean
tracking. Verilator timing metrics come from the testbench clock.

### Cleaning generated files

Run `uv run clean --dry-run` to preview the files and total size. Run
`uv run clean` to remove `results.txt`, simulation waveforms, synthesis
reports, generated files under `Output/verify/run-*` and project Python
bytecode. Cleanup preserves assembly sources, linker scripts, standalone
HEX images, the Python environment and custom output locations.

### Standalone RTL boot and test entry

In the default configuration, `pl_riscv_cpu` starts in M-mode at `0x800`. The two instructions in
[`Output/boot.s`](Output/boot.s) set `sp` to `0x100` (one byte past the end of
the 256-byte data RAM) and jump to the selected test at `0x0`. The stack grows
toward lower addresses. The boot code makes no RAM or CSR writes.

The instruction ROM loads [`Output/boot.hex`](Output/boot.hex) above the 2 KiB
program region. Set the wrapper's `PROGRAM_IMAGE` parameter to choose a word-packed
hex image linked at `0x0`. It defaults to `Output/rv64i_test.hex`. The bare
`riscv_cpu` issues its first aligned read for `RESET_PC` (default `0x0`).

Run `uv run sim RV64I` to check the boot instructions and handoff before the
integer test. The RV64M, RV64C, RV64F, RV64D, Zicsr and MODES processor tests also run
the boot code before their programs.

### Standalone RTL test images

[`Output/rv64m_test.s`](Output/rv64m_test.s) exercises the 13 RV64M instructions using an RV64I operand setup. Simulation uses the checked-in hex image. To regenerate it with GNU RISC-V binutils from the repository root:

```bash
riscv64-unknown-elf-as -march=rv64im -mabi=lp64 -o /tmp/rv64m_test.o Output/rv64m_test.s
riscv64-unknown-elf-ld --no-relax -Ttext=0 -e _start -o /tmp/rv64m_test.elf /tmp/rv64m_test.o
riscv64-unknown-elf-objcopy -O binary -j .text /tmp/rv64m_test.elf /tmp/rv64m_test.bin
python3 -c 'import struct, sys; print(*(f"{w:08x}" for w, in struct.iter_unpack("<I", sys.stdin.buffer.read())), sep="\n")' < /tmp/rv64m_test.bin > Output/rv64m_test.hex
```

Regenerate `Output/zicsr_test.hex` using the same commands with `rv64m_test` replaced by `zicsr_test` and `-march=rv64i_zicsr`.
To regenerate `Output/boot.hex`, replace `rv64m_test` with `boot` and use
`-march=rv64i` and `-Ttext=0x800`.

### Lint with Verilator
```bash
cd src/RTL
verilator --lint-only -Wall -Wno-fatal --top-module pl_riscv_cpu -f rtl.f
```

### Run the testbenches with Verilator

For a fresh clone, install [uv](https://docs.astral.sh/uv/getting-started/installation/) and run these commands from the repository root:

```bash
python3 setup.py
uv run help
uv run sim RV64I
```

Setup syncs the Python environment from `uv.lock`, including Volare. If the Sky130A HD Liberty file is missing, setup downloads and enables the latest Sky130 release with the HD library under `~/.volare`. Subsequent runs skip the download when the file is present.

Setup uses `apt-get` or `dnf` to install missing simulation tools when available. On other systems, provide Verilator 5 or later, GNU Make, and a C++ compiler with C++20 coroutine support on `PATH` before running setup. Use a distribution package or the [Verilator installation guide](https://verilator.org/guide/latest/install.html) if your package manager provides an older version.

Pass an ISA selector to `uv run sim`. The following table lists the dedicated benches that run after any selected Spike suites pass.

| Command | Testbenches |
| --- | --- |
| `uv run sim RV64I` | I only (53 integer execution checks) |
| `uv run sim RV64M` | 34 multiply/divide writeback checks, multiply stall limits, plus reset and interrupt retry during a dependent load/divide/store sequence |
| `uv run sim RV64C` | Mixed 16/32-bit execution, compressed loads, stores, control flow and trap returns |
| `uv run sim RV64F` | Runtime FP enable, transfers, sign injection, 33,000 arithmetic and conversion vectors including divide and square root, 2,020 comparison and classification checks, throughput, hazards, traps and retry |
| `uv run sim RV64D` | 41,322 arithmetic and conversion vectors, 2,020 comparison and classification checks, mixed F/D execution, boxing, compressed transfers and traps |
| `uv run sim RV64IM` | I and M |
| `uv run sim RV64Zicsr` | CSR bank permissions, register fields, pipeline ordering and precise fault reporting |
| `uv run sim MODES` | M/S/U transitions, privilege checks, trap returns, interrupt priority and delegation |
| `uv run sim TILELINK` | Memory masks, arbitration, split instructions, four outstanding reads, redirects, LSU, faults, unified boot and variable-latency CPU replay |
| `uv run sim FIFO` | FIFO depths 1, 2, 3, and 8 |
| `uv run sim BPU` | Branch predictor unit checks, loop speedup, dynamic JALR/RV64C prediction, and interrupt override |
| `uv run sim RV64IMAC` | Runs I, M and C and reports the missing A bench |
| `uv run sim RV64IMAC_Zicsr` | Runs I, M, C and Zicsr and reports the missing A bench |

Selectors are case-insensitive. Separate named extensions with an underscore. Repeated extensions run once. Omitting the selector runs RV64IMFDC_Zicsr. Use `uv run sim RV64IMC_Zicsr` to skip both FP benches. Run `uv run sim FIFO` separately for the FIFO utility bench.

The runner uses `src/RTL/rtl.f` and [the testbench file list](src/TB/tb.f). The standalone FIFO test compiles only the FIFO, its checker and the testbench. Each invocation runs all available requested benches and writes the combined summary to `results.txt`. A missing bench or a failed check gives the command a nonzero exit status. A single bench writes `Output/waveform.vcd`. Combined runs write separate waveforms such as `Output/waveform_i.vcd` and `Output/waveform_m.vcd`.

To run the M bench manually:

```bash
cd src/RTL
verilator --sv --binary --timing --trace --trace-structs -Wall -Wno-fatal --top-module tb_rv64m \
  --Mdir /tmp/rudra-riscv-verilator -f rtl.f -f ../TB/tb.f
cd ../..
/tmp/rudra-riscv-verilator/Vtb_rv64m
```

The runner enables `-Wall` and keeps warnings visible with `-Wno-fatal`. To check a bench with warnings treated as errors, run the following from `src/RTL`. Replace `tb_rv64i_sim` with the desired processor or TileLink top.

```bash
verilator --lint-only --sv --assert --timing -Wall --top-module tb_rv64i_sim -f rtl.f -f ../TB/tb.f
```

The source lists contain SystemVerilog packages, packed structs, parameterized types, and classes. Use Verilator 5 or later with `--sv` for these sources.

### Standard-cell utilization

Run `uv run synth` to map the full `pl_riscv_cpu` top, including its register file, data memory, and the instruction ROM initialized from `Output/boot.hex` and `Output/rv64i_test.hex`. The command uses Yosys with slang support and the Sky130A HD typical-corner Liberty file (25 °C, 1.80 V) under `~/.volare/sky130A`. It searches `PATH`, common OSS CAD Suite locations, and `YOSYS` or `OSS_CAD_SUITE` environment variables.

The synthesis report is written to `Output/synth_f.txt`. The terminal shows total logic cells and register cells. Each report lists mapped instance counts and area by cell type, total standard-cell area in µm², and sequential area share. Physical utilization as a percentage requires a floorplan core area.

## License

Rudra_RISCV is licensed under the [BSD 3-Clause License](LICENSE).
