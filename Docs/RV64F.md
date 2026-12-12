# Runtime floating-point control and pipelined RV64F

The default CPU includes a 32 × 32-bit FP register file and a shared four-stage binary32 arithmetic pipeline. **FS resets to Off.** There is no hardware rebuild between disabling and re-enabling the unit.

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
| FMUL.S | Multiply two binary32 operands. The sign of a zero product is the XOR of the operand signs. |
| FMADD.S, FMSUB.S | Compute a × b + c or a × b − c with one final rounding. |
| FNMSUB.S, FNMADD.S | Compute −(a × b) + c or −(a × b) − c with one final rounding. |
| FCVT.W.S, FCVT.WU.S, FCVT.L.S, FCVT.LU.S | Round binary32 to a signed or unsigned integer. Both W and WU sign-extend the final 32 bits into the integer register. |
| FCVT.S.W, FCVT.S.WU, FCVT.S.L, FCVT.S.LU | Read the low 32 bits or all 64 bits of an integer register with the selected signedness. Round once to binary32. |
| FMIN.S, FMAX.S | Order −0 below +0. Return the number for one NaN or canonical NaN for two. A signaling NaN raises NV even when the result is numeric. |
| FEQ.S, FLT.S, FLE.S | Write 0 or 1 to an integer register. Signed zeros compare equal. Any NaN returns 0. FEQ raises NV for signaling NaNs only. FLT and FLE raise NV for either kind. |
| FCLASS.S | Write a one-hot mask to an integer register. Bits 0–9 denote −∞, negative normal, negative subnormal, −0, +0, positive subnormal, positive normal, +∞, signaling NaN and quiet NaN. Flags are unchanged. |

The [CSR bank](../src/RTL/stage3/csr_unit.sv#L69-L78) exposes `fflags` (0x001), `frm` (0x002) and `fcsr` (0x003) as views of one byte. Bits 4–0 hold NV, DZ, OF, UF and NX. Bits 7–5 hold the rounding mode. Higher bits read zero. Arithmetic accrues flags by OR until software clears them. Addition and subtraction can raise NV, OF and NX. Multiplication and fused operations can also raise UF on tiny, inexact results. Tininess is tested after rounding at binary32 precision with an unrestricted exponent. [Berkeley SoftFloat underflow explanation](https://www.jhauser.us/arithmetic/SoftFloat-3/doc/SoftFloat-FAQ.html)

Static rounding modes 0–4 select RNE, RTZ, RDN, RUP and RMM. Encoding 7 reads `frm` in execute. This core traps on static modes 5–6 and dynamic modes resolving to 5–7. An invalid operation such as infinity minus infinity produces canonical NaN and NV without a trap. Zero times infinity sets NV even when a fused operation has a quiet NaN addend. [RISC-V F v2.2](https://docs.riscv.org/reference/isa/v20260120/unpriv/f-st-ext.html)

All eight conversions accept static or dynamic rounding. A rounded integer outside the destination range clips to the nearest endpoint and sets NV. Any NaN selects the positive endpoint. Inexact conversions set NX only when NV is clear. For example, rounding −0.5 toward zero to an unsigned word gives 0 and NX. Rounding down gives 0 and NV. Exact conversions to an integer register preserve FS. [RISC-V conversion rules](https://docs.riscv.org/reference/isa/v20240411/unpriv/f-st-ext.html)

## Pipeline and ordering

The [arithmetic unit](../src/RTL/stage3/fp_arith.sv) carries a valid bit, destination and resolved rounding mode through four registered steps.

1. Classify operands, select signs and compute the full 24 × 24-bit significand product. Addition uses a multiplier of 1. Plain multiplication uses a zero addend with the product's sign.
2. Shift only the term with the smaller exponent through the low 52 bits of a shared 66-bit right shifter. The fixed term needs 48 register bits. Each shift folds discarded bits into the sticky bit.
3. Order magnitudes after alignment to account for subnormal operands. One 64-bit adder handles addition and both subtraction orders.
4. Normalize the 53-bit sum, round once, handle special results and register the value and exception flags.

Conversions use the same four stages. The first stage stores the source in the product and addend registers. For conversion to integer, the shifter places the significand above guard and sticky bits. The adder applies the sign and rounding increment together, then the final stage checks the range. In the other direction, the adder takes the absolute value. The final stage folds wide magnitudes into the 52-bit normalizer with sticky information and uses the binary32 rounder.

The destination tag includes the register bank. A conversion reads only `rs1`. The `rs2` field selects W, WU, L or LU and creates no register dependency.

For example, the exact product of 1 + 2⁻²³ and 1 − 2⁻²³ is 1 − 2⁻⁴⁶. Subtracting 1 with `FMSUB.S` gives −2⁻⁴⁶ with no flags. Separate `FMUL.S` and `FSUB.S` instructions round the product to 1 in round-to-nearest-even mode, yielding zero and NX. The [fused assembly test](../Output/rv64f_fma.s) checks both results.

[Decode](../src/RTL/stage2/decode_stage.sv#L28-L50) uses bits 31–27 as the third FP source only for supported R4 instructions. [Execute](../src/RTL/stage3/execute_stage.sv#L71-L100) can issue one independent arithmetic instruction each cycle. It compares all active sources against four pending destinations. A dependent instruction waits until its producer reaches memory forwarding. While held, the instruction [captures bypassed operands](../src/RTL/stage3/execute_stage.sv#L22-L41) so values arriving on different cycles remain available. The [hazard unit](../src/RTL/hazards_unit.sv#L14-L31) checks all three sources for load-use conflicts. Only x0 has a zero tag.

The [comparison unit](../src/RTL/stage3/fp_compare.sv) uses forwarded operands in one execute cycle once older arithmetic drains. These six instructions ignore `frm`. Min/max writes the FP register file and marks FS Dirty. Comparisons mark FS Dirty only when raising NV, even with `rd=x0`. Classification preserves FS. An interrupted instruction updates neither flags nor destination before retry.

The core sets `SEQUENTIAL_PC=1` to track the oldest in-flight PC in one register. Each overlapping instruction is four bytes long. Completion advances the PC by four when another instruction remains. After a drain, the next issue loads a fresh PC. The standalone default retains the full PC delay line for arbitrary addresses. Revisit this setting before allowing compressed instructions or redirects to overlap arithmetic.

The [memory FIFO](../src/RTL/stage4/memory_stage.sv#L15-L17) always accepts one result per cycle. Completed arithmetic enters this shared path in issue order and updates FS and accrued flags on acceptance. The register write follows in writeback. Other instruction classes, illegal instructions and interrupts wait for older arithmetic to drain. An interrupt saves the first unissued PC for retry. Reset clears every pipeline valid bit. A future memory interface with backpressure must hold all four stages or buffer completions.

## Verification and area

Run `uv run sim RV64F` after setup. The runner generates temporary vectors with a [Python integer reference](../script/fp_vectors.py) that computes exact products and sums in units of 2⁻²⁹⁸. The [unit bench](../src/TB/fp_arith_checks.sv) checks result bits, all five flags, PC, destination and four-cycle latency across 16,292 arithmetic vectors and 9,852 conversion vectors. The conversion set includes 1,660 directed cases and 8,192 seeded random cases.

The [comparison bench](../src/TB/fp_compare_checks.sv) checks 20 classification masks and all 400 ordered pairs for each of five binary operations. Expected results use the table order and class masks. The [comparison program](../Output/rv64f_compare.s) checks forwarding, sticky flags, Clean and Dirty transitions, a discarded integer result and an interrupted FLT.S.

The [core tests](../src/TB/rv64f_checks.sv) cover both builds, 127 illegal-access cases, third-source dependencies, consecutive writes to one destination, flag ordering, reset and interrupt retry. Both an add-only stream and a mixed stream of all seven arithmetic operations produced 32 consecutive writebacks. Four more runs interrupt the mixed stream after one, two, three and four issues.

The [conversion program](../Output/rv64f_convert.s) writes back all eight conversions in eight consecutive cycles, alternating FP and integer destinations. It also checks dependent loads, arithmetic, dynamic rounding, status updates and an interrupt between conversions.

The [transfer](../Output/rv64f_test.s), [add/subtract](../Output/rv64f_add.s), [multiply/fused](../Output/rv64f_fma.s), [comparison](../Output/rv64f_compare.s) and [conversion](../Output/rv64f_convert.s) programs use checked-in hex images. Regenerate them with the README assembly steps using `rv64f_test`, `rv64f_add`, `rv64f_fma`, `rv64f_compare` or `rv64f_convert`, `-march=rv64if_zicsr` and `-mabi=lp64f`.

| Full wrapper, Sky130A HD typical corner | Register cells | Total cells | Mapped area (µm²) |
|---|---:|---:|---:|
| `uv run synth --without-f` | 6,375 | 38,834 | 349,998 |
| Before conversions, optimized | 7,872 | 50,416 | 458,818 |
| `uv run synth` | 7,943 | 52,476 | 469,240 |

Sharing alignment, addition and PC tracking saves 196 register cells and 7,057 µm² (1.5% of the full wrapper) against the comparison milestone (465,874 µm²). The eight conversions add 10,422 µm² (2.3%) to that optimized wrapper. These pre-layout estimates use the same instruction ROM. The cycle counts come from simulation. Clock frequency remains unverified.

## Mandatory milestones

1. Start division and square root as serialized operations. Keep unsupported encodings on the illegal-instruction path.
2. Before claiming complete RV64F support, verify every result and flag against an independent reference. Recheck stalls, reset and precise interrupts across mixed operation types. Measure clock timing and area for both builds.
