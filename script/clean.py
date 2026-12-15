# SPDX-License-Identifier: BSD-3-Clause
"""Remove generated project files while keeping inputs and user files."""

import errno
from pathlib import Path
import sys

from script.sim import ROOT


RUN_FILES = {"build.log", "results.json", "junit.xml", "merged.dat", "coverage.info"}
TEST_FILES = {
    "test.o", "runtime.o", "test.elf", "test.dis", "program.hex", "boot.hex",
    "data.hex", "expected.hex", "instructions.txt", "spike.log", "rtl.log",
    "simulation.log", "waveform.vcd", "coverage.dat",
}


def real_directory(path: Path) -> bool:
    return not path.is_symlink() and path.is_dir()


def artifacts():
    yield ROOT / "results.txt"
    for parent in (ROOT, ROOT / "script", ROOT / "tests"):
        cache = parent / "__pycache__"
        if real_directory(parent) and real_directory(cache):
            yield from cache.glob("*.pyc")
            yield cache

    output = ROOT / "Output"
    if not real_directory(output):
        return
    yield output / "synth.txt"
    yield output / "synth_f.txt"
    yield output / "waveform.vcd"
    yield from output.glob("waveform_*.vcd")

    verify = output / "verify"
    if not real_directory(verify):
        return
    for run in verify.glob("run-*"):
        if not real_directory(run):
            continue
        for child in run.iterdir():
            if real_directory(child):
                for file in child.iterdir():
                    if file.name in TEST_FILES and file.is_file():
                        yield file
                yield child
            elif child.name in RUN_FILES and child.is_file():
                yield child
        yield run
    yield verify


def main(dry_run: bool = False) -> int:
    count = size = 0
    try:
        for path in artifacts():
            if path.is_symlink():
                continue
            if path.is_file():
                length = path.stat().st_size
                if dry_run:
                    print(path.relative_to(ROOT))
                else:
                    path.unlink()
                count += 1
                size += length
            elif not dry_run and path.is_dir():
                # Only prune empty directories. A run may also contain user notes.
                try:
                    path.rmdir()
                except OSError as error:
                    if error.errno != errno.ENOTEMPTY:
                        raise
    except OSError as error:
        print(f"Cleanup failed: {error}", file=sys.stderr)
        return 1
    action = "Would remove" if dry_run else "Removed"
    print(f"{action} {count} files ({size / 1024**2:.2f} MiB)")
    return 0
