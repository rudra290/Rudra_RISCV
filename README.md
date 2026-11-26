# Rudra_RISCV

A 5-stage pipelined **RV32I RISC-V** processor implemented in Verilog HDL, featuring full data forwarding, load-use hazard stalling, control-hazard flushing, and a top-level memory-mapped test wrapper.

---

## Directory Structure

```text
Rudra_RISCV/
├── Docs/                        # Design specifications, architecture notes, and references
├── Output/                      # Build artifacts, hex machine code, and test assembly
│   ├── rv32i_test.hex           # RV32I machine code loaded by instruction memory
│   └── rv32i_test.s             # RV32I assembly test program
├── Scripts/                     # Python scripts for simulation and automation
├── src/
│   ├── RTL/                     # Verilog / SystemVerilog RTL source files
│   │   ├── pl_riscv_cpu.v       # Top-level wrapper (CPU + instruction & data memories)
│   │   ├── riscv_cpu.v          # Pipelined RV32I CPU core (controller + datapath)
│   │   ├── instr_mem.v          # Instruction memory ($readmemh from Output/rv32i_test.hex)
│   │   ├── data_mem.v           # Data memory (byte, halfword, and word load/store support)
│   │   └── components/          # Modular CPU building blocks
│   │       ├── adder.v          # Parameterized 32-bit adder
│   │       ├── alu.v            # Arithmetic Logic Unit
│   │       ├── alu_decoder.v    # ALU operation decoder
│   │       ├── branching_unit.v # Branch condition evaluator (Execute stage)
│   │       ├── controller.v     # Main + ALU decoder controller
│   │       ├── datapath.v       # 5-stage pipelined datapath
│   │       ├── hazards_unit.v   # Forwarding, stall, and flush hazard unit
│   │       ├── imm_extend.v     # Immediate sign-extender (I, S, B, J, U types)
│   │       ├── main_decoder.v   # Instruction opcode decoder
│   │       ├── mux2.v           # 2-to-1 multiplexer
│   │       ├── mux3.v           # 3-to-1 multiplexer (forwarding muxes)
│   │       ├── mux4.v           # 4-to-1 multiplexer (writeback result mux)
│   │       ├── pl_reg_fd.v      # Fetch -> Decode pipeline register
│   │       ├── pl_reg_de.v      # Decode -> Execute pipeline register
│   │       ├── pl_reg_em.v      # Execute -> Memory pipeline register
│   │       ├── pl_reg_mw.v      # Memory -> Writeback pipeline register
│   │       ├── reg_file.v       # 32 x 32-bit register file (2 read, 1 sync write)
│   │       └── reset_ff.v       # Resettable D flip-flop with enable/clear (PC register)
│   └── TB/                      # Verilog / SystemVerilog testbenches
└── README.md
```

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
iverilog -Wall -s pl_riscv_cpu -o Output/pl_riscv_cpu.vvp \
  src/RTL/pl_riscv_cpu.v \
  src/RTL/riscv_cpu.v \
  src/RTL/instr_mem.v \
  src/RTL/data_mem.v \
  src/RTL/components/*.v
```

### Lint with Verilator
```bash
verilator --lint-only -Wall --top-module pl_riscv_cpu \
  src/RTL/pl_riscv_cpu.v \
  src/RTL/riscv_cpu.v \
  src/RTL/instr_mem.v \
  src/RTL/data_mem.v \
  src/RTL/components/*.v
```
