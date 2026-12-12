# Runtime floating-point control and pipelined RV64F

The default CPU includes a 32 × 32-bit FP register file and a four-stage binary32 adder/subtractor. **FS resets to Off.** There is no hardware rebuild between disabling and re-enabling the unit.

## Software interface

Run this from M-mode after reset. S-mode can use the shared `sstatus.FS` field. U-mode inherits access from privileged software.

```asm
li      t0, 0x2000
csrs    mstatus, t0       # Off -> Initial
li      t1, 0x3f800000
fmv.w.x f0, t1            # +1.0
fadd.s  f1, f0, f0, rne   # +2.0
fsub.s  f2, f1, f0, rne   # +1.0
fmv.x.w t2, f2            # 0x3f800000
li      t0, 0x6000
csrc    mstatus, t0       # clear both FS bits
```

FS occupies bits 14–13, beyond the five-bit immediate field of CSR instructions. Use a register mask. Writing FS preserves the contents of the FP registers and control registers. Initialize or restore the entire FP context before granting access to a different user. FS controls architectural access and does not power down the hardware. [RISC-V privileged architecture, extension context status](https://docs.riscv.org/reference/isa/v20260120/priv/machine.html)

| FS | Access and status |
|---|---|
| 00 Off | FP instructions and FP CSR accesses trap with cause 2 in M, S and U. |
| 01 Initial or 10 Clean | Access enabled. An FP register or FP CSR write sets Dirty. |
| 11 Dirty | Access enabled. Both status views report SD[63] = 1. |

For an integer-only implementation, set `HAS_F=0` on [pl_riscv_cpu](../src/RTL/pl_riscv_cpu.sv#L3-L6) or [riscv_cpu](../src/RTL/riscv_cpu.sv#L3-L6). FS then reads zero and no software instruction can enable FP. Both builds keep `misa` at its original zero value. Unsupported FP instructions trap even with FS enabled.

## Implemented operations

| Instructions | Behavior |
|---|---|
| FLW, FSW | Integer base plus signed byte offset, existing word RAM path, raw low 32 bits. Use naturally aligned addresses with the current Bare memory model. |
| FMV.W.X, FMV.X.W | Copy low 32 bits into an FP register or sign-extend bit 31 into an integer register. |
| FSGNJ.S, FSGNJN.S, FSGNJX.S | Preserve the first operand's magnitude. Copy, invert or XOR sign bits without quieting signaling NaNs. |
| FADD.S, FSUB.S | Add or subtract with one rounding step. Preserve subnormals and produce canonical NaN 0x7fc00000 for NaN results. |

The [CSR bank](../src/RTL/stage3/csr_unit.sv#L69-L78) exposes `fflags` (0x001), `frm` (0x002) and `fcsr` (0x003) as views of one byte. Bits 4–0 hold NV, DZ, OF, UF and NX. Bits 7–5 hold the rounding mode. Higher bits read zero. Arithmetic accrues flags by OR until software clears them. Addition and subtraction can raise NV, OF and NX. A tiny finite sum is an exact multiple of the smallest subnormal, so it cannot incur an inexact underflow.

Static rounding modes 0–4 select RNE, RTZ, RDN, RUP and RMM. Encoding 7 reads `frm` in execute. This core traps on static modes 5–6 and dynamic modes resolving to 5–7. An invalid operation such as infinity minus infinity produces canonical NaN and NV without a trap. [RISC-V F v2.2](https://docs.riscv.org/reference/isa/v20260120/unpriv/f-st-ext.html)

## Pipeline and ordering

The [adder](../src/RTL/stage3/fp_add.sv) carries a valid bit, destination and PC through four registered steps.

1. Order operands by magnitude, apply the subtract sign and align the smaller significand with guard, round and sticky bits.
2. Add or subtract magnitudes and determine the sign of exact zero.
3. Normalize after carry or cancellation, stopping at the minimum exponent.
4. Round once, select special results and register the value and exception flags.

[Execute](../src/RTL/stage3/execute_stage.sv#L68-L97) can issue an independent add or subtract every cycle. It compares both sources against all four pending destinations. A dependent instruction waits until its producer reaches memory forwarding. While held, the instruction [captures bypassed operands](../src/RTL/stage3/execute_stage.sv#L21-L34) so values arriving on different cycles remain available. The [hazard unit](../src/RTL/hazards_unit.sv#L14-L29) compares bank and register number together. Only x0 has a zero tag.

The [memory FIFO](../src/RTL/stage4/memory_stage.sv#L15-L17) always accepts one result per cycle. Completed arithmetic enters this shared path in issue order and updates FS and accrued flags on acceptance. The register write follows in writeback. Other instruction classes, illegal instructions and interrupts wait for older arithmetic to drain. An interrupt saves the first unissued PC for retry. Reset clears every pipeline valid bit. A future memory interface with backpressure must hold all four stages or buffer completions.

## Verification and area

Run `uv run sim RV64F` after setup. The runner generates temporary test vectors with a [Python integer reference](../script/fp_vectors.py) that computes exact sums in units of 2⁻¹⁴⁹. The [unit bench](../src/TB/fp_add_checks.sv) checks value bits, all five flags, PC, destination and four-cycle latency for 2,250 edge cases and 4,096 seeded random cases.

The [core tests](../src/TB/rv64f_checks.sv) cover both builds, 49 illegal-access cases, dependencies, consecutive writes to one destination, flag ordering, reset and interrupt retry. A stream of 32 independent adds produced 32 consecutive writebacks. Four further runs interrupt the stream after one, two, three and four issues. The [transfer program](../Output/rv64f_test.s) and [arithmetic program](../Output/rv64f_add.s) use checked-in hex images. Regenerate them with the README assembly steps using `rv64f_test` or `rv64f_add`, `-march=rv64if_zicsr` and `-mabi=lp64f`.

| Full wrapper, Sky130A HD typical corner | Register cells | Total cells | Mapped area (µm²) |
|---|---:|---:|---:|
| `uv run synth --without-f` | 6,375 | 38,959 | 349,773 |
| `uv run synth` | 7,886 | 45,017 | 422,964 |

The default build uses 20.9% more mapped area than the integer-only build with the same ROM. The previous FP milestone measured 397,603 µm². These results measure pre-layout cell area and cycles. Clock frequency remains unverified.

## Mandatory milestones

1. Add FMUL.S and the four fused operations with a third read port, dependency checks and forwarding. Preserve product precision through accumulation with one final rounding. Test cancellation cases that differ from separate multiplication and addition.
2. Add minimum, maximum, comparisons, classification and all signed and unsigned W/L conversions. Start division and square root as serialized operations. Keep unsupported encodings on the illegal-instruction path.
3. Before claiming complete RV64F support, verify every result and flag against an independent reference, including tiny inexact products, directed overflow and conversion limits. Recheck stalls, reset and precise interrupts across mixed operation types. Measure clock timing and area for both builds.
