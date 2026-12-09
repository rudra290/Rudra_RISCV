import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

from script.tools import SIMULATION_TOOLS, find_yosys, missing_tools


ROOT = Path(__file__).resolve().parent


def install_tools(tools: list[str]) -> int:
    package_managers = {
        "apt-get": {"verilator": "verilator", "make": "make", "c++": "g++"},
        "dnf": {"verilator": "verilator", "make": "make", "c++": "gcc-c++"},
    }
    for manager, packages in package_managers.items():
        executable = shutil.which(manager)
        if executable is None:
            continue

        command = [executable, "install", *(packages[tool] for tool in tools)]
        if os.name == "posix" and os.geteuid() != 0:
            sudo = shutil.which("sudo")
            if sudo is None:
                break
            command.insert(0, sudo)

        print(
            f"Installing missing simulation tools with {manager}: {', '.join(tools)}",
            flush=True,
        )
        return subprocess.run(command, check=False).returncode

    print(
        f"Install these simulation tools and rerun setup: {', '.join(tools)}",
        file=sys.stderr,
    )
    return 127


def check_verilator() -> bool:
    result = subprocess.run(
        ["verilator", "--version"], check=False, capture_output=True, text=True
    )
    version = re.match(r"Verilator (\d+)\.", result.stdout)
    if result.returncode == 0 and version is not None and int(version[1]) >= 5:
        return True

    print(
        "A working Verilator 5 or later is required on PATH. "
        "See https://verilator.org/guide/latest/install.html.",
        file=sys.stderr,
    )
    return False


def main() -> int:
    uv = shutil.which("uv")
    if uv is None:
        print(
            "uv is required. Install it first: "
            "https://docs.astral.sh/uv/getting-started/installation/",
            file=sys.stderr,
        )
        return 127

    tools = missing_tools(SIMULATION_TOOLS)
    if tools:
        status = install_tools(tools)
        if status:
            return status
        tools = missing_tools(SIMULATION_TOOLS)
        if tools:
            print(
                f"Required tools still missing from PATH: {', '.join(tools)}",
                file=sys.stderr,
            )
            return 127

    if not check_verilator():
        return 1

    if find_yosys() is None:
        print("For 'uv run synth', install Yosys with the slang plugin (included in OSS CAD Suite).")

    result = subprocess.run([uv, "sync", "--locked"], cwd=ROOT, check=False)
    if result.returncode == 0:
        print("Setup complete. Run 'uv run help' to see the available commands.")
    return result.returncode


if __name__ == "__main__":
    raise SystemExit(main())
