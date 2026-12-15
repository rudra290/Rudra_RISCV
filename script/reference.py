# SPDX-License-Identifier: BSD-3-Clause
"""Translate Spike's execution and commit logs into ordered architectural events."""

from dataclasses import dataclass
from pathlib import Path
import re

from script.program import BOOT, RAM


# Order and widths match trace_t in tb_verify.sv. Hex digits are the wire units.
WIDTHS = dict(pc=16, insn=8, mode=1, next_pc=16, next_mode=1, rd=2, value=16,
              address=16, rmask=2, wmask=2, data=16, csr=3, csr_value=16,
              fcsr=2, fs=1, trap=1, cause=16, tval=16)
CAUSES = {"instruction_address_misaligned": 0, "instruction_access_fault": 1,
          "illegal_instruction": 2, "breakpoint": 3, "load_address_misaligned": 4,
          "load_access_fault": 5, "store_address_misaligned": 6, "store_access_fault": 7,
          "user_ecall": 8, "supervisor_ecall": 9, "machine_ecall": 11}
COMMIT = re.compile(r"core\s+0: ([013]) 0x(\w+) \(0x(\w+)\)(.*)")
EXEC = re.compile(r"core\s+0: 0x(\w+) \(0x(\w+)\)\s*(.*)")
FAULT = re.compile(r"core\s+0: exception trap_(\w+), epc 0x(\w+)")
EFFECT = re.compile(r"\s+(x\d+|f\d+|c\d+_\w+|mem)\s+0x([0-9a-f]+)(?: 0x([0-9a-f]+))?")


@dataclass
class Event:
    fields: dict[str, int]
    assembly: str

    def pack(self) -> str:
        result = ""
        for name, digits in WIDTHS.items():
            value = self.fields.get(name, 0)
            if not 0 <= value < 16 ** digits:
                raise ValueError(f"invalid {name} {value:#x}")
            result += f"{value:0{digits}x}"
        return result


def unpack(row: str) -> dict[str, int]:
    if len(row) != sum(WIDTHS.values()):
        raise ValueError("invalid trace width")
    result = {}
    for name, digits in WIDTHS.items():
        result[name] = int(row[:digits], 16)
        row = row[digits:]
    return result


def memory_effect(fields, address, store_value, memory):
    insn = fields["insn"]
    if insn & 3 == 3:
        width = 1 << ((insn >> 12) & 3)
    else:
        width = 4 if (insn >> 13) & 3 == 2 else 8
    offset = address % 8
    store = store_value is not None
    base = RAM if address >= RAM else 0
    start = address - base
    if start + width > len(memory[base]) or (store and base != RAM):
        raise ValueError(f"access outside unified map or store to ROM at {address:#x}")
    if store:
        memory[base][start:start + width] = int(store_value, 16).to_bytes(width, "little")
    data = int.from_bytes(memory[base][start:start + width], "little")
    fields.update(address=address, data=data << (8 * offset))
    fields["wmask" if store else "rmask"] = ((1 << width) - 1) << offset


def events(directory: Path):
    def image(name):
        words = (directory / f"{name}.hex").read_text().split()
        return bytearray().join(int(word, 16).to_bytes(4, "little") for word in words)

    memory = {0: image("program") + image("boot"), RAM: image("data")}
    fcsr = 0
    status = 0
    assembly = ""
    mode = 3
    pending_trap = None
    with (directory / "spike.log").open() as log:
        for line in log:
            line = line.rstrip()
            if match := EXEC.fullmatch(line):
                pc, insn, assembly = match.groups()
                continue
            if match := FAULT.fullmatch(line):
                name, epc = match.groups()
                if pending_trap or name not in CAUSES or not assembly or int(pc, 16) != int(epc, 16):
                    raise ValueError(f"unsupported Spike trap {line}")
                pending_trap = Event(dict(pc=int(epc, 16), insn=int(insn, 16), mode=mode,
                                          trap=1, cause=CAUSES[name], fcsr=fcsr,
                                          fs=(status >> 13) & 3), assembly)
                assembly = ""
                continue
            if pending_trap and (match := re.search(r":\s+tval 0x(\w+)$", line)):
                pending_trap.fields["tval"] = int(match[1], 16)
                continue
            match = COMMIT.fullmatch(line)
            if not match:
                if "exception" in line and ">>>>" not in line:
                    raise ValueError(f"unrecognized exception {line}")
                continue
            priv, address, encoding, effects = match.groups()
            if pending_trap:
                # Spike omits the trap-entry status write. Track the saved mode
                # so a trap immediately after xRET has the right origin.
                if priv == "3":
                    status = (status & ~0x1800) | (mode << 11)
                else:
                    status = (status & ~0x100) | (mode << 8)
                yield pending_trap
                pending_trap = None
            mode = int(priv)
            fields = dict(pc=int(address, 16), insn=int(encoding, 16), mode=mode)
            if not assembly or fields["pc"] != int(pc, 16) or fields["insn"] != int(insn, 16):
                raise ValueError(f"unpaired Spike commit {line}")
            if fields["insn"] == 0x30200073:
                mode = (status >> 11) & 3
            elif fields["insn"] == 0x10200073:
                mode = (status >> 8) & 1
            while effects:
                effect = EFFECT.match(effects)
                if not effect:
                    raise ValueError(f"unrecognized Spike effect {effects}")
                key, raw, written = effect.groups()
                effects = effects[effect.end():]
                value = int(raw, 16)
                if key == "mem":
                    memory_effect(fields, value, written, memory)
                elif key.startswith("c"):
                    csr = int(key[1:].split("_")[0])
                    if csr == 1:
                        fcsr = (fcsr & 0xe0) | value
                    elif csr == 2:
                        fcsr = (fcsr & 31) | (value << 5)
                    elif csr == 3:
                        fcsr = value
                    elif csr == 0x300:
                        status = value
                        # Spike logs implicit FS changes as mstatus writes.
                        # Explicit status writes and xRET also check every other bit.
                        opcode = fields["insn"]
                        if opcode & 127 == 0x73 and opcode >> 20 in (0x100, 0x300, 0x102, 0x302):
                            fields.update(csr=csr, csr_value=value)
                    elif csr != 0x7a5:  # Spike's trigger control side effect on xRET
                        if "csr" in fields:
                            raise ValueError(f"multiple CSR effects {line}")
                        fields.update(csr=csr, csr_value=value)
                elif key != "x0":
                    fields.update(rd=int(key[1:]) + (32 if key[0] == "f" else 0), value=value)
            fields["fcsr"] = fcsr
            fields["fs"] = (status >> 13) & 3
            # Spike prints the disassembly just once for repeated self-jumps.
            yield Event(fields, assembly)


def normalize(directory: Path, limit: int) -> int:
    """Use the next architectural event for the resolved PC and privilege."""
    previous = None
    with (directory / "expected.hex").open("w") as out, (directory / "instructions.txt").open("w") as asm:
        for index, current in enumerate(events(directory), 1):
            fields = current.fields
            if index == 1 and fields["pc"] != BOOT:
                raise ValueError("Spike did not start at the RTL reset vector")
            if previous:
                previous.fields.update(next_pc=fields["pc"], next_mode=fields["mode"])
                print(previous.pack(), file=out)
                print(previous.assembly, file=asm)
            if fields.get("address") == RAM and fields.get("wmask"):
                if fields["wmask"] != 255 or fields["data"] != 1:
                    raise ValueError(f"assembly reported failure via tohost {fields['data']:#x}")
                fields.update(next_pc=fields["pc"] + (4 if fields["insn"] & 3 == 3 else 2),
                              next_mode=fields["mode"])
                print(current.pack(), file=out)
                print(current.assembly, file=asm)
                return index
            if index >= limit:
                break
            previous = current
    # Keep the valid prefix for diagnostics. RTL can hit the cycle budget or
    # exhaust this trace, but can never pass without a matching tohost store.
    if previous is None:
        raise ValueError("Spike stopped without a usable reference")
    return 0
