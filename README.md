# Rudra_RISCV

A 5-stage pipelined **64-bit RISC-V** processor implemented in Verilog HDL, featuring full data forwarding, load-use hazard stalling, control-hazard flushing, and a top-level memory-mapped test wrapper.

The core implements the existing 37 integer instruction mnemonics with RV64I semantics. The register file has 32 × 64-bit registers. Instructions occupy four bytes, and register and immediate shifts use six-bit shift counts.

---

## Source file list

[`src/RTL/rtl.f`](src/RTL/rtl.f) lists RTL source paths relative to `src/RTL`. Invoke tools from that directory to resolve the file list. Run the resulting simulation from the repository root so the selected instruction image under `Output/` resolves correctly.

---

## Architecture Overview

The processor implements a classic **5-stage pipeline**:

1. **Fetch (F)**: `reset_ff` (`pcreg`) holds the Program Counter, `adder` (`pcadd4`) computes `PC + 4`, and `instr_mem` fetches the 32-bit instruction.
2. **Decode (D)**: `controller` (`main_decoder` + `alu_decoder`) decodes control signals, `reg_file` reads source registers `rs1`/`rs2`, and `imm_extend` generates sign-extended immediates.
3. **Execute (E)**: `mux3` forwarding muxes (`ForwardAE`, `ForwardBE`) resolve data hazards, `alu` executes arithmetic/logic/comparison operations, `branching_unit` evaluates branch conditions, and `adder`/`mux2` compute branch, `JALR`, and `AUIPC`/`LUI` targets.
4. **Memory (M)**: `data_mem` handles byte (`SB`/`LB`/`LBU`), halfword (`SH`/`LH`/`LHU`), and word (`SW`/`LW`) memory accesses. `LW` sign-extends its 32-bit word to 64 bits. `SW` writes the low 32 bits. The local data RAM wraps addresses across its 64 words.
5. **Writeback (W)**: `mux4` (`resultmux`) selects between `ALUResultW`, `ReadDataW`, `PCPlus4W`, and `lAuiPCW` to write back to `reg_file`.

### Hazard Handling (`hazards_unit`)
- **Data Forwarding**: Forwards results from Memory (ALU, upper-immediate, or link result) and Writeback (`Result`) stages to Execute stage ALU operands (`ForwardAE`, `ForwardBE`).
- **Load-Use Stall**: Detects load-use dependencies (`ResultSrcE == 2'b01`) and stalls Fetch/Decode (`StallF`, `StallD`) while flushing Execute (`FlushE`).
- **Control Hazards**: Flushes Fetch/Decode (`FlushD`, `FlushE`) on taken branches, jumps (`PCSrc`), and `JALR` (`JalrE`).

---

## Compilation & Linting

### Assembly test image

[`Output/rv64m_test.s`](Output/rv64m_test.s) exercises the 13 RV64M instructions using an RV64I operand setup. Simulation uses the checked-in hex image. To regenerate it with GNU RISC-V binutils from the repository root:

```bash
riscv64-unknown-elf-as -march=rv64im -mabi=lp64 -o /tmp/rv64m_test.o Output/rv64m_test.s
riscv64-unknown-elf-ld --no-relax -Ttext=0 -e _start -o /tmp/rv64m_test.elf /tmp/rv64m_test.o
riscv64-unknown-elf-objcopy -O binary -j .text /tmp/rv64m_test.elf /tmp/rv64m_test.bin
python3 -c 'import struct, sys; print(*(f"{w:08x}" for w, in struct.iter_unpack("<I", sys.stdin.buffer.read())), sep="\n")' < /tmp/rv64m_test.bin > Output/rv64m_test.hex
```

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

Setup syncs the Python environment from `uv.lock` and uses `apt-get` or `dnf` to install missing simulation tools when available. On other systems, provide Verilator 5 or later, GNU Make, and a C++ compiler with C++20 coroutine support on `PATH` before running setup. Use a distribution package or the [Verilator installation guide](https://verilator.org/guide/latest/install.html) if your package manager provides an older version.

Pass an ISA selector to `uv run sim`. Currently I and M have runnable testbenches.

| Command | Testbenches |
| --- | --- |
| `uv run sim RV64I` | I only (53 integer execution checks) |
| `uv run sim RV64M` | M only (34 multiply/divide writeback checks) |
| `uv run sim RV64IM` | I and M |
| `uv run sim RV64IMAC` | Runs I and M and reports missing A and C benches |
| `uv run sim RV64IMAC_Zicsr` | Also reports the missing Zicsr bench |

Selectors are case-insensitive. Separate named extensions with an underscore. Repeated extensions run once. Omitting the selector runs all supported benches, currently RV64IM.

The runner uses `src/RTL/rtl.f` and [the testbench file list](src/TB/tb.f). It runs every available requested bench and writes the combined summary to `results.txt`. A missing bench or a failed check gives the command a nonzero exit status. A single bench writes `Output/waveform.vcd`. Combined runs write separate waveforms such as `Output/waveform_rv64i.vcd` and `Output/waveform_rv64m.vcd`.

To run the M bench manually:

```bash
cd src/RTL
verilator --binary --timing --trace --trace-structs -Wall -Wno-fatal --top-module tb_rv64m \
  --Mdir /tmp/rudra-riscv-verilator -f rtl.f -f ../TB/tb.f
cd ../..
/tmp/rudra-riscv-verilator/Vtb_rv64m
```

Verilator currently emits RTL/testbench warnings; `-Wno-fatal` keeps those warnings visible without treating them as build errors.

### Compile with Icarus Verilog
```bash
cd src/RTL
iverilog -g2012 -Wall -s tb_rv64m -o /tmp/riscv-sim.vvp -f rtl.f -f ../TB/tb.f
cd ../..
vvp /tmp/riscv-sim.vvp
```
