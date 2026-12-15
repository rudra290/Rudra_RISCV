# SPDX-License-Identifier: BSD-3-Clause
"""Build one bare-metal ELF and map its load segments into both RTL memories."""

from pathlib import Path
import struct
import subprocess

from script.tools import CROSS

ASM = Path(__file__).resolve().parents[1] / "tests" / "asm"
ISA = "rv64imfdc_zicsr"
RAM = 0x10000000
BOOT = 0x800


def write_images(directory: Path) -> None:
    elf = (directory / "test.elf").read_bytes()
    header = struct.unpack_from("<16sHHIQQQIHHHHHH", elf)
    if header[0][:6] != b"\x7fELF\x02\x01" or header[2] != 243 or header[4] != BOOT:
        raise ValueError("expected little-endian RV64 ELF with entry at 0x800")
    # Each PT_LOAD lies entirely within one physical region. Zero fill covers
    # BSS, gaps, and the high half of a trailing compressed instruction.
    regions = {0: bytearray(BOOT), BOOT: bytearray(16), RAM: bytearray(256)}
    loaded = set()
    for index in range(header[10]):
        offset = header[5] + index * header[9]
        kind, _, start, virtual, base, size, total, _ = struct.unpack_from("<II6Q", elf, offset)
        if kind != 1:
            continue
        if (base not in regions or base in loaded or virtual != base
                or size > total or total > len(regions[base]) or start + size > len(elf)):
            raise ValueError(f"unexpected ELF segment at {base:#x} with size {total}")
        loaded.add(base)
        regions[base][:size] = elf[start:start + size]
    if loaded != regions.keys():
        raise ValueError("missing program, boot or data segment")
    for name, region in zip(("program", "boot", "data"), regions.values()):
        words = struct.iter_unpack("<I", region)
        (directory / f"{name}.hex").write_text("".join(f"{word:08x}\n" for word, in words))


def build(source: Path, directory: Path) -> None:
    for name, path in (("test", source.resolve()), ("runtime", ASM / "runtime.s")):
        subprocess.run([CROSS + "as", "-g", "-march=" + ISA, "-mabi=lp64", "-mno-relax",
                        "-I", str(path.parent), "-o", name + ".o", path], cwd=directory, check=True)
    subprocess.run([CROSS + "ld", "--no-relax", "-T", ASM / "link.ld", "-o", "test.elf",
                    "test.o", "runtime.o"], cwd=directory, check=True)
    with (directory / "test.dis").open("w") as out:
        subprocess.run([CROSS + "objdump", "-d", "-l", "test.elf"], cwd=directory,
                       stdout=out, check=True)
    write_images(directory)


def run_spike(directory: Path, instructions: int, timeout: int) -> int:
    # Spike maps whole pages. The checker enforces the smaller DUT ranges.
    command = ["spike", "-p1", "--isa=" + ISA, "--priv=msu", "--pmpregions=0",
               "--disable-dtb", "--no-dm", "--wfi-as-nop", "-m0:0x1000,0x10000000:0x1000",
               "-l", "--log-commits", "--log=spike.log", f"--instructions={instructions}", "test.elf"]
    return subprocess.run(command, cwd=directory, timeout=timeout).returncode
