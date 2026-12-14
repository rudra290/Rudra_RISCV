# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

from pathlib import Path
import subprocess
import sys
import tempfile

from script.fp_vectors import D, S, write_divsqrt_vectors, write_vectors
from script.tools import SIMULATION_TOOLS, missing_tools


ROOT = Path(__file__).resolve().parents[1]
TESTBENCHES = {
    "I": "tb_rv64i_sim", "M": "tb_rv64m", "C": "tb_rv64c", "F": "tb_rv64f",
    "D": "tb_rv64d", "Zicsr": "tb_zicsr",
}
UTILITY_BENCHES = {"FIFO": "tb_fifo", "MODES": "tb_modes", "BPU": "tb_bpu", "TILELINK": "tb_tilelink"}


def run_bench(top: str, build: Path, waveform: Path) -> tuple[int, str]:
    # The standalone FIFO checker has no CPU or TileLink dependencies.
    sources = ["-f", "rtl.f", "-f", "../TB/tb.f"]
    if top == "tb_fifo":
        sources = ["common/fifo.sv", "../TB/fifo_checker.sv", "../TB/tb_fifo.sv"]
    build_result = subprocess.run(
        [
            "verilator", "--sv", "--binary", "--assert", "--timing", "--trace", "--trace-structs",
            "-Wall", "-Wno-fatal", "--top-module", top, "--Mdir", str(build),
            *sources,
        ],
        cwd=ROOT / "src" / "RTL",
        check=False,
    )
    if build_result.returncode:
        return build_result.returncode, "build failed"

    report = build / "result.txt"
    args = [str(build / f"V{top}"), f"+waveform={waveform}", f"+report={report}"]
    if top in ("tb_rv64f", "tb_rv64d"):
        precision = D if top == "tb_rv64d" else S
        vectors = build / "arithmetic.txt"
        count = write_vectors(vectors, fp=precision)
        args.extend([f"+vectors={vectors}", f"+count={count}"])
        iterative = build / "divsqrt.txt"
        iterative_count = write_divsqrt_vectors(iterative, fp=precision)
        args.extend([f"+iterative={iterative}", f"+iterative_count={iterative_count}"])
    simulation = subprocess.run(
        args,
        cwd=ROOT,
        check=False,
    )
    if not report.is_file():
        return simulation.returncode or 1, "simulation ended without a result"
    return simulation.returncode, report.read_text().strip()


def main(extensions: list[str]) -> int:
    available = TESTBENCHES | UTILITY_BENCHES
    selected = list(dict.fromkeys(ext for ext in extensions if ext in available))
    missing = [f"{ext} testbench not found" for ext in extensions if ext not in available]
    results = []
    status = 0
    if selected:
        tools = missing_tools(SIMULATION_TOOLS)
        if tools:
            for message in missing:
                print(message, file=sys.stderr)
            print(f"Missing simulation tools: {', '.join(tools)}. Run 'python3 setup.py'.", file=sys.stderr)
            return 127

        output = ROOT / "Output"
        output.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix="rudra-riscv-verilator-") as build_dir:
            for ext in selected:
                top = available[ext]
                name = f"RV64{ext}" if ext in TESTBENCHES else ext
                print(f"Running {name} testbench", flush=True)
                waveform = "waveform.vcd" if len(selected) == 1 else f"waveform_{ext.lower()}.vcd"
                code, message = run_bench(top, Path(build_dir) / top, output / waveform)
                message = message.removeprefix(f"RV64{ext}: ")
                results.append(f"{'FAIL' if code else 'PASS'} {name} — {message}")
                if code and not status:
                    status = code if code > 0 else 128 - code

    summary = "\n".join(results + missing) + "\n"
    (ROOT / "results.txt").write_text(summary)
    for result in results:
        print(result, flush=True)
    if missing:
        print(*missing, sep="\n", file=sys.stderr)
        print(f"Available testbenches: {', '.join(available)}", file=sys.stderr)
    return status or (2 if missing else 0)
