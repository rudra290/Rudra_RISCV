from pathlib import Path
import subprocess
import sys
import tempfile

from script.tools import SIMULATION_TOOLS, missing_tools


ROOT = Path(__file__).resolve().parents[1]


def main() -> int:
    tools = missing_tools(SIMULATION_TOOLS)
    if tools:
        print(
            f"Missing simulation tools: {', '.join(tools)}. Run 'python3 setup.py'.",
            file=sys.stderr,
        )
        return 127

    output_dir = ROOT / "Output"
    output_dir.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="rudra-riscv-verilator-") as build_dir:
        build = Path(build_dir)
        build_result = subprocess.run(
            [
                "verilator",
                "--binary",
                "--timing",
                "--trace",
                "--trace-structs",
                "-Wall",
                "-Wno-fatal",
                "--top-module",
                "tb",
                "--Mdir",
                str(build),
                "-f",
                "rtl.f",
                "../TB/tb.v",
            ],
            cwd=ROOT / "src" / "RTL",
            check=False,
        )
        if build_result.returncode:
            return build_result.returncode

        simulation = subprocess.run(
            [str(build / "Vtb"), f"+waveform={output_dir / 'waveform.vcd'}"],
            cwd=ROOT,
            check=False,
        )
        return simulation.returncode
