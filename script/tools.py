import shutil


SIMULATION_TOOLS = ("verilator", "make", "c++")


def missing_tools(tools: tuple[str, ...]) -> list[str]:
    return [tool for tool in tools if shutil.which(tool) is None]
