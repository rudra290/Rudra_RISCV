# Runtime floating-point control and pipelined RV64F and RV64D

The default CPU implements RV64F and RV64D with one 32 × 64-bit register file, a four-stage arithmetic pipeline and a shared divide/square-root unit. **FS resets to Off.** There is no hardware rebuild between disabling and re-enabling the unit.

```text
Decode               Execute                                      Memory      Writeback
f0…f31 ─► forward ─► check S boxes ─┬─► fp_compare ────────────────┐
   ▲         │                      ├─► fp_divsqrt ─┐             │
   │         │                      └───────────────┴─► fp_arith ─┤
   │         └─► moves or address generation ─────────────────────┴─► FIFO/RAM ─► Result
   └────────────────────────────────────────────────────────────────────────────────┘
```

The arithmetic blocks share the existing CSR, hazard and commit logic in [execute_stage](../src/RTL/stage3/execute_stage.sv). The divider feeds the same four-stage pipeline as multiply and add. Both CPU tops keep their existing ports. On the bare core, `funct3=010` selects a word and `011` selects a doubleword on the 64-bit `Mem_WrData` and `ReadData` paths. `Mem_WrAddr` is the effective byte address. The local RAM returns data combinationally and samples stores on a rising edge.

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

`misa` reads as zero. Unsupported FP instructions trap even with FS enabled.

## Implemented operations

The table describes S instructions. Their D counterparts use binary64, 53 significant bits and canonical NaN `0x7ff8000000000000`. The same operation codes and register tags select both formats. [RISC-V D v2.2](https://docs.riscv.org/reference/isa/v20260120/unpriv/d-st-ext.html)

- `FLD`, `FSD`, `FMV.D.X` and `FMV.X.D` transfer 64 bits unchanged. Doubleword accesses require eight-byte alignment. Misaligned loads and stores raise causes 4 and 6 respectively. C.FLD, C.FSD, C.FLDSP and C.FSDSP expand to FLD or FSD.
- All S writes, including FLW and FMV.W.X, set the upper word to `0xffffffff`. An S computation treats a malformed box as a quiet NaN. FSW and FMV.X.W transfer the raw low word regardless of the box.
- `FCVT.S.D` rounds directly to binary32. `FCVT.D.S` widens finite values exactly. Both check the rounding encoding. The source precision is opposite to the destination selected by instruction bit 25.

| Instructions | Behavior |
|---|---|
| FLW, FSW | Integer base plus signed byte offset, existing word RAM path, raw low 32 bits. A misaligned address traps with cause 4 for FLW or 6 for FSW. The effective address goes to mtval. FS Off takes priority and traps as illegal. |
| FMV.W.X, FMV.X.W | Copy low 32 bits into an FP register or sign-extend bit 31 into an integer register. |
| FSGNJ.S, FSGNJN.S, FSGNJX.S | Preserve the first operand's magnitude. Copy, invert or XOR sign bits without quieting signaling NaNs. |
| FADD.S, FSUB.S | Add or subtract with one rounding step. Preserve subnormals and produce canonical NaN 0x7fc00000 for NaN results. |
| FMUL.S | Multiply two binary32 operands. The sign of a zero product is the XOR of the operand signs. |
| FDIV.S | Divide rs1 by rs2. A finite nonzero dividend and a zero divisor give signed infinity and DZ. Zero divided by zero and infinity divided by infinity give canonical NaN and NV. |
| FSQRT.S | Return the nonnegative square root and preserve the sign of zero. Negative nonzero numbers, including negative infinity, give canonical NaN and NV. |
| FMADD.S, FMSUB.S | Compute a × b + c or a × b − c with one final rounding. |
| FNMSUB.S, FNMADD.S | Compute −(a × b) + c or −(a × b) − c with one final rounding. |
| FCVT.W.S, FCVT.WU.S, FCVT.L.S, FCVT.LU.S | Round binary32 to a signed or unsigned integer. Both W and WU sign-extend the final 32 bits into the integer register. |
| FCVT.S.W, FCVT.S.WU, FCVT.S.L, FCVT.S.LU | Read the low 32 bits or all 64 bits of an integer register with the selected signedness. Round once to binary32. |
| FMIN.S, FMAX.S | Order −0 below +0. Return the number for one NaN or canonical NaN for two. A signaling NaN raises NV even when the result is numeric. |
| FEQ.S, FLT.S, FLE.S | Write 0 or 1 to an integer register. Signed zeros compare equal. Any NaN returns 0. FEQ raises NV for signaling NaNs only. FLT and FLE raise NV for either kind. |
| FCLASS.S | Write a one-hot mask to an integer register. Bits 0–9 denote −∞, negative normal, negative subnormal, −0, +0, positive subnormal, positive normal, +∞, signaling NaN and quiet NaN. Flags are unchanged. |

The [CSR bank](../src/RTL/stage3/csr_unit.sv#L69-L78) exposes `fflags` (0x001), `frm` (0x002) and `fcsr` (0x003) as views of one byte. Bits 4–0 hold NV, DZ, OF, UF and NX. Bits 7–5 hold the rounding mode. Higher bits read zero. Arithmetic accrues flags by OR until software clears them. Addition and subtraction can raise NV, OF and NX. Multiplication and fused operations can also raise UF on tiny, inexact results. Division can raise all five flags. Square root can raise NV and NX. Tininess is tested after rounding at destination precision with an unrestricted exponent. [Berkeley SoftFloat underflow explanation](https://www.jhauser.us/arithmetic/SoftFloat-3/doc/SoftFloat-FAQ.html)

Static rounding modes 0–4 select RNE, RTZ, RDN, RUP and RMM. Encoding 7 reads `frm` in execute. This core traps on static modes 5–6 and dynamic modes resolving to 5–7. An invalid operation such as infinity minus infinity produces canonical NaN and NV without a trap. Zero times infinity sets NV even when a fused operation has a quiet NaN addend. [RISC-V F v2.2](https://docs.riscv.org/reference/isa/unpriv/f-st-ext.html)

All integer conversions accept static or dynamic rounding. A rounded integer outside the destination range clips to the nearest endpoint and sets NV. Any NaN selects the positive endpoint. Inexact conversions set NX only when NV is clear. For example, rounding −0.5 toward zero to an unsigned word gives 0 and NX. Rounding down gives 0 and NV. Exact conversions to an integer register preserve FS. [RISC-V conversion rules](https://docs.riscv.org/reference/isa/v20240411/unpriv/f-st-ext.html)

## Pipeline and ordering

The [arithmetic unit](../src/RTL/stage3/fp_arith.sv) carries a valid bit, destination and resolved rounding mode through four registered steps.

1. Classify operands, select signs and compute the full 53 × 53-bit significand product. Single-precision significands have 29 trailing zeros. Addition uses a multiplier of 1. Plain multiplication uses a zero addend with the product's sign.
2. Shift only the term with the smaller exponent through a shared 110-bit right shifter. The fixed term needs 106 register bits. Each shift folds discarded bits into the sticky bit.
3. Order magnitudes after alignment to account for subnormal operands. One 111-bit adder handles addition and both subtraction orders.
4. Normalize the sum, round once to 24 or 53 significant bits, handle special results and register the value and exception flags.

Conversions use the same four stages. The first stage stores the source in the product register. For conversion to integer, the shifter places the significand above guard and sticky bits. The adder applies the sign and rounding increment together, then the final stage checks the range. In the other direction, the adder takes the absolute value. The same normalizer and rounder handle integer magnitudes and floating-point sums.

The destination tag includes the register bank. A conversion reads only `rs1`. The `rs2` field selects the conversion format and creates no register dependency.

For example, the exact product of 1 + 2⁻²³ and 1 − 2⁻²³ is 1 − 2⁻⁴⁶. Subtracting 1 with `FMSUB.S` gives −2⁻⁴⁶ with no flags. Separate `FMUL.S` and `FSUB.S` instructions round the product to 1 in round-to-nearest-even mode, yielding zero and NX. The [fused assembly test](../Output/rv64f_fma.s) checks both results.

[Decode](../src/RTL/stage2/decode_stage.sv#L28-L50) uses bits 31–27 as the third FP source only for supported R4 instructions. [Execute](../src/RTL/stage3/execute_stage.sv#L71-L100) can issue one independent arithmetic instruction each cycle. It compares all active sources against four pending destinations. A dependent instruction waits until its producer reaches memory forwarding. While held, the instruction [captures bypassed operands](../src/RTL/stage3/execute_stage.sv#L22-L41) so values arriving on different cycles remain available. The [hazard unit](../src/RTL/hazards_unit.sv#L14-L31) checks all three sources for load-use conflicts. Only x0 has a zero tag.

The [divide/square-root unit](../src/RTL/stage3/fp_divsqrt.sv) waits for older arithmetic to drain. It captures operands and normalizes both in parallel. A non-restoring recurrence produces 26 or 55 quotient or root bits, one per cycle. The final remainder correction supplies the sticky bit. The result enters the arithmetic pipeline as an unrounded term plus a same-sign zero so subnormal alignment, rounding, flags and writeback remain shared.

| Input class | S execute stalls | D execute stalls |
|---|---:|---:|
| Zero, infinity, NaN or invalid operation | 1 | 1 |
| Ordinary finite nonzero inputs | 28 | 57 |
| Subnormal inputs on the iterative path | 29–51 | 58–109 |

These counts exclude waiting for older operations. All paths then use the four pipeline stages. An interrupt before issue cancels the operation, including on the ready cycle. The trap return retries at the saved PC. After issue the normal drain rule applies.

The [comparison unit](../src/RTL/stage3/fp_compare.sv) uses forwarded operands in one execute cycle once older arithmetic drains. Comparisons, min/max, sign injection and classification ignore `frm`. Min/max writes the FP register file and marks FS Dirty. Comparisons mark FS Dirty only when raising NV, even with `rd=x0`. Classification preserves FS. An interrupted instruction updates neither flags nor destination before retry.

The core sets `SEQUENTIAL_PC=1` to track the oldest in-flight PC in one register. Each overlapping instruction is four bytes long. Completion advances the PC by four when another instruction remains. After a drain, the next issue loads a fresh PC. The standalone default retains the full PC delay line for arbitrary addresses. Revisit this setting before allowing compressed instructions or redirects to overlap arithmetic.

The [memory FIFO](../src/RTL/stage4/memory_stage.sv#L15-L17) always accepts one result per cycle. Completed arithmetic enters this shared path in issue order and updates FS and accrued flags on acceptance. The register write follows in writeback. Other instruction classes, illegal instructions and interrupts wait for older arithmetic to drain. An interrupt saves the first unissued PC for retry. Reset clears every pipeline valid bit. A future memory interface with backpressure must hold all four stages or buffer completions.

## Verification

Run `uv run sim RV64D` for the double-precision configuration of the same test harness. Its reference computes exact products and sums in units of 2⁻²¹⁴⁸. The 41,322 vectors include both S/D conversions and all rounding modes. The ordered comparison table checks another 2,020 results. The [mixed F/D program](../Output/rv64d_test.s) tests the register file, NaN-boxing, dependencies, flags, dynamic rounding, and ordinary and compressed doubleword transfers. Regenerate its hex using the README commands with `-march=rv64ifdc_zicsr -mabi=lp64d`.

Run `uv run sim RV64F` after setup. The runner generates temporary vectors with a [Python integer reference](../script/fp_vectors.py) that computes exact products and sums in units of 2⁻²⁹⁸. The [unit bench](../src/TB/fp_arith_checks.sv) checks result bits, all five flags, PC, destination and four-cycle latency across 16,292 arithmetic vectors and 9,852 conversion vectors. Another 6,856 vectors exercise division and square root. Their reference uses integer division with a remainder and Python’s integer square root. The bench also bounds the iterative wait at 51 cycles.

The [comparison bench](../src/TB/fp_compare_checks.sv) checks 20 classification masks and all 400 ordered pairs for each of five binary operations. Expected results use the table order and class masks. The [comparison program](../Output/rv64f_compare.s) checks forwarding, sticky flags, Clean and Dirty transitions, a discarded integer result and an interrupted FLT.S.

The [core tests](../src/TB/rv64f_checks.sv) cover illegal access, eight alignment faults, third-source dependencies, consecutive writes to one destination, flag ordering, reset and interrupt retry. Both an add-only stream and a mixed stream of the seven pipelined add, subtract, multiply and fused operations produced 32 consecutive writebacks. Four more runs interrupt the mixed stream after one, two, three and four issues.

The [conversion program](../Output/rv64f_convert.s) writes back all eight conversions in eight consecutive cycles, alternating FP and integer destinations. It also checks dependent loads, arithmetic, dynamic rounding, status updates and an interrupt between conversions.

The [divide/square-root program](../Output/rv64f_divsqrt.s) tests dynamic rounding, mixed dependencies, accrued flags and disable after issue. The bench resets both operations in flight, interrupts division mid-iteration and interrupts square root on the ready cycle. Each retry must write back exactly once.

The [transfer](../Output/rv64f_test.s), [add/subtract](../Output/rv64f_add.s), [multiply/fused](../Output/rv64f_fma.s), [comparison](../Output/rv64f_compare.s), [conversion](../Output/rv64f_convert.s) and [divide/square-root](../Output/rv64f_divsqrt.s) programs use checked-in hex images. Regenerate them with the README assembly steps using `rv64f_test`, `rv64f_add`, `rv64f_fma`, `rv64f_compare`, `rv64f_convert` or `rv64f_divsqrt`, `-march=rv64if_zicsr` and `-mabi=lp64f`.

### Independent result and flag checks

The [optional checker](../src/TB/softfloat_check.c) compares the Python reference against [Berkeley SoftFloat](https://github.com/ucb-bar/berkeley-softfloat-3/tree/7ba7965422693f5f45b41378481f25916673d3b1) built with its RISCV specialization. The normal simulation needs no external floating-point library. Run these commands from the repository root on Linux x86-64 with a fresh SoftFloat checkout at `$SF`. A clean build directory avoids mixing specialization objects.

```bash
work=$(mktemp -d)
make -C "$SF/build/Linux-x86_64-GCC" SPECIALIZE_TYPE=RISCV
gcc -DSOFTFLOAT_FAST_INT64 -I"$SF/source/include" src/TB/softfloat_check.c \
    "$SF/build/Linux-x86_64-GCC/softfloat.a" -o "$work/check"
python3 - "$work" <<'PY'
from pathlib import Path
import sys
from script.fp_vectors import write_vectors, write_divsqrt_vectors
work = Path(sys.argv[1])
write_vectors(work / "pipe.txt")
write_divsqrt_vectors(work / "div.txt")
PY
"$work/check" "$work/pipe.txt" "$work/div.txt"
```

All 33,000 arithmetic and conversion vectors matched both SoftFloat and RTL, including all five exception bits. Setting `random_count=100000` in both calls expands this to 312,520 vectors, also checked with zero mismatches. The comparison and classification tests use their own ordered table. Assembly tests check transfers and sign injection bit-for-bit. The directed and seeded tests provide regression coverage. Formal ISA certification remains outside their scope.

### Area and timing

With F and D enabled, `uv run synth` mapped the full wrapper to 74,772 cells, including 9,464 register cells, with a total cell area of 647,898.89 µm². The historical timing estimates below predate the wider datapath.

Historical measurements used the full `pl_riscv_cpu` wrapper with the RV64I instruction ROM, Sky130A HD typical corner, 25 °C and 1.80 V. The table includes measurements from the former integer-only build. The standard build uses the mapping flow in [synth.py](../script/synth.py). The buffered experiment adds ABC `-constr` with `set_driving_cell sky130_fd_sc_hd__buf_2` and `set_load 10` (fF).

| Mapping | Register cells | Total cells | Area (µm²) | Setup slack (ns) | Hold slack (ns) |
|---|---:|---:|---:|---:|---:|
| Standard, integer-only | 6,375 | 39,000 | 350,526 | +3.765 | +0.421 |
| Standard, RV64F | 8,059 | 54,057 | 480,232 | +9.923 | +0.408 |
| Buffered, integer-only | 6,375 | 43,489 | 367,613 | +43.528 | +0.418 |
| Buffered, RV64F | 8,059 | 59,964 | 503,963 | +43.914 | +0.408 |

The standard RV64F wrapper grew by 10,992 µm² (2.3%) from the conversion milestone (469,240 µm²). The earlier shifter, adder and PC reuse saved 196 register cells before adding conversions.

For each mapping, export the flattened netlist after ABC with `write_verilog -noattr -noexpr -nodec -simple-lhs`. In OpenSTA 2.0.17 read the same Liberty file and netlist, link `pl_riscv_cpu`, apply `create_clock -name clk -period 100 [get_ports clk]` and run `report_checks -path_delay max` and `report_checks -path_delay min`. The 100 ns period is a test assumption. OpenSTA warned about the library's named default operating condition. Only the typical-corner library was loaded.

These are ideal-clock, register-to-register estimates without routed parasitics or external I/O constraints. A preliminary unbuffered mapping missed setup on a high-fanout RAM address path. The final mapping passed, but the sensitivity to logic mapping warrants timing checks after placement and routing.
