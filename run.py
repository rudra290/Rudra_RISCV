# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

import argparse
from pathlib import Path
import re
import sys

from script import sim, synth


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


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        prog="uv run", description="Rudra RISC-V project commands"
    )
    commands = parser.add_subparsers(dest="command", metavar="COMMAND")
    commands.add_parser("help", help="List available project commands.")
    simulate = commands.add_parser("sim", help="Run the testbenches selected by an RV64 ISA string.")
    simulate.add_argument(
        "isa", nargs="?", default="RV64IMFC_Zicsr", type=parse_isa, metavar="ISA",
        help="for example RV64I, RV64M, RV64F, RV64IM, RV64IMAC_Zicsr, FIFO, or MODES (default: %(default)s). "
             f"Available testbenches: {', '.join(sim.TESTBENCHES | sim.UTILITY_BENCHES)}.",
    )
    simulate.set_defaults(handler=lambda args: sim.main(args.isa))
    synthesis = commands.add_parser("synth", help="Report mapped Sky130A standard-cell counts and area.")
    hardware = synthesis.add_mutually_exclusive_group()
    hardware.add_argument("--with-f", action="store_true", default=True,
                          help="Include FP hardware with FS Off at reset (default).")
    hardware.add_argument("--without-f", dest="with_f", action="store_false",
                          help="Omit FP hardware for an integer-only build.")
    synthesis.set_defaults(handler=lambda args: synth.main(with_f=args.with_f))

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
