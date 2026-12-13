#!/usr/bin/env python3
"""Deduplicate LC_RPATH entries in a Mach-O binary (dyld aborts on duplicates).
Normalizes a trailing-slash duplicate and keeps one copy of each path."""
import re
import subprocess
import sys


def rpaths(target):
    out = subprocess.run(["otool", "-l", target], capture_output=True, text=True, check=False).stdout
    found = []
    lines = out.splitlines()
    for i, line in enumerate(lines):
        if line.strip() == "cmd LC_RPATH":
            for j in range(i + 1, min(i + 3, len(lines))):
                m = re.search(r"\bpath (.+?) \(offset", lines[j])
                if m:
                    found.append(m.group(1))
                    break
    return found


def main():
    target = sys.argv[1]
    original = rpaths(target)
    if not original:
        return
    # remove every occurrence of every rpath
    for rp in set(original):
        while rp in rpaths(target):
            r = subprocess.run(["install_name_tool", "-delete_rpath", rp, target], capture_output=True, check=False)
            if r.returncode != 0:
                break
    # re-add one copy each, normalizing a trailing slash
    unique = []
    for rp in original:
        norm = rp.rstrip("/") if rp != "/" else rp
        if norm not in unique:
            unique.append(norm)
    for rp in unique:
        subprocess.run(["install_name_tool", "-add_rpath", rp, target], capture_output=True, check=False)


if __name__ == "__main__":
    main()
