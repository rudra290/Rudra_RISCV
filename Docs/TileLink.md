# TileLink memory system

`pl_riscv_cpu` instantiates the processor, a two-master crossbar, two TL-UL adapters and the storage arrays. The bare `riscv_cpu` has no internal ROM or RAM.

```text
    riscv_cpu                                  pl_riscv_cpu
  ┌────────────────────────────┐
  │ decode ◄── 4-entry FIFO    │              ┌──────────────┐
  │            ▲               │  i_req/i_rsp │              ├── ROM adapter ── IMEM
  │      aligner ◄── fetch     ├──────────────┤  TileLink    │
  │                            │  d_req/d_rsp │  crossbar    ├── RAM adapter ── DMEM
  │ execute ── LSU ── writeback├──────────────┤              │
  └────────────────────────────┘              └──────────────┘
```

## Connecting a bare core

Use the packed [TL-UL types](../src/RTL/tilelink/tl_pkg.sv) instead of the old direct memory ports. Each link has one outgoing `tl_h2d_t` containing A valid, A payload and D ready, plus one incoming `tl_d2h_t` containing A ready, D valid and D payload. Both use 64-bit byte addresses, 64-bit little-endian data and an eight-bit lane mask. A transfer occurs at a rising edge with both valid and ready high. Reset the targets, interconnect and core together to discard outstanding transactions.

| Port | Source IDs | A requests | D responses |
| --- | --- | --- | --- |
| Instruction | 0–3 | Aligned 8-byte Get | AccessAckData |
| Data | 4 | Aligned 1, 2, 4 or 8-byte Get or PutFullData | AccessAckData or AccessAck |

External responders must echo size and source and supply exactly one response per accepted request. A reply can coincide with request acceptance. The RAM adapter also accepts PutPartialData. The CPU issues full transfers of the requested size even for byte stores. This implementation uses single-beat TL-UL and has no cache, atomic operations or coherence channels.

The crossbar arbitrates each target independently and routes D by source bit 2. Simultaneous instruction and data requests to different targets can both proceed. Each target has a response pipeline with configurable depth (`I_LATENCY` for ROM, `D_LATENCY` for RAM). Depth zero ties request acceptance to response acceptance.

## Execution and ordering

- Fetch reserves a 64-bit slot for each read. Responses can return out of order. The aligner consumes slots in issue order and saves a low halfword when an instruction crosses an eight-byte boundary.
- The separate four-entry FIFO holds complete instructions with PC, fall-through PC, prediction and any fetch error. Decode pops only when it can advance. The read slots bound further prefetch while the instruction FIFO is full.
- A taken prediction restarts the read stream. An execute redirect also flushes queued and partially assembled instructions. Obsolete requests keep their IDs until the replies drain. Their errors cannot trigger traps.
- The LSU holds one memory operation through D acknowledgment. Execute retains forwarded operands during stalls. A rejected load or store suppresses writeback and takes priority over younger work. A split instruction fault saves the start PC and reports the failing halfword address. See [trap handling](CSR.md).

## Address maps

| Region | Default, `UNIFIED=0` | Shared, `UNIFIED=1` |
| --- | --- | --- |
| Program ROM | I port, 0x0000–0x07ff | Both ports, 0x0000–0x07ff |
| Boot ROM | I port, 0x0800–0x0807 | Both ports, 0x0800–0x080f |
| 256-byte data RAM | D port, address modulo 256 | Both ports, 0x10000000–0x100000ff |
| Initial stack pointer | 0x100 | 0x10000100 |

The default map preserves the existing program images. In unified mode a store to ROM or an access outside these windows returns a denied response. The application can execute from preloaded RAM. Use side-effect-free targets for speculative instruction reads. There is no instruction-stream synchronization for self-modifying code.

During reset, `Ext_MemWrite` seeds an aligned 32-bit RAM word on the rising edge. Use physical RAM addresses in unified mode. During execution, `MemWrite` traces store request acceptance, including requests that may subsequently be denied. `WriteData` traces the unshifted operand and `DataAdr` the effective address. `ReadData` exposes the raw D data beat, with subword selection and extension performed in the LSU. The core's `store_monitor` is a trace output only.

## Unified example

Set `UNIFIED=1` on the wrapper. The [linked example](../Output/unified.s) reads 41 from ROM, stores and reloads it on the stack, writes 42 to 0x10000008 and loops. The boot code uses LUI and ADDI to form the stack pointer, then jumps to zero. Padding brings the boot image to two whole beats. The [linker script](../Output/unified.ld) places code and constants in ROM. Software that uses initialized RAM or BSS must also arrange loading or clearing it.

Rebuild the checked-in images from the repository root with GNU RISC-V binutils on a little-endian host.

```bash
riscv64-unknown-elf-as -march=rv64i -mabi=lp64 Output/unified.s -o /tmp/rtl-unified.o
riscv64-unknown-elf-ld --no-relax -T Output/unified.ld /tmp/rtl-unified.o -o /tmp/rtl-unified.elf
for section in boot text; do
  riscv64-unknown-elf-objcopy -O binary -j .$section /tmp/rtl-unified.elf /tmp/rtl-unified.bin
  od -An -v -w4 -tx4 /tmp/rtl-unified.bin | tr -d ' ' > Output/unified_$section.hex
done
```

## Verification

After `python3 setup.py`, run `uv run sim TILELINK`. This checks the protocol adapters, arbitration, all legal LSU lanes, split instruction assembly, reordered fetches, redirects, exception priority and both maps. The CPU replay test records the RV64I retirement and data request sequence at zero latency. It compares the sequence at one, two and five cycles, then with randomized 1–20 cycle response timers and randomized A backpressure. The unified bench also seeds RAM with a callable routine and checks ROM protection and an unmapped load.

Run `uv run sim`, `uv run sim FIFO`, `uv run sim MODES` and `uv run sim BPU` for the original regression. Each invocation replaces `results.txt`.

## TileLink migration baseline

Verilator 5.050, commit `953c3a8`, before adding the TL-UL ports. The acceptance criteria are the architectural results below. Fetch and load/store cycle counts can change.

- `tb_bpu` — BPU: 19/19 unit and pipeline checks passed
- `tb_fifo` — depths 1, 2, 3, 8 passed
- `tb_modes` — 5 privileged cases and 22 ordered M/S/U traps in each of Direct and Vectored modes passed
- `tb_rv64c` — RV64C: mixed-width execution, link addresses and trap returns passed
- `tb_rv64d` — 41322 arithmetic/conversion and 2020 compare/classify vectors, FP state, transfers, hazards and traps passed
- `tb_rv64f` — 33000 arithmetic/conversion and 2020 compare/classify vectors, FP state, transfers, hazards and traps passed
- `tb_rv64i_sim` — 53/53 integer execution checks passed
- `tb_rv64m` — RV64M: 34/34 writeback checks passed, divide retry passed
- `tb_zicsr` — RV64Zicsr: 1287/1287 bank and pipeline checks passed
