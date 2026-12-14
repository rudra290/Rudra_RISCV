# RV64 CSR unit implementation plan

**Deliverable.** A bare-metal program can execute all six Zicsr instructions on the five-stage core, observe the previous CSR value in an integer register, and observe legal writes in program order. An illegal CSR instruction produces one precise fault notification with its PC and encoding. This is the handoff for one implementation change covering RTL, integration, a runnable bench and its assembly image.

**Privilege boundary.** The hardware resets to machine mode and uses its live M/S/U mode for CSR permissions. Privileged instructions, synchronous SYSTEM exceptions, delegated interrupts, direct/vectored traps and returns execute with Bare addressing. Other integer illegal encodings, integer address faults, page translation and physical memory protection are outside this milestone. [Roadmap](../Checkpoint.md)

## Implementation and verification

The bank is in [csr_unit.sv](../src/RTL/stage3/csr_unit.sv). The execute stage owns instruction acceptance, the current privilege mode and the registered trap notification. The register map below incorporates the approved scause change from §12.1.8 of the [local privileged manual](riscv-privileged.pdf). The work-order findings record the starting point before implementation.

| Acceptance run | Observed result |
|---|---|
| Strict Verilator 5.050 RTL lint, pl_riscv_cpu | Passed with zero warnings before and after the change |
| RV64Zicsr alone and with RV64I | 1,037/1,037 CSR checks passed, including the bank permission sweep, all 64 scause interrupt/code combinations, fault drain and reset during execution |
| MODES | Five existing privilege cases and a bare-metal program with 20 ordered traps across M, S and U, including interrupt priority and store retry |
| RV64I and FIFO | 53/53 RV64I checks passed. FIFO passed at depths 1, 2, 3 and 8 |
| RV64M alone and default selector | 3/34 M checks passed. All 34 individual M outcomes matched the pre-change run. The default ran I, M and Zicsr and returned failure for M |
| Negative control | Changing the expected terminal signature in an isolated bench copy failed both legal-program runs and returned exit status 1. The original expectation passed |

Run `uv run sim RV64Zicsr` to reproduce the focused result. The bench executes the [assembly image source](../Output/zicsr_test.s) and also drives the bank directly to cover supervisor and user access permissions.

## How one instruction works

Suppose `mscratch` contains 0x10 and x5 contains 3. Executing `csrrs x6, mscratch, x5` at address P reads 0x10 in execute (E). At the rising edge ending E the bank records 0x13 and the E/M FIFO captures 0x10 for x6. A CSR read immediately behind it sees 0x13. An integer instruction consuming x6 immediately behind it gets 0x10 through memory-stage forwarding. An illegal access takes a third path: it saves P in the destination trap EPC, preserves the addressed CSR from the attempted software write and suppresses integer writeback.

### Decode and access contract

Match opcode SYSTEM (0x73). Bits 31–20 select the CSR. Bits 19–15 encode either rs1 or an unsigned five-bit immediate, and bits 11–7 encode rd. Use the forwarded, full-width rs1 in register forms. Immediate forms zero-extend the encoded field. Keep the encoded field through E even when its operand value is zero.

| funct3 | Instruction | Read intent | Write intent | Candidate write data |
|---|---|---|---|---|
| 001 / 101 | CSRRW / CSRRWI | rd differs from x0 | Always | Operand |
| 010 / 110 | CSRRS / CSRRSI | Always | Encoded source differs from zero | Old OR operand |
| 011 / 111 | CSRRC / CSRRCI | Always | Encoded source differs from zero | Old AND complement of operand |

A successful read supplies the old architectural value to rd when rd differs from x0. Check address existence and privilege even when rd is x0. An attempted write to an address with bits 11–10 equal to 11 is illegal, including when a nonzero source register contains zero. In contrast, a legal write to a writable address with fixed fields discards writes to those fields. Read suppression describes architectural intent; the combinational read mux may still produce a value. [Zicsr 2.0, CSR instructions and Table 1](https://docs.riscv.org/reference/isa/v20260120/unpriv/zicsr.html)

Use an explicit address case and require current privilege ≥ address bits 9–8 for a listed address (U=0, S=1, M=3). Reject reserved current-mode encoding 2. M can access both banks, S can access the S addresses, and U can access only the optional FP CSRs when FS is enabled. Unsupported addresses fault for every operation. Within SYSTEM, reserve funct3=000 for the separate privileged-instruction decoder. Decode ECALL, EBREAK, MRET, SRET, WFI and SFENCE.VMA there; other encodings in that group trap as illegal. Treat reserved funct3=100 as an unsupported SYSTEM encoding on the same illegal-instruction output. Preserve unrelated opcode behavior.

## Register map and chosen field policies

The following are implementation choices for this milestone. All data paths are 64 bits. Reset mutable storage to zero synchronously. Read unlisted fields as zero and ignore writes to them unless a row specifies a different behavior. Reset PC remains the existing parameter. Keep the address constants in the shared package. Scratch registers give assembly a full-width target, and the existing hart ID parameter provides a genuine read-only CSR.

| Address | CSR | Software-visible behavior |
|---|---|---|
| 0x300 / 0x100 | mstatus / sstatus | Store SIE[1], MIE[3], SPIE[5], MPIE[7], SPP[8], MPP[12:11], TVM[20], TW[21], TSR[22]. For writes of MPP=2, keep the previous MPP. Report UXL[33:32]=2 and SXL[35:34]=2 in mstatus. sstatus exposes SIE, SPIE, SPP and fixed UXL. Both views also expose shared writable FS[14:13] and read-only SD[63] (FS=3). A supervisor write preserves all machine-only fields (including TVM, TW and TSR). |
| 0x001 / 0x002 / 0x003 | fflags / frm / fcsr | With FS nonzero, U/S/M can access bits 4–0, bits 7–5 right-justified, or all eight bits respectively. Writes preserve other fields and mark FS Dirty. Arithmetic, conversions, min/max and comparisons accrue exceptions before younger CSR operations execute. FDIV.S and FDIV.D can set DZ without a trap. Comparisons and conversions to integer mark FS Dirty when they raise flags, even with rd=x0. Exact integer results preserve FS. FCLASS.S and FCLASS.D leave FS and fflags unchanged. Accesses with FS Off trap. [FP state and instructions](RV64F.md) |
| 0x301 | misa | Return zero, the standard option for an unimplemented ISA-discovery register. Writes at this machine read/write address are legal and ignored. This avoids advertising extensions from the roadmap. |
| 0x302 | medeleg | Store bits 0 through 9 (instruction, load and store misalignment and access faults, illegal instruction, breakpoint, U/S environment calls). Bit 11 and all other bits read zero. The hardware consults this mask for synchronous exceptions originating in S/U. |
| 0x303 | mideleg | Store supervisor interrupt delegation bits 1, 5 and 9. |
| 0x304 / 0x104 | mie / sie | Store enable bits 1, 3, 5, 7, 9, 11. sie reads mie masked by mideleg and the supervisor interrupt mask (bits 1, 5, 9). Writes change only currently visible bits. Changing delegation hides or reveals the underlying enables. |
| 0x344 / 0x144 | mip / sip | M software can set SSIP, STIP and SEIP. The external supervisor timer and external interrupt signals are ORed into STIP and SEIP on reads. CSR set/clear operations modify only the stored pending bits. Machine interrupt bits reflect platform inputs. The sip view exposes delegated bits and permits writes only to delegated SSIP. |
| 0x305 / 0x105 | mtvec / stvec | Independent base registers supporting Direct (0) and Vectored (1) modes. Store bits 63–2 and mode bit 0 for legal modes 0 and 1; reserved mode writes (2 or 3) select Direct while preserving BASE. In Vectored mode, interrupts jump to `BASE + 4*cause` and synchronous exceptions jump to `BASE`. |
| 0x306 / 0x106 | mcounteren / scounteren | WARL zero without hardware counters. Reads return zero and legal writes are ignored. S/U accesses to `mcounteren` and U accesses to `scounteren` trap as illegal instructions. |
| 0x30A / 0x10A | menvcfg / senvcfg | WARL zero with Bare addressing and no optional environment extensions. Reads return zero and legal writes are ignored. S/U accesses to `menvcfg` and U accesses to `senvcfg` trap as illegal instructions. |
| 0x340 / 0x140 | mscratch / sscratch | Independent full-width read/write storage. Add both constants. |
| 0x341 / 0x141 | mepc / sepc | Independent full-width values with bit 0 always zero for halfword-aligned instructions. |
| 0x342 / 0x142 | mcause / scause | Independent software-writable cause registers. For scause, preserve bit 63 and codes 0–31 (Privileged Architecture §12.1.8). Ignore larger codes. For mcause, accept exception codes 0, 2, 3, 4, 6, 8, 9, 11 and interrupt codes 1, 3, 5, 7, 9, 11 (bit 63 set). For other values preserve the previous value. Hardware trap entry writes the selected cause register. |
| 0x343 / 0x143 | mtval / stval | Independent full-width software read/write storage. |
| 0x180 | satp | Bare only. Return zero for every read. Accept writes without a fault when `mstatus.TVM=0` (or in M-mode), leaving MODE, ASID and PPN zero. Traps as illegal instruction in S-mode when `mstatus.TVM=1`. |
| 0xF14 | mhartid | Read the full HART_ID instance parameter, including nonzero values. Any instruction with write intent faults. Add the address constant. |

For aliases, calculate the instruction's candidate value from the visible old value, then merge it into the shared backing register with the alias's writable mask. For example, with mie.MTIE=1 and delegated SSIP, writing zero to sie clears SSIE while preserving MTIE. Implement one owner for each mutable field. The fixed status width bits are constants on read, including immediately after reset. [Machine-level CSR definitions](https://docs.riscv.org/reference/isa/v20260120/priv/machine.html) · [Supervisor-level CSR definitions](https://docs.riscv.org/reference/isa/v20260120/priv/supervisor.html)

## Pipeline and trap boundary

Place one CSR bank in or beside execute. Inputs are clock, reset, a one-cycle accepted-access enable, current privilege, 12-bit address, decoded operation, read/write intent and XLEN operand. Combinational outputs are the visible old value and illegal flag. Qualify the sequential write with accepted access, write intent and legality. Derive legality independently of the acceptance pulse. Pass HART_ID from the wrapper through riscv_cpu and datapath. The execute-stage privilege register drives the bank; trap entry and return change it on the same edge as the associated status updates.

1. **Decode.** Add SYSTEM and a small CSR operation enum to cpu_pkg. Carry the CSR command and raw instruction in execute_t alongside existing PC/rd. Use an explicit selector for register vs immediate input. For CSR hazard comparisons, use rs1 only on register forms and ignore rs2 for every CSR form. This preserves the existing load-use bubble for a real rs1 dependency and avoids interpreting address bits as a register dependency.
2. **Validity and reset.** Use the existing FIFO out_valid signals as stage validity. Drive D/E input validity from a valid D entry, E/M from a valid successful E instruction, and M/W from valid M. Flush all stage FIFOs on reset, suppress CPU memory/register/CSR writes during reset and preserve the wrapper's external reset-time seed writes. Keep the existing stall/flush precedence. An E instruction advances once per cycle today. Derive its acceptance from valid E, available downstream capacity, and inactive reset. FlushE discards the *next* D/E entry; it must never retrospectively cancel the current valid E instruction.
3. **Result path.** In E select the old CSR value onto the existing ALU-result lane for legal CSR instructions and select result_src=00. Preserve the existing MEM and WB muxes and their load/link/upper-immediate behavior. Qualify CSR register write with rd != 0. A CSR instruction never emits a store or ordinary branch redirect. Consecutive CSR operations need neither a scoreboard nor a pipeline drain with this single E-stage writer.
4. **Trap entry.** Before accepting the E instruction, check eligible interrupts. Otherwise, evaluate ECALL (cause 8/9/11 by current mode), EBREAK (3) and illegal SYSTEM/CSR access (2). Write the destination EPC, cause and trap value, save the prior privilege and interrupt enable, and clear the handler's global enable. Illegal instructions record their encoding, breakpoints their PC, and ECALLs and interrupts zero. Instruction access faults (1) record the failing halfword address. Misaligned loads (4), misaligned stores (6), and denied or corrupt data accesses (5/7) record the effective address in `mtval` or `stval` according to `medeleg`. Flush younger stages, suppress the interrupted or faulting instruction's effects, and let older work drain. Fetch resumes at the destination vector (Direct `BASE`, or Vectored `BASE + 4*cause` for interrupts). The public fault_valid output pulses for one cycle per trap; fault_pc, fault_cause and fault_tval describe that entry.
5. **Returns.** MRET is legal only in M. SRET is legal in M, and in S when `mstatus.TSR=0`. Each redirects to the saved EPC, restores xIE from xPIE, sets xPIE, and resets xPP to U. WFI resumes immediately in M, and in S when `mstatus.TW=0`. SFENCE.VMA completes in M, and in S when `mstatus.TVM=0`, with Bare memory. In S-mode, `TSR=1`, `TW=1`, and `TVM=1` raise illegal-instruction exceptions for `SRET`, `WFI`, and `SFENCE.VMA`/`satp` accesses respectively. All privileged SYSTEM instructions trap as illegal in U.
6. **Interrupt delivery.** The core and wrapper accept a synchronous level-sensitive irq_inputs_t port. Tie unused lines low. Mask pending bits by mie. Traps to M have priority over delegated traps to S. The destination's global enable applies when already at that privilege; lower modes may be interrupted regardless of that bit. Delegated interrupts stay masked while executing in M. Within each destination use MEI, MSI, MTI, SEI, SSI, STI priority. The interrupted PC is saved before E executes, so return retries that instruction. Hardware levels are acknowledged at their source and software pending bits through the CSR interface.

## Original CSR milestone review findings

| Priority | Evidence from the current tree | Required implementation action |
|---|---|---|
| Blocking | The CSR addresses exist, SYSTEM is absent from the opcode enum, and default decode produces zero controls. [Package, lines 12–29](../src/RTL/cpu_pkg.sv#L12-L29) · [Decoder, line 9](../src/RTL/stage2/main_decoder.sv#L9) | Extend decode and implement the register map in a dedicated stage3/csr_unit.sv. Add it to src/RTL/rtl.f before its consumer. |
| Blocking | F/D ignores output validity, and D/E accepts a packet every cycle. [Decode, lines 18–23](../src/RTL/stage2/decode_stage.sv#L18-L23) · [Execute, lines 18–24](../src/RTL/stage3/execute_stage.sv#L18-L24) | Wire validity and reset first. Verify a bubble and a real instruction at PC zero remain distinguishable. |
| High | Fetch currently selects only branch/JALR and sequential PCs. Memory writes come from the registered M packet. [Fetch, lines 14–19](../src/RTL/stage1/fetch_stage.sv#L14-L19) · [Memory, lines 15–25](../src/RTL/stage4/memory_stage.sv#L15-L25) | Integrate fault hold/drain with datapath and hazards. Exercise older and younger stores around the same fault. |
| High | The runner registers only I/M ISA benches, and builds its default selector by joining extension names. [Bench registry, line 10](../script/sim.py#L10) · [CLI, line 36](../run.py#L36) | Register Zicsr, format the default as RV64IM_Zicsr and verify default parsing. Match the existing report and exit-code convention. |
| Medium | The privileged harness checks handler signatures and includes WFI and SRET cases. [Harness, line 35](../src/TB/tb_privileged.sv#L35) · [Machine tests, line 3](../src/TB/tb_machine.sv#L3) | Give this milestone its own bench. Keep the legacy privileged harness for trap-entry/return implementation. |

## Verification and acceptance

Add tb_zicsr to src/TB/tb.f. Use one section against the standalone bank for the register map and arbitrary current privilege, and one executing a checked-in Output/zicsr_test.s and matching .hex through riscv_cpu. Use a bench-owned ROM as in the M bench and a small RAM or store monitor. Build the image with the README binutils flow substituting rv64i_zicsr and the new filenames. Reset between scenarios to establish known CSR contents and starting privilege. Use a watchdog, explicit expected check count, and an observable end signature for success. Follow the runner's +report and +waveform conventions. [M bench, lines 15–24](../src/TB/tb_rv64m.sv#L15-L24) · [Runner, lines 25–35](../script/sim.py#L25-L35)

| Check | Observable pass condition |
|---|---|
| Map and reset | Sweep every listed address from M, S, U. Read after reset, write all ones, zero and an alternating pattern. Compare against independently specified masks. Check unknown addresses in each privilege class. Reset mid-program and confirm no stale store, fault or CSR/GPR write survives. |
| Six operations | Execute each register/immediate form. Check rd's old value and a subsequent CSR read. Include rd=rs1, rd=x0, source=x0, zimm=0/31, high-bit data and a nonzero register holding zero. Check read/write intent at the bank boundary where suppression has no visible storage effect. |
| Permissions | Read nonzero mhartid with CSRRS x0-source; set/clear using nonzero register containing 0 must fault. CSRRW with rd=x0 still faults on mhartid. Check insufficient privilege and unknown read/write addresses. The rejected software write has no effect and the preloaded destination GPR stays intact. Hardware updates the trap CSRs. |
| Field policies | Cross-read/write both status views; change delegation while enable/pending bits are set; verify hidden bits survive writes via sie/sip. Check MPP=2, invalid cause, unaligned vector/EPC, misa, and an attempted Sv39 satp write. |
| Ordering | Chain ALU→CSR, load→CSR, CSR→ALU/branch/store and same-address CSR→CSR on successive instructions. Test a CSR immediately behind a taken branch and JALR. Verify exact write count and values, and absence of a fault from a squashed illegal CSR. |
| Fault delivery | Put an older GPR write and store before a bad CSR and a younger store and CSR after it. Observe the exact fault PC, cause and instruction bits, the trap-entry pulse and destination EPC, completion of older work, preserved destination, and no younger writes over several clocks. Reset and complete a new legal program. Include a reserved SYSTEM funct3 and a faulting instruction at PC zero. |

From the root, run the repository setup on a fresh checkout, then:

```bash
(cd src/RTL && verilator --lint-only --sv -Wall --top-module pl_riscv_cpu -f rtl.f)
uv run sim RV64Zicsr
uv run sim RV64I_Zicsr
uv run sim MODES
uv run sim FIFO
uv run sim RV64M
uv run sim
```

The first selector requires the current parser's named-extension form (RV64Zicsr). Require Zicsr, all 53 RV64I checks and FIFO to pass. Capture a pre-change M run and compare individual checks; the recorded baseline is 3/34. The combined default must select I, M and Zicsr and propagate any genuine M failure. Record before/after lint warnings and resolve regressions. A clean report requires the test process to exit nonzero on a deliberately mismatched expected value, then pass once restored. Update the README's supported selectors and milestone status to match demonstrated behavior.

## Original CSR plan sign-off (before RTL implementation)

**CONDITIONAL APPROVAL** for the implementation plan. The register bank fits the existing E-stage forwarding path. Approval of the RTL depends on proving that fault capture and pipeline drain preserve instruction order across both clock edges.

| Plan review dimension | /10 | Basis |
|---|---:|---|
| Scope and necessity | 8 | Agreed subset has a real program-level acceptance test. |
| Feasibility | 8 | Uses current stage boundaries and one writer. |
| Correctness and testing | 7 | Fault and alias behavior have explicit oracles; RTL evidence is pending. |
| Efficiency and performance | 7 | Reuses forwarding, but the CSR read mux adds to E timing. |
| Maintainability | 8 | One owner per mutable field and a single fault record. |
| Documentation and onboarding | 8 | Register masks, clock edges and acceptance commands are explicit. |
| Long-term fit | 7 | A later trap controller must add fault consumption and hardware CSR updates. |
| **Overall** | **7** | Ready to implement against the stated tests. |

Before RTL sign-off, (1) verify every map row and access rule, (2) demonstrate wrong-path and older-store ordering in the integrated bench, and (3) attach the lint and regression results. Optional follow-up when synthesis is available: measure the CSR read path through execute before considering another pipeline stage.
