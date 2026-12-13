# Rudra_RISCV

A 5-stage pipelined **64-bit RISC-V** processor implemented in SystemVerilog, featuring full data forwarding, load-use hazard stalling, control-hazard flushing, and a top-level memory-mapped test wrapper.

The core implements the existing 37 integer instruction mnemonics with RV64I semantics. The register file has 32 × 64-bit registers. Instructions occupy two or four bytes, and register and immediate shifts use six-bit shift counts.

The combinational RV64C decoder expands 16-bit integer instructions into ordinary 32-bit instructions before the existing controller. The instruction ROM packs halfwords low first. At the bare core interface, `Instr[15:0]` holds the halfword at `PC` and `Instr[31:16]` holds the halfword at `PC+2`. Unsupported compressed encodings, including compressed double-precision forms, raise an illegal-instruction trap.

The RV64M extension adds all 13 multiply, divide and remainder instructions. The modified Booth multiplier processes four radix-4 digits (eight bits) per clock. A Dadda tree reduces the four partial products, the sign corrections and the accumulator to two rows before a single final addition. The unit reuses this tree each cycle and isolates the divider input during multiplication. Including operand capture, MUL, MULH, MULHSU and MULHU stall execute for nine cycles and MULW for five. Restoring division and remainder take 64 iterations, including word operations. Division by zero takes a short path. While the unit runs, fetch and decode stall and older instructions drain. An interrupt can preempt the operation and return to its PC for retry.

---

## Source file list

[`src/RTL/rtl.f`](src/RTL/rtl.f) lists RTL source paths relative to `src/RTL`. Invoke tools from that directory to resolve the file list. Run the resulting simulation from the repository root so the selected instruction image under `Output/` resolves correctly.

---

## Architecture Overview

| RTL directory | Stage | Responsibility |
| --- | --- | --- |
| [stage1](src/RTL/stage1/) | Fetch | Hold the PC and read instruction memory. |
| [stage2](src/RTL/stage2/) | Decode | Decode instructions, read operands, and extend immediates. |
| [stage3](src/RTL/stage3/) | Execute | Execute integer and floating-point operations, branches and CSR accesses. |
| [stage4](src/RTL/stage4/) | Memory | Read and write the local data RAM. |
| [stage5](src/RTL/stage5/) | Writeback | Select the value returned to the register file. |

The [datapath](src/RTL/datapath.sv) connects the stages and handles cross-stage forwarding.
Each boundary uses the [synchronous FIFO](src/RTL/common/fifo.sv) with a packed payload
type and depth one to preserve the five-stage timing. Fetch/decode holds its entry during
a load-use stall. A flush has priority and supplies a zero bubble at the next rising edge.
The standalone FIFO also supports deeper queues and simultaneous dequeue/enqueue at full occupancy.

### Hazard Handling (`hazards_unit`)
- **Data Forwarding**: Forwards results from Memory (ALU, upper-immediate, or link result) and Writeback (`Result`) stages to Execute stage ALU operands (`ForwardAE`, `ForwardBE`).
- **Load-Use Stall**: Detects load-use dependencies (`ResultSrcE == 2'b01`) and stalls Fetch/Decode (`StallF`, `StallD`) while flushing Execute (`FlushE`).
- **Control Hazards**: Flushes Fetch/Decode (`FlushD`, `FlushE`) on taken branches, jumps (`PCSrc`), and `JALR` (`JalrE`).

---

## Control and status registers

The RV64 core resets in M and executes in M, S or U after trap returns. Its 21 machine and supervisor CSR addresses implement Zicsr, delegated status and interrupt views, Bare-only satp and a parameterized mhartid. ECALL, EBREAK and illegal SYSTEM accesses update the destination trap CSRs and redirect to mtvec or stvec. MRET and SRET restore privilege and interrupt enables. WFI resumes immediately in M/S, and SFENCE.VMA completes with Bare addressing. Both trap in U. [Register map and trap behavior](Docs/CSR.md)

Connect the core or wrapper's `irq` port to synchronous machine software/timer/external and supervisor timer/external levels. Tie unused lines low. M-mode software can also set supervisor pending bits in mip. On trap entry, `fault_valid` pulses for one cycle with the saved PC, cause and trap value. Memory uses the existing Bare model. Misaligned FP word loads and stores trap with the faulting address.

## RV64F single precision and runtime enable

Both CPU tops implement the 30 RV64F instructions by default. Reset sets `mstatus.FS` to Off. Enable access in M-mode with the following instructions. S-mode can use `sstatus` instead. U-mode inherits the setting.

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

The four-stage pipeline accepts one independent arithmetic instruction per cycle across `FADD.S`, `FSUB.S`, `FMUL.S`, `FMADD.S`, `FMSUB.S`, `FNMSUB.S` and `FNMADD.S`. Fused operations preserve the entire product and round once. All eight conversions between binary32 and signed or unsigned 32-bit and 64-bit integers share the same pipeline.

`FMIN.S`, `FMAX.S`, `FEQ.S`, `FLT.S`, `FLE.S` and `FCLASS.S` use the single-cycle execute path. The core also supports `FLW`, `FSW`, `FMV.W.X`, `FMV.X.W`, `FSGNJ.S`, `FSGNJN.S` and `FSGNJX.S`. Unsupported FP encodings and FP accesses while Off trap with cause 2.

`FDIV.S` and `FSQRT.S` share a radix-2 unit. They stall execute for 28 cycles for normal finite inputs, then use the common four-stage pipeline. Subnormal inputs can take up to 23 extra cycles. Special cases take a short path. See [RV64F implementation, tests and timing](Docs/RV64F.md).

Use `uv run sim RV64F` to test both hardware configurations. Set `HAS_F=0` on `pl_riscv_cpu` or `riscv_cpu` only for an integer-only build.

## Compilation & Linting

### Boot and test entry

On each reset, `pl_riscv_cpu` starts in M-mode at `0x800`. The two instructions in
[`Output/boot.s`](Output/boot.s) set `sp` to `0x100` (one byte past the end of
the 256-byte data RAM) and jump to the selected test at `0x0`. The stack grows
toward lower addresses. The boot code makes no RAM or CSR writes.

The instruction ROM loads [`Output/boot.hex`](Output/boot.hex) above the 2 KiB
program region. Set the wrapper's `PROGRAM_IMAGE` parameter to choose a word-packed
hex image linked at `0x0`. It defaults to `Output/rv64i_test.hex`. The bare
`riscv_cpu` takes instructions from its caller and uses its `RESET_PC` parameter
to select the reset address. Its default is `0x0`.

Run `uv run sim RV64I` to check the boot instructions and handoff before the
integer test. The RV64M, RV64C, RV64F, Zicsr and MODES processor tests also run
the boot code before their programs.

### Assembly test image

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

Pass an ISA selector to `uv run sim`. RV64I, RV64M, RV64C, RV64F and Zicsr have runnable ISA benches. `FIFO` runs the standalone FIFO checks.

| Command | Testbenches |
| --- | --- |
| `uv run sim RV64I` | I only (53 integer execution checks) |
| `uv run sim RV64M` | 34 multiply/divide writeback checks, multiply stall limits, plus reset and interrupt retry during a dependent load/divide/store sequence |
| `uv run sim RV64C` | Mixed 16/32-bit execution, compressed loads, stores, control flow and trap returns |
| `uv run sim RV64F` | Runtime FP enable, transfers, sign injection, 33,000 arithmetic and conversion vectors including divide and square root, 2,020 comparison and classification checks, throughput, hazards, traps and retry |
| `uv run sim RV64IM` | I and M |
| `uv run sim RV64Zicsr` | CSR bank permissions, register fields, pipeline ordering and precise fault reporting |
| `uv run sim MODES` | M/S/U transitions, privilege checks, trap returns, interrupt priority and delegation |
| `uv run sim FIFO` | FIFO depths 1, 2, 3, and 8 |
| `uv run sim RV64IMAC` | Runs I, M and C and reports the missing A bench |
| `uv run sim RV64IMAC_Zicsr` | Runs I, M, C and Zicsr and reports the missing A bench |

Selectors are case-insensitive. Separate named extensions with an underscore. Repeated extensions run once. Omitting the selector runs RV64IMFC_Zicsr. Use `uv run sim RV64IMC_Zicsr` to skip the FP bench. Run `uv run sim FIFO` separately for the FIFO utility bench.

The runner uses `src/RTL/rtl.f` and [the testbench file list](src/TB/tb.f). It runs every available requested bench and writes the combined summary to `results.txt`. A missing bench or a failed check gives the command a nonzero exit status. A single bench writes `Output/waveform.vcd`. Combined runs write separate waveforms such as `Output/waveform_i.vcd` and `Output/waveform_m.vcd`.

To run the M bench manually:

```bash
cd src/RTL
verilator --sv --binary --timing --trace --trace-structs -Wall -Wno-fatal --top-module tb_rv64m \
  --Mdir /tmp/rudra-riscv-verilator -f rtl.f -f ../TB/tb.f
cd ../..
/tmp/rudra-riscv-verilator/Vtb_rv64m
```

Verilator currently emits RTL/testbench warnings; `-Wno-fatal` keeps those warnings visible without treating them as build errors.

The source lists contain SystemVerilog packages, packed structs, parameterized types, and classes. Use Verilator 5 or later with `--sv` for these sources.

### Standard-cell utilization

Run `uv run synth` to map the full `pl_riscv_cpu` top, including its register file, data memory, and the instruction ROM initialized from `Output/boot.hex` and `Output/rv64i_test.hex`. The command uses Yosys with slang support and the Sky130A HD typical-corner Liberty file (25 °C, 1.80 V) under `~/.volare/sky130A`. It searches `PATH`, common OSS CAD Suite locations, and `YOSYS` or `OSS_CAD_SUITE` environment variables.

The default build includes FP hardware and writes `Output/synth_f.txt`. Use `uv run synth --without-f` for the integer-only build and `Output/synth.txt`. The terminal shows total logic cells and register cells. Each report lists mapped instance counts and area by cell type, total standard-cell area in µm², and sequential area share. Physical utilization as a percentage requires a floorplan core area.

## License

Rudra_RISCV is licensed under the [BSD 3-Clause License](LICENSE).
