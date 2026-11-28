# Rudra_RISCV

A 5-stage pipelined **RV32I RISC-V** processor implemented in Verilog HDL, featuring full data forwarding, load-use hazard stalling, control-hazard flushing, and a top-level memory-mapped test wrapper.

---

## Source file list

[`src/RTL/rtl.f`](src/RTL/rtl.f) lists RTL source paths relative to `src/RTL`. Invoke tools from that directory to resolve the file list. Run the resulting simulation from the repository root so the instruction image (`Output/rv32i_test.hex`) resolves correctly.

---

## Architecture Overview

The processor implements a classic **5-stage pipeline**:

1. **Fetch (F)**: `reset_ff` (`pcreg`) holds the Program Counter, `adder` (`pcadd4`) computes `PC + 4`, and `instr_mem` fetches the 32-bit instruction.
2. **Decode (D)**: `controller` (`main_decoder` + `alu_decoder`) decodes control signals, `reg_file` reads source registers `rs1`/`rs2`, and `imm_extend` generates sign-extended immediates.
3. **Execute (E)**: `mux3` forwarding muxes (`ForwardAE`, `ForwardBE`) resolve data hazards, `alu` executes arithmetic/logic/comparison operations, `branching_unit` evaluates branch conditions, and `adder`/`mux2` compute branch, `JALR`, and `AUIPC`/`LUI` targets.
4. **Memory (M)**: `data_mem` handles byte (`SB`/`LB`/`LBU`), halfword (`SH`/`LH`/`LHU`), and word (`SW`/`LW`) memory accesses.
5. **Writeback (W)**: `mux4` (`resultmux`) selects between `ALUResultW`, `ReadDataW`, `PCPlus4W`, and `lAuiPCW` to write back to `reg_file`.

### Hazard Handling (`hazards_unit`)
- **Data Forwarding**: Forwards results from Memory (`ALUResultM`) and Writeback (`Result`) stages to Execute stage ALU operands (`ForwardAE`, `ForwardBE`).
- **Load-Use Stall**: Detects load-use dependencies (`ResultSrcE[0]`) and stalls Fetch/Decode (`StallF`, `StallD`) while flushing Execute (`FlushE`).
- **Control Hazards**: Flushes Fetch/Decode (`FlushD`, `FlushE`) on taken branches, jumps (`PCSrc`), and `JALR` (`JalrE`).

---

## Compilation & Linting

### Lint with Verilator
```bash
cd src/RTL
verilator --lint-only -Wall -Wno-fatal --top-module pl_riscv_cpu -f rtl.f
```

### Run the testbench with Verilator

For a fresh clone, install [uv](https://docs.astral.sh/uv/getting-started/installation/) and run these commands from the repository root:

```bash
python3 setup.py
uv run help
uv run sim
```

Setup syncs the Python environment from `uv.lock` and uses `apt-get` or `dnf` to install missing simulation tools when available. On other systems, provide Verilator 5 or later, GNU Make, and a C++ compiler with C++20 coroutine support on `PATH` before running setup. Use a distribution package or the [Verilator installation guide](https://verilator.org/guide/latest/install.html) if your package manager provides an older version.

`uv run help` lists the project commands. `uv run sim` invokes `run.py`, builds the testbench in a temporary directory, writes the waveform to `Output/waveform.vcd`, and reports `PASS` or `FAIL`. You can also invoke the same runner with `uv run run.py sim`. See [`script/AGENTS.md`](script/AGENTS.md) for how to add commands.

To run the steps manually:

```bash
cd src/RTL
verilator --binary --timing --trace --trace-structs -Wall -Wno-fatal --top-module tb \
  --Mdir /tmp/rudra-riscv-verilator -f rtl.f ../TB/tb.v
cd ../..
/tmp/rudra-riscv-verilator/Vtb
```

Verilator currently emits RTL/testbench warnings; `-Wno-fatal` keeps those warnings visible without treating them as build errors.

### Compile with Icarus Verilog
```bash
cd src/RTL
iverilog -Wall -s tb -o /tmp/riscv-sim.vvp -f rtl.f ../TB/tb.v
cd ../..
vvp /tmp/riscv-sim.vvp
```
