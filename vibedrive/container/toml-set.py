#!/usr/bin/env python3
"""toml-set.py FILE TABLE KEY VALUE [--if-missing]

Sets one key of a TOML file (used for ~/.codex/config.toml) without rewriting the rest: comments, order and
other keys stay as they are. TABLE is dotted ("analytics", "apps._default"; "" = top level), VALUE is a TOML
literal (false, true, "text"). With --if-missing an existing value is left alone (the user's choice wins).

Safety: the file is changed only if it parses before, still parses after, and the new value reads back as
asked. Otherwise it is left untouched. Exit codes: 0 done or nothing to do, 2 the file doesn't parse, 3 the
change couldn't be made safely.
"""
import os
import re
import sys
import tomllib


def lookup(data, path):
    for part in path:
        if not isinstance(data, dict) or part not in data:
            return None, False
        data = data[part]
    return data, True


def header_re(table):
    parts = [re.escape(p) for p in table.split(".")]
    return re.compile(r"^\s*\[\s*" + r"\s*\.\s*".join(parts) + r"\s*\]\s*(#.*)?$")


def main():
    args = [a for a in sys.argv[1:] if a != "--if-missing"]
    if_missing = "--if-missing" in sys.argv[1:]
    if len(args) != 4:
        print(__doc__, file=sys.stderr)
        return 3
    path, table, key, value = args
    want = tomllib.loads(f"v = {value}")["v"]
    text = open(path, encoding="utf-8").read() if os.path.exists(path) else ""
    try:
        data = tomllib.loads(text)
    except tomllib.TOMLDecodeError:
        return 2
    tpath = [p for p in table.split(".") if p]
    current, present = lookup(data, tpath + [key])
    if present and (if_missing or current == want):
        return 0

    lines = text.splitlines(keepends=True)
    line = f"{key} = {value}\n"
    key_re = re.compile(r"^\s*" + re.escape(key) + r"\s*=")
    if not tpath:                                   # top level: before the first [table]
        first = next((i for i, l in enumerate(lines) if l.lstrip().startswith("[")), len(lines))
        if present:
            idx = next((i for i in range(first) if key_re.match(lines[i])), None)
            if idx is None:
                return 3
            lines[idx] = line
        else:
            lines.insert(first, line)
    else:
        hre = header_re(table)
        start = next((i for i, l in enumerate(lines) if hre.match(l)), None)
        if start is None:
            if present:
                return 3                            # defined some other way (dotted or inline): don't guess
            if lines and not lines[-1].endswith("\n"):
                lines[-1] += "\n"
            lines += ["\n", f"[{table}]\n", line]
        else:
            end = next((i for i in range(start + 1, len(lines)) if lines[i].lstrip().startswith("[")), len(lines))
            idx = next((i for i in range(start + 1, end) if key_re.match(lines[i])), None)
            if idx is not None:
                lines[idx] = line
            elif present:
                return 3
            else:
                lines.insert(start + 1, line)

    new = "".join(lines)
    try:
        got, ok = lookup(tomllib.loads(new), tpath + [key])
    except tomllib.TOMLDecodeError:
        return 3
    if not ok or got != want:
        return 3
    with open(path, "w", encoding="utf-8") as f:   # in place: keeps the file's owner and permissions
        f.write(new)
    return 0


if __name__ == "__main__":
    sys.exit(main())
