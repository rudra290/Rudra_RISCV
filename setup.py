# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

from script.synth import LIBERTY
from script.tools import REFERENCE_TOOLS, SIMULATION_TOOLS, find_yosys, missing_tools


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


def setup_sky130(uv: str) -> int:
    if LIBERTY.is_file():
        return 0

    volare = [uv, "run", "--no-sync", "volare"]
    options = ["--pdk", "sky130", "--pdk-root", str(Path.home() / ".volare")]
    print("Checking available Sky130 releases...", flush=True)
    releases = subprocess.run(
        [*volare, "ls-remote", *options], cwd=ROOT, stdout=subprocess.PIPE, text=True
    )
    if releases.returncode:
        return releases.returncode

    version = re.search(r"^[0-9a-f]{40}$", releases.stdout, re.MULTILINE)
    if version is None:
        print("Volare returned no Sky130 release hashes.", file=sys.stderr)
        return 1

    print(f"Installing Sky130 HD cells from {version[0]}...", flush=True)
    result = subprocess.run(
        [*volare, "enable", *options, "-l", "sky130_fd_sc_hd", version[0]], cwd=ROOT
    )
    if result.returncode:
        return result.returncode
    if not LIBERTY.is_file():
        print(f"Volare finished but the Liberty file is missing: {LIBERTY}", file=sys.stderr)
        return 1
    return 0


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

    missing = missing_tools(REFERENCE_TOOLS)
    if missing:
        print(f"For Spike verification, add these tools to PATH: {', '.join(missing)}")

    if find_yosys() is None:
        print("For 'uv run synth', install Yosys with slang support (included in OSS CAD Suite).")

    result = subprocess.run([uv, "sync", "--locked"], cwd=ROOT, check=False)
    if result.returncode:
        return result.returncode

    status = setup_sky130(uv)
    if status:
        return status
    print("Setup complete. Run 'uv run help' to see the available commands.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
