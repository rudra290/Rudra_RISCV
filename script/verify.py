# SPDX-License-Identifier: BSD-3-Clause
"""Fail-fast differential simulation for the unified bare-metal platform."""

from argparse import Namespace
from pathlib import Path
import subprocess
import sys
import tempfile

from script import program, reference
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


def build_simulator(build: Path, args: Namespace) -> Path:
    command = ["verilator", "--sv", "--binary", "--timing", "--assert", "-DRUDRA_VERIFY",
               "--top-module", "tb_verify", "--Mdir", str(build), "-j", "4",
               f"-GI_LATENCY={args.i_latency}", f"-GD_LATENCY={args.d_latency}",
               "-f", "rtl.f", "../TB/tb_verify.sv"]
    if args.wave:
        command.append("--trace")
    with (build / "build.log").open("w") as log:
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
    with (directory / "simulation.log").open("w") as log:
        subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT,
                       timeout=args.timeout, check=True)
    for line in (directory / "simulation.log").read_text().splitlines():
        if line.startswith("RESULT "):
            _, status, *fields = line.split()
            result = dict(field.split("=") for field in fields)
            result["status"] = status
            if status == "MISMATCH":
                result["detail"] = mismatch(directory, int(result["events"]))
            return result
    raise ValueError("simulator exited without a result")


def main(args: Namespace) -> int:
    missing = missing_tools(SIMULATION_TOOLS + REFERENCE_TOOLS)
    if missing:
        print("Missing tools: " + ", ".join(missing), file=sys.stderr)
        return 127
    sources = [args.source] if args.source else [
        program.ASM / f"{name}.s" for name in SUITES[args.suite]
    ]
    try:
        args.output.mkdir(parents=True, exist_ok=True)
        run = Path(tempfile.mkdtemp(prefix="run-", dir=args.output.resolve()))
        print(f"Verification artifacts in {run}", flush=True)
        with tempfile.TemporaryDirectory(prefix="rudra-build-") as build:
            binary = build_simulator(Path(build), args)
            for source in sources:
                directory = run / source.stem
                directory.mkdir()
                program.build(source, directory)
                code = program.run_spike(directory, args.max_instructions, args.timeout)
                if code:
                    raise ValueError(f"Spike failed for {source.name} with status {code}")
                count = reference.normalize(directory, args.max_instructions)
                result = simulate(binary, directory, count, args)
                print(source.name, result["status"], f"cycles={result['cycle']}",
                      f"retired={result['retired']}", f"traps={result['traps']}")
                if result["status"] != "PASS":
                    print(result.get("detail", result), file=sys.stderr)
                    return 1
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"Verification failed: {error}", file=sys.stderr)
        return 1
    return 0
