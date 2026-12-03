#!/usr/bin/env python3
"""Parses every GDScript file of a Godot 4 project headlessly, with the
project's own warning levels, and fails if any file doesn't compile.

    python3 check_project.py PROJECT_DIR [--godot PATH]

Runs compile_scripts.gd once inside the project, so autoloads and
`class_name` types resolve (`--check-only` sees neither autoloads nor the
project's other scripts' globals). Skips addons/, hidden folders and folders
with a .gdignore. Imports the project first when its class cache is
missing. Uses $GODOT, else `godot`.
"""
import argparse
import os
import subprocess
import sys
from pathlib import Path


COMPILER = Path(__file__).resolve().parent / "compile_scripts.gd"


def run(godot, project, *args):
    return subprocess.run([godot, "--headless", "--path", str(project), *args],
                          capture_output=True, text=True, timeout=600)


def check(project, godot):
    """Returns ({res:// path: [error lines]} for each script that fails, scripts checked)."""
    if not (project / ".godot" / "global_script_class_cache.cfg").exists():
        run(godot, project, "--import")
    result = run(godot, project, "--script", str(COMPILER))
    failures, current, lines = {}, None, []
    for line in result.stderr.splitlines():
        if line.startswith("CHECK "):
            current, lines = line[6:].strip(), []
        elif line.startswith("BROKEN ") and current:
            failures[current] = lines
        elif "SCRIPT ERROR" in line or line.strip().startswith("at: GDScript"):
            lines.append(line.strip())
    checked = sum(1 for line in result.stderr.splitlines() if line.startswith("CHECK "))
    if checked == 0 and result.returncode != 0:
        failures["(runner)"] = [line.strip() for line in (result.stdout + result.stderr).splitlines()[-5:]]
    return failures, checked


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("project", type=Path)
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    args = parser.parse_args(argv)
    if not (args.project / "project.godot").is_file():
        parser.error(f"no project.godot in {args.project}")
    failures, total = check(args.project.resolve(), args.godot)
    for res, lines in failures.items():
        print(f"FAIL {res}")
        for line in lines:
            print(f"  {line}")
    print(f"{len(failures)} of {total} scripts failed")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
