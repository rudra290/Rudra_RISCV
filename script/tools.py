from pathlib import Path
import shutil


SIMULATION_TOOLS = ("verilator", "make", "c++")


def missing_tools(tools: tuple[str, ...]) -> list[str]:
    return [tool for tool in tools if shutil.which(tool) is None]


def find_yosys() -> str | None:
    executable = shutil.which("yosys")
    if executable:
        return executable
    return shutil.which(str(Path.home() / "oss-cad-suite/bin/yosys"))
