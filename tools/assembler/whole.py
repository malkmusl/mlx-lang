#!/usr/bin/env python3
"""Whole texts: std.crypto's assembly against GNU as.

whole.py DRIVER [FILE.mlx ...]: every `@asm` of
std/src/crypto/x86_64/*.mlx, its macros with it, is given to DRIVER
(driver.mlx) as it stands and to GNU as in its own syntax (a macro's
parameters after a backslash and what is given to one in quotes, `qword
ptr`, tables from rip). Bytes, padding and references are the same.
"""
import glob
import os
import re
import subprocess
import sys
import tempfile


def texts(module):
    """Each function's name, its whole text and the tables it names."""
    parts = dict(re.findall(r'^const (\w+) = "([^"]*)"', module, re.M))
    for name, before, text, items in re.findall(r'^pub noinline fn (\w+)\([^)]*\) -> \w+ \{\n +(?:return )?unsafe \{ @asm\(\w+, ((?:\w+, )*)"([^"]*)",(.*?)\) \}\n\}', module, re.M | re.S):
        yield name, "\n".join([parts[part] for part in before.split(", ")[:-1]] + [text]), set(re.findall(r"\.(\w+) = symbol\(", items))


def split(given):
    """What is given to a macro, at the commas outside of brackets."""
    return [part.strip() for part in re.split(r",(?![^\[]*\])", given)]


def as_gnu(text, names):
    macros = set(re.findall(r"\.macro +(\w+)", text))
    out = [".intel_syntax noprefix", ".text"]
    for line in text.split("\n"):
        line = line.split("//")[0].rstrip()
        use = re.match(r"( *)(\w+) +(.+)", line)
        if use and use.group(2) in macros:
            line = use.group(1) + use.group(2) + " " + ", ".join('"' + part + '"' for part in split(use.group(3)))
        line = re.sub(r"\b([dq]?word|byte|xmmword) \[", r"\1 ptr [", line)
        for name in names:
            line = line.replace("{" + name + "}", "rip + " + name)
        out.append(re.sub(r"\{(\w+)\}", r"\\\1\\()", line))
    return "\n".join(out) + "\n"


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
    failures = functions = size = 0
    for path in sys.argv[2:] or sorted(glob.glob(os.path.join(here, "..", "..", "std", "src", "crypto", "x86_64", "*.mlx"))):
        with open(path) as file:
            module = file.read()
        found = list(texts(module))
        if len(found) != module.count("@asm("):
            print(f"{os.path.basename(path)}: {module.count('@asm(')} texts, of which {len(found)} are read here")
            failures += 1
        for name, text, names in found:
            code, references = ours(driver, text, names)
            if code is None:
                print(f"{name}: refused: " + "\n    ".join(references))
                failures += 1
                continue
            with tempfile.TemporaryDirectory() as directory:
                other, wanted = gnu(as_gnu(text, names), directory)
            if code != other or references != wanted:
                at = next((i for i, (a, b) in enumerate(zip(code, other)) if a != b), min(len(code), len(other)))
                print(f"{name}: byte {at // 2}: {code[at - at % 2:][:32]} is not {other[at - at % 2:][:32]}" if code != other else f"{name}: other references")
                failures += 1
            else:
                print(f"{name}: {len(code) // 2} bytes and {len(wanted)} references as GNU as makes them")
                functions += 1
                size += len(code) // 2
    if functions == 0:
        print("no text was compared")
        return 1
    if failures:
        return 1
    print(f"{functions} functions of std.crypto, {size} bytes, as GNU as makes them")
    return 0


if __name__ == "__main__":
    sys.exit(main())
