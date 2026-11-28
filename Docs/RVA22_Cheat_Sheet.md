# RVA22 integer instruction cheat sheet

RVA22U64 and RVA22S64 share the little-endian RV64I base. This sheet gives the 64-bit behavior of the 37 instructions and 23 pseudoinstructions in the [RV32I cheat sheet](RV32I_Cheat_Sheet.pdf). See also the [RVA22 profile definitions, chapter 6](RISC-V_Profiles.pdf) and the [unprivileged ISA manual, chapters 2 and 4](riscv-unprivileged.pdf).

## Integer arithmetic and logic

`rd` is the destination register. `rs1` and `rs2` are source registers. Each holds 64 bits. Arithmetic keeps the low 64 result bits. Comparisons write 1 for true and 0 for false.

| Assembly | Result in `rd` |
| --- | --- |
| `add rd, rs1, rs2` | `rs1 + rs2` |
| `sub rd, rs1, rs2` | `rs1 - rs2` |
| `and rd, rs1, rs2` | Bitwise AND of the sources |
| `or rd, rs1, rs2` | Bitwise OR of the sources |
| `xor rd, rs1, rs2` | Bitwise XOR of the sources |
| `slt rd, rs1, rs2` | `rs1 < rs2`, signed |
| `sltu rd, rs1, rs2` | `rs1 < rs2`, unsigned |
| `sll rd, rs1, rs2` | Shift `rs1` left by `rs2[5:0]`, filling with zeros |
| `srl rd, rs1, rs2` | Shift `rs1` right by `rs2[5:0]`, filling with zeros |
| `sra rd, rs1, rs2` | Shift `rs1` right by `rs2[5:0]`, filling with copies of bit 63 |

### Immediate forms

`imm` is a signed 12-bit immediate (−2048 to 2047), sign-extended to 64 bits before use. A shift takes a separate 6-bit count, `shamt`, from 0 to 63.

| Assembly | Result in `rd` |
| --- | --- |
| `addi rd, rs1, imm` | `rs1 + imm` |
| `andi rd, rs1, imm` | Bitwise AND of `rs1` and `imm` |
| `ori rd, rs1, imm` | Bitwise OR of `rs1` and `imm` |
| `xori rd, rs1, imm` | Bitwise XOR of `rs1` and `imm` |
| `slti rd, rs1, imm` | `rs1 < imm`, signed |
| `sltiu rd, rs1, imm` | `rs1 < imm`, treating both 64-bit values as unsigned |
| `slli rd, rs1, shamt` | Shift `rs1` left by `shamt`, filling with zeros |
| `srli rd, rs1, shamt` | Shift `rs1` right by `shamt`, filling with zeros |
| `srai rd, rs1, shamt` | Shift `rs1` right by `shamt`, filling with copies of bit 63 |

### Upper immediates

`uimm20` supplies bits 31 through 12. Shifting it left 12 gives a 32-bit value with twelve low zeros. `sext32` extends that value to 64 bits by copying bit 31. `pc` is the address of the current instruction.

| Assembly | Result in `rd` |
| --- | --- |
| `lui rd, uimm20` | `sext32(uimm20 << 12)` |
| `auipc rd, uimm20` | `pc + sext32(uimm20 << 12)` |

## Branches and jumps

A taken branch sets the next PC to `target`. Otherwise execution continues at the following instruction. Branches encode the target as an even byte offset from the branch's own PC (−4096 to +4094).

| Assembly | Branch condition |
| --- | --- |
| `beq rs1, rs2, target` | `rs1 == rs2` |
| `bne rs1, rs2, target` | `rs1 != rs2` |
| `blt rs1, rs2, target` | `rs1 < rs2`, signed |
| `bltu rs1, rs2, target` | `rs1 < rs2`, unsigned |
| `bge rs1, rs2, target` | `rs1 >= rs2`, signed |
| `bgeu rs1, rs2, target` | `rs1 >= rs2`, unsigned |

Both 32-bit jump encodings below write `pc + 4` to `rd`. Using `x0` as the destination discards the return address.

| Assembly | Jump destination |
| --- | --- |
| `jal rd, target` | `target`, encoded as an even byte offset from `pc` (−1,048,576 to +1,048,574) |
| `jalr rd, offset(rs1)` | `(rs1 + offset) & ~1`, using the original `rs1` and a signed 12-bit byte offset |

## Loads and stores

The effective byte address is `rs1 + offset`, where `offset` is a signed 12-bit immediate. A word is 32 bits on RVA22.

| Assembly | Memory operation |
| --- | --- |
| `lb rd, offset(rs1)` | Load 8 bits and sign-extend to 64 bits |
| `lbu rd, offset(rs1)` | Load 8 bits and zero-extend to 64 bits |
| `lh rd, offset(rs1)` | Load 16 bits and sign-extend to 64 bits |
| `lhu rd, offset(rs1)` | Load 16 bits and zero-extend to 64 bits |
| `lw rd, offset(rs1)` | Load 32 bits and sign-extend to 64 bits |
| `sb rs2, offset(rs1)` | Store the low 8 bits of `rs2` |
| `sh rs2, offset(rs1)` | Store the low 16 bits of `rs2` |
| `sw rs2, offset(rs1)` | Store the low 32 bits of `rs2` |

## Pseudoinstructions

| Assembly | Meaning | Base instruction or expansion |
| --- | --- | --- |
| `nop` | No operation | `addi x0, x0, 0` |
| `li rd, constant` | Load a 64-bit constant | `addi rd, x0, constant` for a signed 12-bit constant. Other values can take several instructions. |
| `mv rd, rs` | Copy `rs` | `addi rd, rs, 0` |
| `not rd, rs` | Invert every bit | `xori rd, rs, -1` |
| `neg rd, rs` | Negate `rs` | `sub rd, x0, rs` |
| `seqz rd, rs` | Set if `rs == 0` | `sltiu rd, rs, 1` |
| `snez rd, rs` | Set if `rs != 0` | `sltu rd, x0, rs` |
| `sltz rd, rs` | Set if `rs < 0` (signed) | `slt rd, rs, x0` |
| `sgtz rd, rs` | Set if `rs > 0` (signed) | `slt rd, x0, rs` |

| Assembly | Branch condition | Base instruction |
| --- | --- | --- |
| `beqz rs, target` | `rs == 0` | `beq rs, x0, target` |
| `bnez rs, target` | `rs != 0` | `bne rs, x0, target` |
| `blez rs, target` | `rs <= 0`, signed | `bge x0, rs, target` |
| `bgez rs, target` | `rs >= 0`, signed | `bge rs, x0, target` |
| `bltz rs, target` | `rs < 0`, signed | `blt rs, x0, target` |
| `bgtz rs, target` | `rs > 0`, signed | `blt x0, rs, target` |
| `bgt rs1, rs2, target` | `rs1 > rs2`, signed | `blt rs2, rs1, target` |
| `bgtu rs1, rs2, target` | `rs1 > rs2`, unsigned | `bltu rs2, rs1, target` |
| `ble rs1, rs2, target` | `rs1 <= rs2`, signed | `bge rs2, rs1, target` |
| `bleu rs1, rs2, target` | `rs1 <= rs2`, unsigned | `bgeu rs2, rs1, target` |

| Assembly | Meaning | Base instruction or expansion |
| --- | --- | --- |
| `j target` | Jump to a label | `jal x0, target` |
| `jr rs` | Jump via a register | `jalr x0, 0(rs)` |
| `call target` | Call a subroutine, saving the return address in `ra` | Usually `auipc` followed by `jalr`. The linker can shorten the pair to `jal ra, target` when in range. |
| `ret` | Return to the caller | `jalr x0, 0(ra)` |

## Integer registers

| Register | ABI name | Role |
| --- | --- | --- |
| `x0` | `zero` | Always reads as zero. Writes are discarded. |
| `x1` | `ra` | Return address |
| `x2` | `sp` | Stack pointer |
| `x3` | `gp` | Global pointer |
| `x4` | `tp` | Thread pointer |
| `x5`–`x7` | `t0`–`t2` | Temporaries, caller-saved |
| `x8` | `s0` / `fp` | Callee-saved register and optional frame pointer |
| `x9` | `s1` | Callee-saved register |
| `x10`–`x11` | `a0`–`a1` | First two integer arguments and integer return values |
| `x12`–`x17` | `a2`–`a7` | Remaining integer arguments |
| `x18`–`x27` | `s2`–`s11` | Callee-saved registers |
| `x28`–`x31` | `t3`–`t6` | Temporaries, caller-saved |

Register names and roles follow the [RISC-V ABI integer register convention](https://riscv-non-isa.github.io/riscv-elf-psabi-doc/#_integer_register_convention).
