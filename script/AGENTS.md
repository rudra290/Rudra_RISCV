# Project command workflow

From the repository root, run `python3 setup.py` before using project commands. Setup installs missing system tools where supported and runs `uv sync --locked`. Declare Python dependencies in `pyproject.toml` and update `uv.lock` with `uv lock` when those dependencies change.

Use `uv run help` to discover project commands and `uv run sim RV64IM` to run the I and M testbenches. Both commands enter the repository-root `run.py`. `uv run run.py <command>` also goes through that dispatcher.

When adding a project command:

1. Implement the feature in `script/`. Have its handler return an integer exit status and forward failures from external tools.
2. Register the command, its help text, and its handler in the argument parser in root `run.py`. Keep argument parsing and dispatch there.
3. Add `<command> = "run:main"` under `[project.scripts]` in `pyproject.toml` so `uv run <command>` uses the same dispatcher. Keep feature modules importable by the runner.
4. If the feature needs new system tools, extend `setup.py` and `script/tools.py`. Keep the setup code usable with the system Python before `uv sync`. If the feature needs Python packages, update the project dependencies and lockfile.
5. Verify that `uv run help` lists the command and that `uv run <command>` exercises the feature and returns its exit status.

The uv project installs the checkout in editable mode so its console scripts can import the root `run.py`. Resolve repository paths from the source files and set the working directory for tool subprocesses when they require relative paths. The simulation compiles from `src/RTL` with `-f rtl.f -f ../TB/tb.f` and runs from the root to load the selected test images in `Output/`.
