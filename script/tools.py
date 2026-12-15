# SPDX-FileCopyrightText: 2026 Rudra Patel
# SPDX-License-Identifier: BSD-3-Clause

from pathlib import Path
import os
import shutil


SIMULATION_TOOLS = ("verilator", "make", "c++")
CROSS = "riscv64-unknown-elf-"
REFERENCE_TOOLS = ("spike", CROSS + "as", CROSS + "ld", CROSS + "objdump")


def missing_tools(tools: tuple[str, ...]) -> list[str]:
    return [tool for tool in tools if shutil.which(tool) is None]


def find_yosys() -> str | None:
    executable = shutil.which("yosys")
    if executable:
        return executable

    candidates = []
    for variable in ("YOSYS", "OSS_CAD_SUITE"):
        value = os.environ.get(variable)
        if value:
            path = Path(value).expanduser()
            candidates.append(path if path.name == "yosys" else path / "bin/yosys")

    candidates.extend((
        Path.home() / "oss-cad-suite/bin/yosys",
        Path("/opt/oss-cad-suite/bin/yosys"),
        Path("/usr/local/bin/yosys"),
        Path("/usr/bin/yosys"),
    ))
    return next((str(path) for path in candidates if path.is_file() and os.access(path, os.X_OK)), None)
