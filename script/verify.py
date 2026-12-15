# SPDX-License-Identifier: BSD-3-Clause
"""Fail-fast differential simulation for the unified bare-metal platform."""

from argparse import Namespace
from hashlib import sha256
from pathlib import Path
import subprocess
import sys
import tempfile

from script import program, reference, verification_report
from script.sim import ROOT
from script.tools import REFERENCE_TOOLS, SIMULATION_TOOLS, missing_tools

SUITES = {
    "smoke": ["smoke"],
    "rv64i": ["integer"],
    "rv64m": ["muldiv"],
    "rv64c": ["compressed"],
    "rv64f": ["single", "rounding", "compare", "convert", "divsqrt", "fp_state"],
    "rv64d": ["double"],
    "zicsr": ["csr"],
    "modes": ["modes", "traps"],
}
SUITES["all"] = [name for suite in SUITES.values() for name in suite]


def build_simulator(build: Path, run: Path, args: Namespace) -> Path:
    command = ["verilator", "--sv", "--binary", "--timing", "--assert", "-DRUDRA_VERIFY",
               "--top-module", "tb_verify", "--Mdir", str(build), "-j", "4",
               f"-GI_LATENCY={args.i_latency}", f"-GD_LATENCY={args.d_latency}",
               "-f", "rtl.f", "../TB/tb_verify.sv"]
    if args.wave:
        command.append("--trace")
    if args.coverage:
        # Toggle instrumentation can make Verilator treat both directions
        # of a packed TileLink interface as a combinational dependency.
        command.extend(["--coverage-line", "--coverage-toggle", "-Wno-fatal"])
    with (run / "build.log").open("w") as log:
        subprocess.run(command, cwd=ROOT / "src/RTL", stdout=log, check=True)
    return build / "Vtb_verify"


def mismatch(directory: Path, index: int) -> str:
    def line(name):
        with (directory / name).open() as stream:
            return next(value.strip() for number, value in enumerate(stream, 1) if number == index)

    cycle, row = line("rtl.log").split()
    actual = reference.unpack(row)
    expected = reference.unpack(line("expected.hex"))
    details = [f"event {index} cycle {cycle} PC {expected['pc']:#x} {line('instructions.txt')}"]
    for name, value in expected.items():
        observed = actual[name]
        if value != observed:
            details.append(f"{name} expected={value:#x} actual={observed:#x} xor={value ^ observed:#x}")
    return "\n".join(details)


def simulate(binary: Path, directory: Path, count: int, args: Namespace) -> dict:
    command = [binary, f"+count={count}", f"+max_cycles={args.max_cycles}",
               f"+watchdog={args.watchdog}", f"+program={directory / 'program.hex'}",
               f"+boot={directory / 'boot.hex'}", f"+data={directory / 'data.hex'}",
               f"+expected={directory / 'expected.hex'}", f"+trace={directory / 'rtl.log'}"]
    if args.wave:
        command.append(f"+waveform={directory / 'waveform.vcd'}")
    command.append(f"+verilator+seed+{args.seed}")
    if args.coverage:
        command.append(f"+verilator+coverage+file+{directory / 'coverage.dat'}")
    with (directory / "simulation.log").open("w") as log:
        subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT,
                       timeout=args.timeout, check=True)
    result = {}
    for line in (directory / "simulation.log").read_text().splitlines():
        if line.startswith("METRICS "):
            fields = line.split()[1:]
        elif line.startswith("RESULT "):
            _, status, *fields = line.split()
            result["status"] = status
        else:
            continue
        for field in fields:
            key, value = field.split("=")
            result[key] = value if key in ("last_pc", "fetch_pending", "data_pending") else int(value)
    if "status" not in result:
        raise ValueError("simulator exited without a result")
    if result["status"] == "MISMATCH":
        result["detail"] = mismatch(directory, result["events"])
    retired = result["retired"]
    result["ipc"] = retired / result["cycles"]
    result["cpi"] = result["cycles"] / retired if retired else None
    result["coverage"] = verification_report.functional_coverage(directory, retired + result["traps"])
    return result


def run_test(binary: Path, source: Path, directory: Path, args: Namespace, result: dict) -> None:
    directory.mkdir()
    result["status"] = "ASSEMBLY_ERROR"
    program.build(source, directory)
    result["elf_sha256"] = sha256((directory / "test.elf").read_bytes()).hexdigest()
    result["status"] = "REFERENCE_ERROR"
    code = program.run_spike(directory, args.max_instructions, args.timeout)
    if code:
        raise ValueError(f"Spike exited with status {code}")
    count = reference.normalize(directory, args.max_instructions)
    result["status"] = "SIMULATION_ERROR"
    result.update(simulate(binary, directory, count, args))
    cpi = f"{result['cpi']:.3f}" if result["cpi"] is not None else "n/a"
    print(source.name, result["status"], f"cycles={result['cycles']}",
          f"retired={result['retired']}", f"traps={result['traps']}",
          f"IPC={result['ipc']:.3f}", f"CPI={cpi}", flush=True)
    if result["status"] != "PASS":
        pending = (f"last PC=0x{result['last_pc']} fetch pending={result['fetch_pending']} "
                   f"data pending={result['data_pending']}")
        print(result.get("detail", pending), file=sys.stderr)


def main(args: Namespace) -> int:
    tools = SIMULATION_TOOLS + REFERENCE_TOOLS
    if args.coverage:
        tools += ("verilator_coverage",)
    missing = missing_tools(tools)
    if missing:
        print("Missing tools: " + ", ".join(missing), file=sys.stderr)
        return 127
    selected = dict.fromkeys(name for suite in args.suite for name in SUITES[suite])
    sources = [args.source] if args.source else [program.ASM / f"{name}.s" for name in selected]
    try:
        args.output.mkdir(parents=True, exist_ok=True)
        run = Path(tempfile.mkdtemp(prefix="run-", dir=args.output.resolve()))
    except OSError as error:
        print(error, file=sys.stderr)
        return 1
    print(f"Verification artifacts in {run}", flush=True)
    report = verification_report.metadata(args)
    current = dict(name="verilator", status="BUILD_ERROR")
    try:
        with tempfile.TemporaryDirectory(prefix="rudra-build-") as build:
            binary = build_simulator(Path(build), run, args)
            for source in sources:
                current = dict(name=source.name, status="SETUP_ERROR")
                run_test(binary, source, run / source.stem, args, current)
                report["tests"].append(current)
                if current["status"] != "PASS":
                    break
        if args.coverage:
            current = dict(name="coverage", status="COVERAGE_ERROR")
            files = sorted(run.glob("*/coverage.dat"))
            if len(files) != len(report["tests"]):
                raise ValueError("missing Verilator coverage data")
            subprocess.run(["verilator_coverage", "--write", run / "merged.dat", *files], check=True)
            subprocess.run(["verilator_coverage", "--write-info", run / "coverage.info",
                            run / "merged.dat"], cwd=ROOT / "src/RTL", check=True)
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        current["detail"] = str(error)
        report["tests"].append(current)
        print(f"{current['name']} {current['status']} {error}", file=sys.stderr)
    verification_report.write(run, report)
    return int(report["status"] != "PASS")
