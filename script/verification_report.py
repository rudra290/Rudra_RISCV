# SPDX-License-Identifier: BSD-3-Clause
"""Reproducibility metadata, functional coverage and regression reports."""

from collections import Counter
import json
from pathlib import Path
import shlex
import subprocess
import xml.etree.ElementTree as ET

from script import program, reference
from script.tools import CROSS


def metadata(args) -> dict:
    def version(command):
        result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        return result.stdout.splitlines()[0] if result.stdout else "unknown"

    tools = {tool: version([tool, "--help" if tool == "spike" else "--version"])
             for tool in ("verilator", "spike", CROSS + "as", CROSS + "ld")}
    command = ["uv", "run", "verify"]
    if args.source:
        command.extend(["--source", str(args.source.resolve())])
    else:
        command.extend(["--suite", *args.suite])
    settings = {key: getattr(args, key) for key in
                ("seed", "i_latency", "d_latency", "watchdog", "max_cycles",
                 "max_instructions", "timeout", "coverage", "wave")}
    for key, value in settings.items():
        if value is False:
            continue
        command.append("--" + key.replace("_", "-"))
        if value is not True:
            command.append(str(value))
    return dict(tools=tools, isa=program.ISA, settings=settings, reproduce=shlex.join(command), tests=[])


def functional_coverage(directory: Path, matched: int) -> dict:
    bins = {key: Counter() for key in ("mnemonic", "bytes", "privilege", "trap", "rmask", "wmask")}
    with (directory / "rtl.log").open() as trace, (directory / "instructions.txt").open() as asm:
        for _ in range(matched):
            fields = reference.unpack(trace.readline().split()[1])
            mnemonic = asm.readline().split()[0]
            bins["privilege"][str(fields["mode"])] += 1
            if fields["trap"]:
                bins["trap"][str(fields["cause"])] += 1
                continue
            bins["mnemonic"][mnemonic] += 1
            bins["bytes"]["4" if fields["insn"] & 3 == 3 else "2"] += 1
            for mask in ("rmask", "wmask"):
                if fields[mask]:
                    bins[mask][f"{fields[mask]:02x}"] += 1
    return bins


def write(directory: Path, report: dict) -> None:
    tests = report["tests"]
    failures = sum(test["status"] != "PASS" for test in tests)
    report["status"] = "FAIL" if failures else "PASS"
    (directory / "results.json").write_text(json.dumps(report, indent=2) + "\n")
    suite = ET.Element("testsuite", name="Rudra", tests=str(len(tests)), failures=str(failures))
    for test in tests:
        case = ET.SubElement(suite, "testcase", name=test["name"], classname="Spike")
        if test["status"] != "PASS":
            failure = ET.SubElement(case, "failure", message=test["status"])
            failure.text = test.get("detail", str(test))
        ET.SubElement(case, "system-out").text = json.dumps(test)
    ET.indent(suite)
    ET.ElementTree(suite).write(directory / "junit.xml", encoding="utf-8", xml_declaration=True)
