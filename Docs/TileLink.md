# TileLink migration baseline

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
