from pathlib import Path
import subprocess
import sys
import tempfile

from script.tools import find_yosys


ROOT = Path(__file__).resolve().parents[1]
LIBERTY = Path.home() / ".volare/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib"


def main() -> int:
    yosys = find_yosys()
    if yosys is None:
        print("Synthesis requires Yosys with the slang plugin. Install OSS CAD Suite or add it to PATH.", file=sys.stderr)
        return 127
    if not LIBERTY.is_file():
        print(f"Missing Sky130A Liberty file: {LIBERTY}", file=sys.stderr)
        return 1

    report = ROOT / "Output/synth.txt"
    report.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=report.parent) as work:
        pending = Path(work) / "stat.txt"
        commands = [
            "read_slang --top pl_riscv_cpu -F src/RTL/rtl.f",
            "synth -top pl_riscv_cpu -flatten -noabc",
            f'dfflibmap -liberty "{LIBERTY}"',
            f'abc -liberty "{LIBERTY}"',
            "clean",
            "select -assert-none t:$*",
            f'tee -o {pending.relative_to(ROOT)} stat -liberty "{LIBERTY}"',
        ]
        print("Mapping pl_riscv_cpu to Sky130A HD cells (25 °C, 1.80 V)...", flush=True)
        result = subprocess.run([yosys, "-Q", "-q", "-m", "slang", "-p", "; ".join(commands)], cwd=ROOT)
        if result.returncode:
            return result.returncode
        pending.replace(report)

    print(report.read_text().strip())
    print(f"Standard-cell area in µm². Report saved to {report.relative_to(ROOT)}")
    return 0
