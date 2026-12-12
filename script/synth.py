# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

from pathlib import Path
import re
import subprocess
import sys
import tempfile

from script.tools import find_yosys


ROOT = Path(__file__).resolve().parents[1]
LIBERTY = Path.home() / ".volare/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"
SEQUENTIAL_CELLS = ("dfxtp", "edfxtp", "dfrtp", "edfrtp", "dfrbp", "edfrbp", "dlxtp", "edlhtp")


def summarize(report: str) -> tuple[int, int]:
    cells = 0
    registers = 0
    cell_pattern = re.compile(r"^\s+(\d+)\s+[\d.E+-]+\s+sky130_fd_sc_hd__(\w+)", re.MULTILINE)
    for match in cell_pattern.finditer(report):
        count, cell = int(match.group(1)), match.group(2)
        cells += count
        if any(cell.startswith(prefix) for prefix in SEQUENTIAL_CELLS):
            registers += count
    return cells, registers


def main(*, with_f: bool = True) -> int:
    yosys = find_yosys()
    if yosys is None:
        print("Synthesis requires Yosys with slang support. Install OSS CAD Suite or add it to PATH.", file=sys.stderr)
        return 127
    if not LIBERTY.is_file():
        print(f"Missing Sky130A Liberty file: {LIBERTY}. Run python3 setup.py.", file=sys.stderr)
        return 1

    # Some Yosys builds include slang directly and ship no separate plugin.
    help_text = subprocess.run(
        [yosys, "-Q", "-T", "-p", "help"], capture_output=True, text=True
    ).stdout
    plugin = [] if re.search(r"^\s*read_slang\s", help_text, re.MULTILINE) else ["-m", "slang"]

    report = ROOT / "Output" / ("synth_f.txt" if with_f else "synth.txt")
    report.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=report.parent) as work:
        pending = Path(work) / "stat.txt"
        commands = [
            f"read_slang --top pl_riscv_cpu -G HAS_F={int(with_f)} -F src/RTL/rtl.f",
            "synth -top pl_riscv_cpu -flatten -noabc",
            f'dfflibmap -liberty "{LIBERTY}"',
            f'abc -liberty "{LIBERTY}"',
            "clean",
            "select -assert-none t:$*",
            f'tee -o {pending.relative_to(ROOT)} stat -liberty "{LIBERTY}"',
        ]
        print("Mapping pl_riscv_cpu to Sky130A HD cells (25 °C, 1.80 V)...", flush=True)
        result = subprocess.run([yosys, "-Q", "-q", *plugin, "-p", "; ".join(commands)], cwd=ROOT)
        if result.returncode:
            return result.returncode
        pending.replace(report)

    report_text = report.read_text().strip()
    total_cells, total_registers = summarize(report_text)
    print(report_text)
    print(f"Total logic cells: {total_cells}")
    print(f"Total register cells: {total_registers}")
    print(f"Standard-cell area in µm². Report saved to {report.relative_to(ROOT)}")
    return 0
