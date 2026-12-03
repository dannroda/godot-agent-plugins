#!/usr/bin/env python3
"""Lists GDScript code that looks like a state machine nobody named.

    python3 find_implicit_states.py PATH...   (files or folders; skips addons/, .godot/ and test files)

Prints FILE:LINE: RULE: message, and exits 1 when it finds something.
These are candidates for a review, not errors: an enum or the State pattern
fixes some, and two real modes stay a bool. Add `# nostate` to a line to
keep it on purpose.
"""
import re
import sys
from collections import defaultdict
from pathlib import Path

BOOL_MEMBER = re.compile(r"^(?:@\w+(?:\(.*?\))?\s+)*var\s+(\w+)\s*(?::\s*bool\b|:=\s*(?:true|false)\b|=\s*(?:true|false)\b)")
FUNC = re.compile(r"^(?:static\s+)?func\s+(\w+)")
CONDITION = re.compile(r"^\s*(?:if|elif|while|return)\b|\bif\b.*\belse\b")
MODE_FROM_DATA = re.compile(
    r"\bcurrent_animation\s*[!=]=\s*[&\"']|\.animation\s*[!=]=\s*[&\"']|\.is_stopped\(\)|\.time_left\s*[<>!=]|\.is_playing\(\)")
STRING_STATE = re.compile(r"\b(\w*(?:state|mode|phase|status))\s*[!=]=\s*[&\"']", re.I)
SETUP = {"_init", "_ready", "_enter_tree", "_initialize", "reset", "_reset"}  # setting defaults is not switching modes
MIN_FLAGS = 3  # two flags are two modes at most: a bool is fine


def _code(line):
    return line.split("#", 1)[0]


def check_text(text):
    """Returns (line, rule, message) for each finding in one GDScript source."""
    lines = text.splitlines()
    flags = {m.group(1) for line in lines if (m := BOOL_MEMBER.match(line))}
    found = []
    if len(flags) >= MIN_FLAGS:
        found += _clusters(lines, flags) + _guards(lines, flags)
    for i, line in enumerate(lines, 1):
        code = _code(line)
        if "# nostate" in line or not CONDITION.search(code):
            continue
        if MODE_FROM_DATA.search(code):
            found.append((i, "mode-from-data", "decides what to do from an animation, timer or player: keep the mode in a state variable"))
        if match := STRING_STATE.search(code):
            found.append((i, "string-state", f"`{match.group(1)}` compared to a string: an enum (typos fail silently)"))
    return sorted(found)


def _words(code, flags):
    return {w for w in re.findall(r"\b\w+\b", code) if w in flags}


def _clusters(lines, flags):
    """The same flags set together in two or more functions: modes switched by hand."""
    by_pair = defaultdict(list)
    func_line, func_name, assigned = 0, "", set()

    def close():
        for pair in {frozenset((a, b)) for a in assigned for b in assigned if a < b}:
            by_pair[pair].append((func_line, func_name))

    for i, line in enumerate(lines, 1):
        if match := FUNC.match(line):
            close()
            func_line, func_name, assigned = i, match.group(1), set()
            if "# nostate" in line or func_name in SETUP:
                func_name = ""
        elif func_name and "# nostate" not in line:
            if match := re.match(r"\s+(\w+)\s*=[^=]", _code(line)):
                if match.group(1) in flags:
                    assigned.add(match.group(1))
    close()
    # Merge pairs set by the same functions, so three flags give one finding, not three.
    by_funcs = defaultdict(set)
    for pair, where in by_pair.items():
        if len({name for _, name in where if name}) >= 2:
            by_funcs[tuple(where)] |= pair
    return [(where[0][0], "flag-cluster",
             f"{' + '.join(sorted(names))} set together in {', '.join(name + '()' for _, name in where)}: one state variable instead")
            for where, names in by_funcs.items()]


def _guards(lines, flags):
    """The same combination of flags tested in two or more conditions."""
    seen = defaultdict(list)
    for i, line in enumerate(lines, 1):
        code = _code(line)
        if "# nostate" in line or not CONDITION.search(code):
            continue
        used = frozenset(_words(code, flags))
        if len(used) >= 2:
            seen[used].append(i)
    return [(where[0], "flag-guard",
             f"{' + '.join(sorted(used))} tested together on lines {', '.join(map(str, where))}: these flags are a mode")
            for used, where in seen.items() if len(where) >= 2]


def gd_files(paths):
    for path in map(Path, paths):
        if path.is_file():
            yield path
        else:
            for file in sorted(path.rglob("*.gd")):
                # Tests compare modes to strings on purpose.
                test = file.name.startswith("test_") or file.stem.endswith("_test")
                if not test and not {"addons", ".godot"} & set(file.relative_to(path).parts):
                    yield file


def main(argv):
    if not argv:
        print(__doc__.strip())
        return 2
    count = 0
    for file in gd_files(argv):
        for line, rule, message in check_text(file.read_text(encoding="utf-8", errors="replace")):
            print(f"{file}:{line}: {rule}: {message}")
            count += 1
    print(f"{count} finding(s)", file=sys.stderr)
    return 1 if count else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
