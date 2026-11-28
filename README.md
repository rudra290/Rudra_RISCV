# Rudra_RISCV

A 5-stage pipelined **RV32I RISC-V** processor implemented in Verilog HDL, featuring full data forwarding, load-use hazard stalling, control-hazard flushing, and a top-level memory-mapped test wrapper.

---

## Source file list

[`src/RTL/rtl.f`](src/RTL/rtl.f) lists all RTL source files using paths relative to the repository root. Run the commands below from the repository root so the file paths and the instruction memory image (`Output/rv32i_test.hex`) resolve correctly.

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

Run from the repository root:

### Compile with Icarus Verilog
```bash
iverilog -Wall -s pl_riscv_cpu -o Output/pl_riscv_cpu.vvp -f src/RTL/rtl.f
```

### Lint with Verilator
```bash
verilator --lint-only -Wall --top-module pl_riscv_cpu -f src/RTL/rtl.f
```

To run a simulation with a testbench, include it alongside the RTL file list. For example, with Icarus Verilog:

```bash
iverilog -Wall -s tb -o Output/sim.vvp -f src/RTL/rtl.f src/TB/tb.v
vvp Output/sim.vvp
```

Replace `tb` and `src/TB/tb.v` with your testbench module and file.
