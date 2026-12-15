# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

import argparse
from pathlib import Path
import re
import sys

from script import clean, sim, synth, verify


def positive(value: str) -> int:
    number = int(value)
    if not 1 <= number <= 2**31 - 1:
        raise argparse.ArgumentTypeError("expected a positive 32-bit integer")
    return number


def parse_isa(value: str) -> list[str]:
    if value.upper() in sim.UTILITY_BENCHES:
        return [value.upper()]

    match = re.fullmatch(r"RV64([A-Z0-9]+(?:_[A-Z0-9]+)*)", value.upper(), re.ASCII)
    if match is None:
        raise argparse.ArgumentTypeError("expected an RV64 selector such as RV64M or RV64IMAC_Zicsr")

    extensions = []
    for group in match[1].split("_"):
        if len(group) > 1 and group[0] in "ZSX" and group[1].isalpha():
            extensions.append(group.capitalize())
        elif group.isalpha() and not any(letter in "ZSX" for letter in group[:-1]):
            extensions.extend(group)
        else:
            raise argparse.ArgumentTypeError(f"invalid extension group {group!r}; use RV64IM_Zicsr syntax")
    return list(dict.fromkeys(extensions))


def run_sim(args: argparse.Namespace, checker: argparse.ArgumentParser) -> int:
    suites = []
    for extension in args.isa:
        name = ("rv64" + extension if len(extension) == 1 else extension).lower()
        if name in verify.SUITES:
            suites.append(name)
    if suites and not args.rtl_only:
        options = checker.parse_args(["--suite", *suites, "--output", str(args.output)])
        status = verify.main(options)
        if status:
            (sim.ROOT / "results.txt").write_text(f"FAIL Spike verification for {' '.join(suites)}\n")
            return status
    return sim.main(args.isa)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        prog="uv run", description="Rudra RISC-V project commands"
    )
    commands = parser.add_subparsers(dest="command", metavar="COMMAND")
    commands.add_parser("help", help="List available project commands.")
    cleanup = commands.add_parser("clean", help="Remove generated simulation, verification and synthesis files.")
    cleanup.add_argument("--dry-run", action="store_true", help="Preview files and their total size")
    cleanup.set_defaults(handler=lambda args: clean.main(args.dry_run))
    simulate = commands.add_parser("sim", help="Run the testbenches selected by an RV64 ISA string.")
    simulate.add_argument(
        "isa", nargs="?", default="RV64IMFDC_Zicsr", type=parse_isa, metavar="ISA",
        help="for example RV64I, RV64M, RV64F, RV64D, RV64IM, RV64IMAC_Zicsr, FIFO, MODES, BPU, or TILELINK (default: %(default)s). "
             f"Available testbenches: {', '.join(sim.TESTBENCHES | sim.UTILITY_BENCHES)}.",
    )
    simulate.add_argument("--rtl-only", action="store_true", help="Run only the standalone RTL benches")
    check = commands.add_parser("verify", help="Compare assembly programs against Spike.")
    simulate.set_defaults(handler=lambda args: run_sim(args, check))
    selection = check.add_mutually_exclusive_group()
    selection.add_argument("--suite", nargs="+", choices=verify.SUITES, type=str.lower, default=["all"])
    selection.add_argument("--source", type=Path, help="Bare-metal assembly exporting _start")
    for command in (check, simulate):
        command.add_argument("--output", type=Path, default=sim.ROOT / "Output/verify",
                             help="Parent directory for Spike verification runs")
    check.add_argument("--max-cycles", type=positive, default=1_000_000)
    check.add_argument("--max-instructions", type=positive, default=100_000)
    check.add_argument("--watchdog", type=positive, default=256, help="Maximum cycles without progress")
    check.add_argument("--timeout", type=positive, default=60, help="Seconds per simulator process")
    check.add_argument("--i-latency", type=int, choices=range(0, 65), default=1, metavar="0..64")
    check.add_argument("--d-latency", type=int, choices=range(0, 65), default=1, metavar="0..64")
    check.add_argument("--wave", action="store_true", help="Capture a VCD for each test")
    check.add_argument("--seed", type=positive, default=1, help="Verilator random seed")
    check.add_argument("--coverage", action="store_true", help="Collect and merge Verilator coverage")
    check.set_defaults(handler=verify.main)
    synthesis = commands.add_parser("synth", help="Report mapped Sky130A standard-cell counts and area.")
    synthesis.set_defaults(handler=lambda args: synth.main())

    if argv is None:
        argv = sys.argv[1:]
        launcher = Path(sys.argv[0]).stem
        if launcher in commands.choices:
            argv = [launcher, *argv]

    if argv == ["sim", "help"]:
        simulate.print_help()
        return 0

    args = parser.parse_args(argv)
    if args.command in (None, "help"):
        parser.print_help()
        return 0
    return args.handler(args)


if __name__ == "__main__":
    raise SystemExit(main())
