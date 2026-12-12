# Optional RV64F implementation and manager review

## Verdict

**CONDITIONAL APPROVAL** for the first RTL milestone. The core can move and store binary32 values, change signs and control FP access with standard instructions. It still traps on `FADD.S`, so general RV64F binaries remain out of scope for this milestone. Keep `misa` at its existing zero value.

## Build and enable

Set `HAS_F=1` when instantiating either [pl_riscv_cpu](../src/RTL/pl_riscv_cpu.sv#L3-L6) or [riscv_cpu](../src/RTL/riscv_cpu.sv#L3-L6). The default is zero. Use the existing Zicsr instructions in M-mode. This example starts from reset with FS Off.

```asm
li      t0, 0x2000
csrs    mstatus, t0       # FS = Initial from Off
li      t1, 0x3f800000
fmv.w.x f0, t1            # +1.0, sets FS = Dirty
fsgnjn.s f1, f0, f0       # -1.0
fmv.x.w t2, f1            # 0xffffffffbf800000
li      t0, 0x6000
csrc    mstatus, t0       # clear both FS bits
```

Use a register mask because the CSR immediate field is only five bits. S-mode can use the shared `sstatus.FS` field. U-mode inherits the setting. Changing FS preserves register and CSR contents. Initialize or restore all FP state before giving a new context access. [RISC-V privileged architecture, extension context status](https://docs.riscv.org/reference/isa/v20260120/priv/machine.html)

| Build | FS[14:13] | Behavior |
|---|---|---|
| HAS_F=0 | Hardwired Off | FP register file omitted. FP opcodes and FP CSR accesses trap. |
| HAS_F=1 | 00 Off at reset | FP instructions and FP CSR accesses trap even in M-mode. |
| HAS_F=1 | 01 Initial, 10 Clean, 11 Dirty | Supported instructions work. FP register or FP CSR writes set Dirty. SD[63] reflects Dirty in both status views. |

The [CSR bank](../src/RTL/stage3/csr_unit.sv#L66-L75) exposes `fflags` (0x001), `frm` (0x002) and `fcsr` (0x003) as three views of one byte. Bits 4–0 hold flags and bits 7–5 hold rounding mode. Higher bits read zero. The seven implemented operations leave flags unchanged. Hardware exception accrual starts with arithmetic. [RISC-V F v2.2](https://docs.riscv.org/reference/isa/v20260120/unpriv/f-st-ext.html)

## What works today

| Operations | Data path |
|---|---|
| FLW, FSW | Integer base plus signed byte offset, existing word RAM path, raw low 32 bits. Use naturally aligned addresses with this core's Bare memory model. |
| FMV.W.X, FMV.X.W | Copy low 32 bits into an FP register or sign-extend bit 31 into an integer register. |
| FSGNJ.S, FSGNJN.S, FSGNJX.S | Preserve the first operand's magnitude. Copy, invert or XOR sign bits without quieting signaling NaNs. |

[Decode](../src/RTL/stage2/decode_stage.sv#L28-L58) selects two sources from the integer and optional 32 × 32 FP files. The [hazard unit](../src/RTL/hazards_unit.sv#L14-L29) compares bank and register number together. Only x0 has a zero tag. An FLW into f0 followed by FSW from f0 needs one bubble. An FLW into f9 followed by an ADDI reading x9 needs none.

[Execute](../src/RTL/stage3/execute_stage.sv#L50-L62) checks live FS after older CSR writes. Illegal accesses use cause 2 and the original instruction in the trap value. Only accepted, non-trapping instructions enter memory. An accepted FP register write marks FS Dirty in execute because this memory model has no later fault. The register file write follows at writeback even if a younger instruction has since cleared FS.

## Critical findings and required next work

| Priority | Evidence | Engineering decision |
|---|---|---|
| Blocking for full F | [Decoder, lines 52–75](../src/RTL/stage2/main_decoder.sv#L52-L75) accepts seven instructions. A Verilator probe of baseline `db45eef` advanced past `0x002081d3` without a trap. | Keep explicit traps for unfinished encodings. Move each opcode from the [negative tests](../src/TB/rv64f_checks.sv#L11-L21) to a positive test when implemented. |
| Blocking for throughput | [Execute, lines 21–42](../src/RTL/stage3/execute_stage.sv#L21-L42) holds the entire execute stage during integer multiply/divide. [Writeback, lines 11–17](../src/RTL/stage5/writeback.sv#L11-L17) has one result lane. | Reusing the hold for every FP operation would prevent consecutive issue. Use fixed-latency pipeline stages for common arithmetic and schedule a single ordered result stream. |
| High | [Execute packet, lines 83–96](../src/RTL/cpu_pkg.sv#L83-L96) carries two operands. Fused operations require three and a single final rounding. | Add rs3, its read port, dependency check and bypass together with fused arithmetic. Test cancellation cases that differ from separate multiply and add. |
| High | [CSR updates, lines 190–204](../src/RTL/stage3/csr_unit.sv#L190-L204) occur in execute. [Memory stores, lines 15–21](../src/RTL/stage4/memory_stage.sv#L15-L21) become visible one stage later. | Before adding longer operations, enforce ordered FP state updates and prevent younger stores, traps or CSR reads from overtaking older work. |

### Mandatory milestones

1. **Build the pipeline and add/subtract first.** Target one independent instruction accepted per cycle after fill. Start with four registered steps for unpack and alignment, add/subtract, normalization, then rounding and packing. Carry valid, destination tag, PC, resolved rounding mode and flags. Hold dependent reads until bypass is available. Initially drain the FP pipeline before issuing a different instruction class or taking an interrupt. Stop accepting new FP operations on a pending interrupt, drain older operations, then trap at the first unissued PC. Reset invalidates every in-flight slot.
2. **Share a rounded result path.** Add multiply and the four fused forms, maintaining a common latency for consecutive independent operations. Keep the exact product through accumulation with enough precision for cancellation. Add a third operand port only when needed. At ordered completion write the result, OR new flags into `fflags` and update FS. Serialize explicit CSR writes against pending updates. Prove there are no lost results when alternating operation types.
3. **Complete the extension.** Add min/max, comparisons, classification, all signed and unsigned W/L conversions, then divide and square root. Start the last two as serialized operations unless workload data justifies more hardware. Keep D and a custom enable opcode outside this scope.
4. **Gate release on results and throughput.** Compare result bits and all five flags against an independent reference such as Berkeley SoftFloat with RISC-V NaN rules. Cover five rounding modes, dynamic selection, reserved encodings, signed zeros, subnormals, infinities, both NaN classes, conversion limits and fused cancellation. Require 32 independent adds to issue in 32 successive cycles. Exercise dependent chains, back-to-back flag reads, interruption and reset in each stage. Report latency, clock timing and area for both builds before claiming performance.

Optional improvements include overlap with integer issue and a pipelined divider. Revisit these only after measuring stalls on mixed workloads.

## Reproduction and measurements

From the repository root after setup, run `uv run sim RV64F`. The [bench](../src/TB/tb_rv64f.sv#L5-L7) instantiates both builds. [Directed checks](../src/TB/rv64f_checks.sv#L33-L142) cover 38 illegal cases, interrupt retry, 22 assembly reports, eight FP writes, two stores and exactly two load-use bubbles. The [program](../Output/rv64f_test.s) uses machine and user modes. Regenerate the hex using the README assembly steps with `rv64f_test`, `-march=rv64if_zicsr` and `-mabi=lp64f`.

| Full wrapper, Sky130A HD typical corner | Register cells | Total cells | Mapped area (µm²) |
|---|---:|---:|---:|
| `uv run synth` | 6,375 | 39,327 | 350,855 |
| `uv run synth --with-f` | 7,416 | 42,304 | 397,603 |

The measured increase is 13.3% for this milestone with the same integer ROM. These pre-layout numbers exclude future arithmetic hardware. They give no clock-frequency guarantee.

## Manager scorecard

| Dimension | /10 | Assessment |
|---|---:|---|
| Scope and necessity | 8 | Standard controls and a clear partial-extension boundary. |
| Feasibility | 7 | Both builds synthesize. Arithmetic timing remains open. |
| Correctness and testing | 7 | Directed checks cover this milestone. Numerical differential testing remains. |
| Efficiency and performance | 6 | Forwarding works. Arithmetic throughput remains unmeasured. |
| Maintainability | 7 | Existing hazard and writeback paths are shared. Longer operations need ordered completion. |
| Documentation and intern readability | 8 | Runnable assembly, build controls and explicit next milestones. |
| Long-term vision | 7 | Single-issue throughput target with concrete release tests. |
| **Overall** | **7** | Ready to start pipelined addition. |
