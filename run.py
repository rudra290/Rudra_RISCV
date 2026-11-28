import argparse
from pathlib import Path
import sys

from script import sim


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        prog="uv run", description="Rudra RISC-V project commands"
    )
    commands = parser.add_subparsers(dest="command", metavar="COMMAND")
    commands.add_parser("help", help="List available project commands.")
    commands.add_parser("sim", help="Build and run the 64-bit RISC-V testbench.").set_defaults(
        handler=sim.main
    )

    if argv is None:
        argv = sys.argv[1:]
        launcher = Path(sys.argv[0]).stem
        if launcher in commands.choices:
            argv = [launcher, *argv]

    args = parser.parse_args(argv)
    if args.command in (None, "help"):
        parser.print_help()
        return 0
    return args.handler()


if __name__ == "__main__":
    raise SystemExit(main())
