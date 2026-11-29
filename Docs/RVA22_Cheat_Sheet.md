# RVA22 instruction reference card

RVA22U64 and RVA22S64 share the little-endian RV64I base and the M, A, F, D, and C extensions. This sheet follows the instruction families in the five-page reference card and includes their RV64 width variants. [Reference card](RISCV_CARD.pdf) · [RVA22 profiles, chapter 6](RISC-V_Profiles.pdf) · [Unprivileged ISA manual](riscv-unprivileged.pdf)

## Core instruction formats

Read each row from bit 31 (left) to bit 0 (right). Braces concatenate fields in the order shown. B- and J-type offsets have an implicit zero at bit 0.

| Format | 31–25 | 24–20 | 19–15 | 14–12 | 11–7 | 6–0 |
| --- | --- | --- | --- | --- | --- | --- |
| R | `funct7` | `rs2` | `rs1` | `funct3` | `rd` | `opcode` |
| I | `imm[11:5]` | `imm[4:0]` | `rs1` | `funct3` | `rd` | `opcode` |
| S | `imm[11:5]` | `rs2` | `rs1` | `funct3` | `imm[4:0]` | `opcode` |
| B | `{imm[12], imm[10:5]}` | `rs2` | `rs1` | `funct3` | `{imm[4:1], imm[11]}` | `opcode` |
| U | `imm[31:25]` | `imm[24:20]` | `imm[19:15]` | `imm[14:12]` | `rd` | `opcode` |
| J | `{imm[20], imm[10:5]}` | `{imm[4:1], imm[11]}` | `imm[19:15]` | `imm[14:12]` | `rd` | `opcode` |
| R4 (fused FP) | `{rs3, fmt}` | `rs2` | `rs1` | `rm` | `rd` | `opcode` |

## RV64I base integer instructions

`rd` is the destination. `rs1` and `rs2` are 64-bit sources. Opcodes below are binary. Function fields are hexadecimal unless marked as bit patterns. A dash means the instruction has no fixed function value in that field.

### Arithmetic and logic

Arithmetic keeps the low 64 result bits. Integer comparisons produce 0 or 1. An `imm` operand is signed (−2048 to 2047) and extends to 64 bits before use, including in `sltiu`. Full-width register shifts take their count from `rs2[5:0]`. Immediate shifts encode the same 0–63 range in bits 25–20.

| Assembly | Fmt | Opcode | funct3 | Upper function bits | Result in `rd` |
| --- | --- | --- | --- | --- | --- |
| `add rd, rs1, rs2` | R | `0110011` | `0` | `funct7=00` | `rs1 + rs2` |
| `sub rd, rs1, rs2` | R | `0110011` | `0` | `funct7=20` | `rs1 - rs2` |
| `xor rd, rs1, rs2` | R | `0110011` | `4` | `funct7=00` | Bitwise XOR |
| `or rd, rs1, rs2` | R | `0110011` | `6` | `funct7=00` | Bitwise OR |
| `and rd, rs1, rs2` | R | `0110011` | `7` | `funct7=00` | Bitwise AND |
| `sll rd, rs1, rs2` | R | `0110011` | `1` | `funct7=00` | Shift left, fill with zeros |
| `srl rd, rs1, rs2` | R | `0110011` | `5` | `funct7=00` | Shift right, fill with zeros |
| `sra rd, rs1, rs2` | R | `0110011` | `5` | `funct7=20` | Shift right, replicate bit 63 |
| `slt rd, rs1, rs2` | R | `0110011` | `2` | `funct7=00` | `rs1 < rs2`, signed |
| `sltu rd, rs1, rs2` | R | `0110011` | `3` | `funct7=00` | `rs1 < rs2`, unsigned |
| `addi rd, rs1, imm` | I | `0010011` | `0` | — | `rs1 + imm` |
| `xori rd, rs1, imm` | I | `0010011` | `4` | — | Bitwise XOR with `imm` |
| `ori rd, rs1, imm` | I | `0010011` | `6` | — | Bitwise OR with `imm` |
| `andi rd, rs1, imm` | I | `0010011` | `7` | — | Bitwise AND with `imm` |
| `slli rd, rs1, shamt` | I | `0010011` | `1` | `funct6=00` | Shift left by `shamt`, fill with zeros |
| `srli rd, rs1, shamt` | I | `0010011` | `5` | `funct6=00` | Shift right by `shamt`, fill with zeros |
| `srai rd, rs1, shamt` | I | `0010011` | `5` | `funct6=10` | Shift right by `shamt`, replicate bit 63 |
| `slti rd, rs1, imm` | I | `0010011` | `2` | — | `rs1 < imm`, signed |
| `sltiu rd, rs1, imm` | I | `0010011` | `3` | — | `rs1 < imm`, unsigned |

RV64 word forms compute a 32-bit result and sign-extend it to 64 bits. Word shifts use five count bits (0–31). `funct6` occupies bits 31–26 and `funct7` occupies bits 31–25.

| Assembly | Fmt | Opcode | funct3 | Upper function bits | Word operation |
| --- | --- | --- | --- | --- | --- |
| `addw rd, rs1, rs2` | R | `0111011` | `0` | `funct7=00` | Add |
| `subw rd, rs1, rs2` | R | `0111011` | `0` | `funct7=20` | Subtract |
| `sllw rd, rs1, rs2` | R | `0111011` | `1` | `funct7=00` | Shift left |
| `srlw rd, rs1, rs2` | R | `0111011` | `5` | `funct7=00` | Shift right logically |
| `sraw rd, rs1, rs2` | R | `0111011` | `5` | `funct7=20` | Shift right, replicate bit 31 |
| `addiw rd, rs1, imm` | I | `0011011` | `0` | — | Add immediate |
| `slliw rd, rs1, shamt` | I | `0011011` | `1` | `funct7=00` | Shift left by immediate |
| `srliw rd, rs1, shamt` | I | `0011011` | `5` | `funct7=00` | Shift right logically by immediate |
| `sraiw rd, rs1, shamt` | I | `0011011` | `5` | `funct7=20` | Shift right by immediate, replicate bit 31 |

### Loads and stores

The effective byte address is `rs1 + off`, with `off` a signed 12-bit immediate. A word is 32 bits and a doubleword is 64 bits.

| Assembly | Fmt | Opcode | funct3 | Memory operation |
| --- | --- | --- | --- | --- |
| `lb rd, off(rs1)` | I | `0000011` | `0` | Load 8 bits, sign-extend |
| `lh rd, off(rs1)` | I | `0000011` | `1` | Load 16 bits, sign-extend |
| `lw rd, off(rs1)` | I | `0000011` | `2` | Load 32 bits, sign-extend |
| `ld rd, off(rs1)` | I | `0000011` | `3` | Load 64 bits |
| `lbu rd, off(rs1)` | I | `0000011` | `4` | Load 8 bits, zero-extend |
| `lhu rd, off(rs1)` | I | `0000011` | `5` | Load 16 bits, zero-extend |
| `lwu rd, off(rs1)` | I | `0000011` | `6` | Load 32 bits, zero-extend |
| `sb rs2, off(rs1)` | S | `0100011` | `0` | Store low 8 bits |
| `sh rs2, off(rs1)` | S | `0100011` | `1` | Store low 16 bits |
| `sw rs2, off(rs1)` | S | `0100011` | `2` | Store low 32 bits |
| `sd rs2, off(rs1)` | S | `0100011` | `3` | Store all 64 bits |

### Branches, jumps, upper immediates, and system instructions

`pc` is the address of the instruction. Branches reach even byte offsets from −4096 to +4094 and fall through when the condition is false. `jal` reaches even byte offsets from −1,048,576 to +1,048,574. `jalr` takes a signed 12-bit byte offset. `upper` is the 32-bit value `uimm20 << 12`, sign-extended to 64 bits.

| Assembly | Fmt | Opcode | funct3 | Effect |
| --- | --- | --- | --- | --- |
| `beq rs1, rs2, target` | B | `1100011` | `0` | Branch if equal |
| `bne rs1, rs2, target` | B | `1100011` | `1` | Branch if unequal |
| `blt rs1, rs2, target` | B | `1100011` | `4` | Branch if `rs1 < rs2`, signed |
| `bge rs1, rs2, target` | B | `1100011` | `5` | Branch if `rs1 >= rs2`, signed |
| `bltu rs1, rs2, target` | B | `1100011` | `6` | Branch if `rs1 < rs2`, unsigned |
| `bgeu rs1, rs2, target` | B | `1100011` | `7` | Branch if `rs1 >= rs2`, unsigned |
| `jal rd, target` | J | `1101111` | — | Write `pc + 4` to `rd` and jump to `target` |
| `jalr rd, off(rs1)` | I | `1100111` | `0` | Jump to `(rs1 + off) & ~1` using the original `rs1`, and write `pc + 4` to `rd` |
| `lui rd, uimm20` | U | `0110111` | — | `rd = upper` |
| `auipc rd, uimm20` | U | `0010111` | — | `rd = pc + upper` |
| `ecall` | I | `1110011` | `0` | Environment-call exception. `imm=0`, `rs1=rd=0` |
| `ebreak` | I | `1110011` | `0` | Breakpoint exception or debug entry. `imm=1`, `rs1=rd=0` |
| `fence pred, succ` | I | `0001111` | `0` | Order selected predecessor accesses before successor accesses. Normal fence has `fm=0`, `rs1=rd=0`. |

## M · Integer multiplication and division

Use `op rd, rs1, rs2`. All rows use R format and `funct7=01`. Full-width multiplication has a 128-bit intermediate product. Word operations use the low 32 bits of both sources and sign-extend the result, including for `divuw` and `remuw`.

| Instruction | Opcode | funct3 | Result in `rd` |
| --- | --- | --- | --- |
| `mul` | `0110011` | `0` | Low 64 bits of product |
| `mulh` | `0110011` | `1` | High 64 bits, signed × signed |
| `mulhsu` | `0110011` | `2` | High 64 bits, signed `rs1` × unsigned `rs2` |
| `mulhu` | `0110011` | `3` | High 64 bits, unsigned × unsigned |
| `div` | `0110011` | `4` | Signed quotient, rounded toward zero |
| `divu` | `0110011` | `5` | Unsigned quotient |
| `rem` | `0110011` | `6` | Signed remainder, with the dividend's sign when nonzero |
| `remu` | `0110011` | `7` | Unsigned remainder |
| `mulw` | `0111011` | `0` | Low 32 bits of product |
| `divw` | `0111011` | `4` | Signed word quotient |
| `divuw` | `0111011` | `5` | Unsigned word quotient |
| `remw` | `0111011` | `6` | Signed word remainder |
| `remuw` | `0111011` | `7` | Unsigned word remainder |

Division by zero gives an all-ones quotient and the dividend as remainder at the operation width. Signed minimum divided by −1 gives the signed minimum and a zero remainder.

## A · Atomic memory operations

All rows use R format and opcode `0101111`. Bits 31–27 select `funct5`. Bit 26 is acquire (`aq`) and bit 25 is release (`rl`). Append `.aq`, `.rl`, or `.aqrl` after the width suffix to request ordering in the accessed address domain. Width `.w` has `funct3=2` and width `.d` has `funct3=3`. Word loads and AMOs sign-extend the old memory word into `rd`. In the table, `old` is the memory value at `rs1` and `src` is `rs2` at the selected width.

| Word / doubleword | Operands | funct5 | Effect |
| --- | --- | --- | --- |
| `lr.w` / `lr.d` | `rd, (rs1)` | `02` | Read `old` into `rd` and establish a reservation. Encoded `rs2=0`. |
| `sc.w` / `sc.d` | `rd, rs2, (rs1)` | `03` | Success stores `src` and writes 0 to `rd`. Failure leaves memory unchanged and writes a nonzero status. |
| `amoswap.w` / `amoswap.d` | `rd, rs2, (rs1)` | `01` | Return `old` and store `src` |
| `amoadd.w` / `amoadd.d` | `rd, rs2, (rs1)` | `00` | Return `old` and store `old + src` |
| `amoand.w` / `amoand.d` | `rd, rs2, (rs1)` | `0c` | Return `old` and store bitwise AND |
| `amoor.w` / `amoor.d` | `rd, rs2, (rs1)` | `08` | Return `old` and store bitwise OR |
| `amoxor.w` / `amoxor.d` | `rd, rs2, (rs1)` | `04` | Return `old` and store bitwise XOR |
| `amomin.w` / `amomin.d` | `rd, rs2, (rs1)` | `10` | Return `old` and store the signed minimum |
| `amomax.w` / `amomax.d` | `rd, rs2, (rs1)` | `14` | Return `old` and store the signed maximum |

## F and D · Floating-point operations

`fd`, `fs1`, `fs2`, and `fs3` are floating-point registers. `.s` selects binary32 (`fmt=00` in binary) and `.d` selects binary64 (`fmt=01`). A single-precision result in a 64-bit FP register has all ones in bits 63–32 (NaN-boxing). `rm` occupies bits 14–12 on instructions that round. Its encodings are 0 nearest/even, 1 toward zero, 2 down, 3 up, 4 nearest/ties to maximum magnitude, and 7 for the current `frm` setting.

| Instruction(s) | Operands | Fmt | Opcode | funct3 | Operation |
| --- | --- | --- | --- | --- | --- |
| `flw` / `fld` | `fd, off(rs1)` | I | `0000111` | `2` / `3` | Load 32 / 64 bits from memory |
| `fsw` / `fsd` | `fs2, off(rs1)` | S | `0100111` | `2` / `3` | Store low 32 / all 64 bits |
| `fmadd.s` / `fmadd.d` | `fd, fs1, fs2, fs3` | R4 | `1000011` | `rm` | `(fs1 × fs2) + fs3`, rounded once |
| `fmsub.s` / `fmsub.d` | `fd, fs1, fs2, fs3` | R4 | `1000111` | `rm` | `(fs1 × fs2) − fs3`, rounded once |
| `fnmsub.s` / `fnmsub.d` | `fd, fs1, fs2, fs3` | R4 | `1001011` | `rm` | `−(fs1 × fs2) + fs3`, rounded once |
| `fnmadd.s` / `fnmadd.d` | `fd, fs1, fs2, fs3` | R4 | `1001111` | `rm` | `−(fs1 × fs2) − fs3`, rounded once |

The remaining FP operations use R format and opcode `1010011`. Bits 31–27 hold `funct5` and bits 26–25 hold `fmt`. The conversion rows give the fixed `rs2` field for each integer type.

| Instruction(s) | Operands | funct5 | funct3 | Operation |
| --- | --- | --- | --- | --- |
| `fadd.s` / `fadd.d` | `fd, fs1, fs2` | `00` | `rm` | Add |
| `fsub.s` / `fsub.d` | `fd, fs1, fs2` | `01` | `rm` | Subtract |
| `fmul.s` / `fmul.d` | `fd, fs1, fs2` | `02` | `rm` | Multiply |
| `fdiv.s` / `fdiv.d` | `fd, fs1, fs2` | `03` | `rm` | Divide |
| `fsqrt.s` / `fsqrt.d` | `fd, fs1` | `0b` | `rm` | Square root, encoded `rs2=0` |
| `fsgnj.s` / `fsgnj.d` | `fd, fs1, fs2` | `04` | `0` | Magnitude of `fs1`, sign of `fs2` |
| `fsgnjn.s` / `fsgnjn.d` | `fd, fs1, fs2` | `04` | `1` | Magnitude of `fs1`, inverted sign of `fs2` |
| `fsgnjx.s` / `fsgnjx.d` | `fd, fs1, fs2` | `04` | `2` | Magnitude of `fs1`, XOR of both signs |
| `fmin.s` / `fmin.d` | `fd, fs1, fs2` | `05` | `0` | Minimum |
| `fmax.s` / `fmax.d` | `fd, fs1, fs2` | `05` | `1` | Maximum |
| `fcvt.s.w` / `fcvt.d.w` | `fd, rs1` | `1a` | `rm` | Convert a signed 32-bit integer to FP. Encoded `rs2=0`. |
| `fcvt.s.wu` / `fcvt.d.wu` | `fd, rs1` | `1a` | `rm` | Convert an unsigned 32-bit integer to FP. Encoded `rs2=1`. |
| `fcvt.s.l` / `fcvt.d.l` | `fd, rs1` | `1a` | `rm` | Convert a signed 64-bit integer to FP. Encoded `rs2=2`. |
| `fcvt.s.lu` / `fcvt.d.lu` | `fd, rs1` | `1a` | `rm` | Convert an unsigned 64-bit integer to FP. Encoded `rs2=3`. |
| `fcvt.w.s` / `fcvt.w.d` | `rd, fs1` | `18` | `rm` | Convert FP to a signed 32-bit integer and sign-extend the word result. Encoded `rs2=0`. |
| `fcvt.wu.s` / `fcvt.wu.d` | `rd, fs1` | `18` | `rm` | Convert FP to an unsigned 32-bit integer and sign-extend the word result. Encoded `rs2=1`. |
| `fcvt.l.s` / `fcvt.l.d` | `rd, fs1` | `18` | `rm` | Convert FP to a signed 64-bit integer. Encoded `rs2=2`. |
| `fcvt.lu.s` / `fcvt.lu.d` | `rd, fs1` | `18` | `rm` | Convert FP to an unsigned 64-bit integer. Encoded `rs2=3`. |
| `fmv.x.w` / `fmv.x.d` | `rd, fs1` | `1c` | `0` | Copy raw FP bits to integer. Word form sign-extends. Encoded `rs2=0`. |
| `fmv.w.x` / `fmv.d.x` | `fd, rs1` | `1e` | `0` | Copy low 32 / all 64 integer bits to FP. Encoded `rs2=0`. |
| `feq.s` / `feq.d` | `rd, fs1, fs2` | `14` | `2` | Write 1 if equal, else 0 |
| `flt.s` / `flt.d` | `rd, fs1, fs2` | `14` | `1` | Write 1 if less, else 0 |
| `fle.s` / `fle.d` | `rd, fs1, fs2` | `14` | `0` | Write 1 if less or equal, else 0 |
| `fclass.s` / `fclass.d` | `rd, fs1` | `1c` | `1` | Set exactly one class bit in `rd`. Encoded `rs2=0`. |

For `fclass`, bits 0 through 9 denote −∞, negative normal, negative subnormal, −0, +0, positive subnormal, positive normal, +∞, signaling NaN, and quiet NaN, in that order.

## C · 16-bit compressed instructions

The low two bits select the quadrant (`Q`). The table shows field order from bit 15 to bit 2, followed by `Q` in bits 1–0. A prime denotes a 3-bit register field mapping to `x8`–`x15`. Immediate pieces are arranged per instruction.

| Format | Fields, most significant first (width in bits) |
| --- | --- |
| CR | `funct4(4)  rd/rs1(5)  rs2(5)  Q(2)` |
| CI | `funct3(3)  imm(1)  rd/rs1(5)  imm(5)  Q(2)` |
| CSS | `funct3(3)  imm(6)  rs2(5)  Q(2)` |
| CIW | `funct3(3)  imm(8)  rd′(3)  Q(2)` |
| CL / CS | `funct3(3)  imm(3)  rs1′(3)  imm(2)  rd′/rs2′(3)  Q(2)` |
| CA | `funct6(6)  rd′/rs1′(3)  funct2(2)  rs2′(3)  Q(2)` |
| CB | `funct3(3)  imm/subop(3)  rs1′(3)  imm(5)  Q(2)` |
| CJ | `funct3(3)  jump_offset(11)  Q(2)` |

### Compressed decode and equivalents

`Q` and function fields below are binary. `off` is the byte displacement written in assembly. Word offsets are unsigned multiples of 4, doubleword offsets are unsigned multiples of 8, and branch/jump offsets are signed multiples of 2. The branch range is −256 to +254 bytes and the jump range is −2048 to +2046 bytes. For `c.li`, `c.addi`, `c.addiw`, and `c.andi`, `imm` is a signed six-bit value (−32 to 31).

| Assembly | Fmt | Q | [15:13] | Additional decode / effect |
| --- | --- | --- | --- | --- |
| `c.addi4spn rd′, sp, imm` | CIW | `00` | `000` | `addi rd′, sp, imm`. Positive multiple of 4, up to 1020. |
| `c.lw rd′, off(rs1′)` | CL | `00` | `010` | `lw rd′, off(rs1′)` |
| `c.ld rd′, off(rs1′)` | CL | `00` | `011` | `ld rd′, off(rs1′)` |
| `c.sw rs2′, off(rs1′)` | CS | `00` | `110` | `sw rs2′, off(rs1′)` |
| `c.sd rs2′, off(rs1′)` | CS | `00` | `111` | `sd rs2′, off(rs1′)` |
| `c.nop` | CI | `01` | `000` | `rd=0`, `imm=0`. Equivalent to `addi x0, x0, 0`. |
| `c.addi rd, imm` | CI | `01` | `000` | `addi rd, rd, imm`. Ordinary form has nonzero `rd` and `imm`. |
| `c.addiw rd, imm` | CI | `01` | `001` | `addiw rd, rd, imm` with `rd≠0`. RV32C uses this slot for `c.jal`. |
| `c.li rd, imm` | CI | `01` | `010` | `addi rd, x0, imm` |
| `c.addi16sp sp, imm` | CI | `01` | `011` | `rd=sp`. Add a nonzero multiple of 16 from −512 to +496 to `sp`. |
| `c.lui rd, uimm20` | CI | `01` | `011` | `lui rd, uimm20`. Ordinary form has `rd≠x0,sp` and a nonzero sign-extended six-bit upper immediate. |
| `c.srli rd′, shamt` | CB | `01` | `100` | `[11:10]=00`. `srli rd′, rd′, shamt` |
| `c.srai rd′, shamt` | CB | `01` | `100` | `[11:10]=01`. `srai rd′, rd′, shamt` |
| `c.andi rd′, imm` | CB | `01` | `100` | `[11:10]=10`. `andi rd′, rd′, imm` |
| `c.sub rd′, rs2′` | CA | `01` | `100` | `[12:10]=011`, `[6:5]=00`. Subtract. |
| `c.xor rd′, rs2′` | CA | `01` | `100` | `[12:10]=011`, `[6:5]=01`. Bitwise XOR. |
| `c.or rd′, rs2′` | CA | `01` | `100` | `[12:10]=011`, `[6:5]=10`. Bitwise OR. |
| `c.and rd′, rs2′` | CA | `01` | `100` | `[12:10]=011`, `[6:5]=11`. Bitwise AND. |
| `c.subw rd′, rs2′` | CA | `01` | `100` | `[12:10]=111`, `[6:5]=00`. Subtract words, sign-extend. |
| `c.addw rd′, rs2′` | CA | `01` | `100` | `[12:10]=111`, `[6:5]=01`. Add words, sign-extend. |
| `c.j target` | CJ | `01` | `101` | Jump to `target` |
| `c.beqz rs1′, target` | CB | `01` | `110` | Branch if `rs1′ == 0` |
| `c.bnez rs1′, target` | CB | `01` | `111` | Branch if `rs1′ != 0` |
| `c.slli rd, shamt` | CI | `10` | `000` | `slli rd, rd, shamt` |
| `c.lwsp rd, off(sp)` | CI | `10` | `010` | `lw rd, off(sp)` with `rd≠0` |
| `c.ldsp rd, off(sp)` | CI | `10` | `011` | `ld rd, off(sp)` with `rd≠0` |
| `c.jr rs1` | CR | `10` | `100` | Bit 12=0, `rs1≠0`, `rs2=0`. Jump to `rs1 & ~1`. |
| `c.mv rd, rs2` | CR | `10` | `100` | Bit 12=0, `rd≠0`, `rs2≠0`. Copy `rs2` into `rd`. |
| `c.ebreak` | CR | `10` | `100` | Bit 12=1, `rd=rs2=0`. Breakpoint. |
| `c.jalr rs1` | CR | `10` | `100` | Bit 12=1, `rs1≠0`, `rs2=0`. Jump to `rs1 & ~1` and write **`pc + 2`** to `ra`. |
| `c.add rd, rs2` | CR | `10` | `100` | Bit 12=1, `rd≠0`, `rs2≠0`. Add `rs2` to `rd`. |
| `c.swsp rs2, off(sp)` | CSS | `10` | `110` | `sw rs2, off(sp)` |
| `c.sdsp rs2, off(sp)` | CSS | `10` | `111` | `sd rs2, off(sp)` |

## Pseudoinstructions

### Symbols and PC-relative addresses

| Assembly | Typical expansion | Meaning |
| --- | --- | --- |
| `la rd, symbol` | `auipc` + `addi` for a direct address, or `auipc` + `ld` through the global offset table in position-independent code | Put the address of `symbol` in `rd` |
| `lb/lh/lw/ld rd, symbol` | `auipc rd, hi` then load into `rd` from `lo(rd)` | Read a global integer |
| `sb/sh/sw/sd rs2, symbol, tmp` | `auipc tmp, hi` then store `rs2` to `lo(tmp)` | Write a global integer |
| `flw/fld fd, symbol, tmp` | `auipc tmp, hi` then load into `fd` from `lo(tmp)` | Read a global FP value |
| `fsw/fsd fs2, symbol, tmp` | `auipc tmp, hi` then store `fs2` to `lo(tmp)` | Write a global FP value |

Choose one mnemonic in each slash-separated group. `tmp` is an integer scratch register. For a direct access, the assembler and linker pair `hi` and `lo` relative to the `auipc` instruction. The low relocation names the label on that instruction so a signed low 12-bit displacement is handled correctly.

```asm
.Laddr:
    auipc t0, %pcrel_hi(symbol)
    lw    a0, %pcrel_lo(.Laddr)(t0)
```

### Register operations

| Assembly | Meaning | Base instruction or expansion |
| --- | --- | --- |
| `nop` | No operation | `addi x0, x0, 0` |
| `li rd, constant` | Load a 64-bit constant | `addi rd, x0, constant` for a signed 12-bit constant. Other values can take several instructions. |
| `mv rd, rs` | Copy `rs` | `addi rd, rs, 0` |
| `not rd, rs` | Invert every bit | `xori rd, rs, -1` |
| `neg rd, rs` | Negate `rs` | `sub rd, x0, rs` |
| `negw rd, rs` | Negate the low word and sign-extend | `subw rd, x0, rs` |
| `sext.w rd, rs` | Sign-extend the low word | `addiw rd, rs, 0` |
| `seqz rd, rs` | Set if `rs == 0` | `sltiu rd, rs, 1` |
| `snez rd, rs` | Set if `rs != 0` | `sltu rd, x0, rs` |
| `sltz rd, rs` | Set if `rs < 0` (signed) | `slt rd, rs, x0` |
| `sgtz rd, rs` | Set if `rs > 0` (signed) | `slt rd, x0, rs` |
| `fmv.s` / `fmv.d fd, fs` | Copy an FP value | `fsgnj.s` / `fsgnj.d fd, fs, fs` |
| `fabs.s` / `fabs.d fd, fs` | Clear the sign bit | `fsgnjx.s` / `fsgnjx.d fd, fs, fs` |
| `fneg.s` / `fneg.d fd, fs` | Invert the sign bit | `fsgnjn.s` / `fsgnjn.d fd, fs, fs` |

### Branches, jumps, calls, and fences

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
| `jal target` | Jump and link | `jal ra, target` |
| `jalr rs` | Jump via a register and link | `jalr ra, 0(rs)` |
| `jr rs` | Jump via a register | `jalr x0, 0(rs)` |
| `call target` | Call a subroutine, saving the return address in `ra` | Usually `auipc` followed by `jalr`. The linker can shorten the pair to `jal ra, target` when in range. |
| `ret` | Return to the caller | `jalr x0, 0(ra)` |
| `tail target` | Tail call, preserving the caller's return address | `auipc` forms the PC-relative base in `t1`, then `jalr x0, lo(t1)` jumps. The linker can shorten the pair to a direct jump. |
| `fence` | Order all predecessor memory and I/O accesses before all successor accesses | `fence iorw, iorw` |

## Registers and calling convention

Under the LP64D hardware floating-point ABI, a callee restores each callee-saved register it uses. A caller that needs a caller-saved value after a call must preserve it. [RISC-V ABI register convention](https://docs.riscv.org/reference/abi/v1.0/riscv-cc-register-convention.html)

| Integer register | ABI name | Role | Preservation |
| --- | --- | --- | --- |
| `x0` | `zero` | Always reads as zero | Immutable |
| `x1` | `ra` | Return address | Caller-saved |
| `x2` | `sp` | Stack pointer | Callee-saved |
| `x3` | `gp` | Global pointer | Fixed |
| `x4` | `tp` | Thread pointer | Fixed |
| `x5`–`x7` | `t0`–`t2` | Temporaries | Caller-saved |
| `x8` | `s0` / `fp` | Saved register, optional frame pointer | Callee-saved |
| `x9` | `s1` | Saved register | Callee-saved |
| `x10`–`x11` | `a0`–`a1` | First two integer arguments and return values | Caller-saved |
| `x12`–`x17` | `a2`–`a7` | Remaining integer arguments | Caller-saved |
| `x18`–`x27` | `s2`–`s11` | Saved registers | Callee-saved |
| `x28`–`x31` | `t3`–`t6` | Temporaries | Caller-saved |

| FP register | ABI name | Role | Preservation |
| --- | --- | --- | --- |
| `f0`–`f7` | `ft0`–`ft7` | Temporaries | Caller-saved |
| `f8`–`f9` | `fs0`–`fs1` | Saved FP registers | Callee-saved |
| `f10`–`f11` | `fa0`–`fa1` | First two FP arguments and return values | Caller-saved |
| `f12`–`f17` | `fa2`–`fa7` | Remaining FP arguments | Caller-saved |
| `f18`–`f27` | `fs2`–`fs11` | Saved FP registers | Callee-saved |
| `f28`–`f31` | `ft8`–`ft11` | Temporaries | Caller-saved |

## Checking the ROM image

The image contains examples of all 176 instruction forms (52 RV64I, 13 M, 18 A, 60 F/D, and 33 C) and all 48 pseudoinstruction forms above. Their encoding fields and alias expansions matched GNU binutils output, including the linked PC-relative targets. The RV64I testbench runs its 49 execution checks from the start of the image. The additional encoding samples begin at byte address `0x520`. [Assembly source](../Output/rv64i_test.s) · [ROM hex](../Output/rv64i_test.hex)

Each hex line contains one 32-bit ROM word. Its one-based line number is `(byte_address >> 2) + 1`. Two consecutive compressed instructions fit on one line, with the earlier instruction in the low halfword.

| Byte address | Hex line | ROM word | Decoded instruction(s) |
| --- | --- | --- | --- |
| `0x520` | 329 | `00c5853b` | `addw a0, a1, a2` |
| `0x5e0` | 377 | `06c5b52f` | `amoadd.d.aqrl a0, a2, (a1)` |
| `0x7bc`, `0x7be` | 496 | `45881008` | `1008` = `c.addi4spn a0, sp, 32`, then `4588` = `c.lw a0, 8(a1)` |

From the repository root, rebuild the image and compare all 512 words. `cmp` exits successfully when the files are identical.

```bash
build=$(mktemp -d)
riscv64-unknown-elf-as -march=rv64i_zicsr -mabi=lp64 -o "$build/test.o" Output/rv64i_test.s
riscv64-unknown-elf-ld --no-relax -Ttext=0 -e 0 -o "$build/test.elf" "$build/test.o"
riscv64-unknown-elf-objcopy -j .text -O verilog --verilog-data-width=4 "$build/test.elf" "$build/rom.mem"
tr -d '\r' < "$build/rom.mem" | awk '!/^@/ {for (i = 1; i <= NF; i++) print tolower($i)}' > "$build/test.hex"
cmp "$build/test.hex" Output/rv64i_test.hex
```
