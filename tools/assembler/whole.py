#!/usr/bin/env python3
"""Whole texts: std.crypto's assembly in the syntax of @asm against GNU as.

whole.py DRIVER [FILE.s ...]: tools/crypto/*.s is Intel syntax with GNU
as's macros. Each file is put into @asm's form (names in braces, `//`,
symbols without rip) and given to DRIVER (driver.mlx) as one text; GNU as
gets the file itself. In both the tables are taken out, which @asm keeps
beside its text. Bytes, padding and references are the same.
"""
import glob
import os
import re
import subprocess
import sys
import tempfile

DATA = r"\.(byte|long|quad)\b"


def without_tables(text):
    """The file without its tables, and the tables' names."""
    names, lines, label = set(), [], None
    for line in text.split("\n"):
        code = line.split("#")[0].rstrip()
        match = re.match(r"\s*(?:(\w+):)?\s*" + DATA, code)
        if match:
            if match.group(1):
                names.add(match.group(1))
            elif label is not None:
                # (Its label stood on a line of its own.)
                names.add(lines[label][:-1])
                lines[label] = ""
            code, label = "", None
        if code:
            label = len(lines) if re.fullmatch(r"\w+:", code) else None
        lines.append(code)
    return "\n".join(lines), names


def as_mlx(text, names):
    out = []
    for line in text.split("\n"):
        if re.match(r"\s*\.(globl|text|intel_syntax)\b", line):
            line = ""
        line = re.sub(r"\\\(\)", "", line)
        line = re.sub(r"\\(\w+)", r"{\1}", line)
        line = re.sub(r"\.equ\b", ".set", line).replace('"', "")
        line = re.sub(r"\[rip ?\+ ?(" + "|".join(sorted(names) or ["-"]) + r")\b", r"[{\1}", line)
        # (A table's name as a macro's argument.)
        if names:
            line = re.sub(r"(?<!\{)\b(" + "|".join(sorted(names)) + r")\b", r"{\1}", line)
        out.append(line)
    return "\n".join(out)


def ours(driver, text, names):
    run = subprocess.run([driver], input="text " + " ".join(n for n in sorted(names) if "{" + n + "}" in text) + "\n" + text, capture_output=True, text=True)
    lines = run.stdout.split("\n")
    if run.returncode != 0:
        return None, lines
    code, *rest = lines[0].split(" ")
    return code, sorted(tuple(rest[at:at + 3]) for at in range(0, len(rest), 3))


def gnu(text, directory):
    source, made, code = (os.path.join(directory, n) for n in ("w.s", "w.o", "w.bin"))
    with open(source, "w") as file:
        file.write(text)
    subprocess.run(["as", "--64", source, "-o", made], check=True)
    subprocess.run(["objcopy", "-O", "binary", "-j", ".text", made, code], check=True)
    out = subprocess.run(["readelf", "-rW", made], capture_output=True, text=True, check=True).stdout
    references = []
    for match in re.finditer(r"^([0-9a-f]{16}) +[0-9a-f]+ +R_X86_64_\w+ +[0-9a-f]* *(\w+) ([-+]) ([0-9a-f]+)", out, re.M):
        references.append((str(int(match.group(1), 16)), str(int(match.group(4), 16) * (-1 if match.group(3) == "-" else 1)), match.group(2)))
    with open(code, "rb") as file:
        return file.read().hex(), sorted(references)


def main():
    driver = sys.argv[1]
    here = os.path.dirname(os.path.abspath(__file__))
    failures = 0
    for path in sys.argv[2:] or sorted(glob.glob(os.path.join(here, "..", "crypto", "*.s"))):
        name = os.path.basename(path)
        with open(path) as file:
            text, names = without_tables(file.read())
        code, references = ours(driver, as_mlx(text, names), names)
        if code is None:
            print(f"{name}: refused: " + "\n    ".join(references))
            failures += 1
            continue
        with tempfile.TemporaryDirectory() as directory:
            other, wanted = gnu(text, directory)
        if code != other or references != wanted:
            at = next((i for i, (a, b) in enumerate(zip(code, other)) if a != b), min(len(code), len(other)))
            print(f"{name}: byte {at // 2}: {code[at - at % 2:][:32]} is not {other[at - at % 2:][:32]}" if code != other else f"{name}: other references")
            failures += 1
        else:
            print(f"{name}: {len(code) // 2} bytes and {len(wanted)} references as GNU as makes them")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
