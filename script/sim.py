from pathlib import Path
import subprocess
import sys
import tempfile

from script.tools import SIMULATION_TOOLS, missing_tools


ROOT = Path(__file__).resolve().parents[1]
TESTBENCHES = {"I": "tb_rv64i_sim", "M": "tb_rv64m"}


def run_bench(top: str, build: Path, waveform: Path) -> tuple[int, str]:
    build_result = subprocess.run(
        [
            "verilator", "--binary", "--timing", "--trace", "--trace-structs",
            "-Wall", "-Wno-fatal", "--top-module", top, "--Mdir", str(build),
            "-f", "rtl.f", "-f", "../TB/tb.f",
        ],
        cwd=ROOT / "src" / "RTL",
        check=False,
    )
    if build_result.returncode:
        return build_result.returncode, "build failed"

    report = build / "result.txt"
    simulation = subprocess.run(
        [str(build / f"V{top}"), f"+waveform={waveform}", f"+report={report}"],
        cwd=ROOT,
        check=False,
    )
    if not report.is_file():
        return simulation.returncode or 1, "simulation ended without a result"
    return simulation.returncode, report.read_text().strip()


def main(extensions: list[str]) -> int:
    selected = [ext for ext in extensions if ext in TESTBENCHES]
    missing = [f"{ext} testbench not found" for ext in extensions if ext not in TESTBENCHES]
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
                top = TESTBENCHES[ext]
                print(f"Running RV64{ext} testbench", flush=True)
                waveform = "waveform.vcd" if len(selected) == 1 else f"waveform_rv64{ext.lower()}.vcd"
                code, message = run_bench(top, Path(build_dir) / top, output / waveform)
                message = message.removeprefix(f"RV64{ext}: ")
                results.append(f"{'FAIL' if code else 'PASS'} RV64{ext} — {message}")
                if code and not status:
                    status = code if code > 0 else 128 - code

    summary = "\n".join(results + missing) + "\n"
    (ROOT / "results.txt").write_text(summary)
    for result in results:
        print(result, flush=True)
    if missing:
        print(*missing, sep="\n", file=sys.stderr)
        print(f"Available testbenches: {', '.join(TESTBENCHES)}", file=sys.stderr)
    return status or (2 if missing else 0)
