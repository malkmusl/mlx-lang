#!/usr/bin/env python3
"""Writes tests/support/asm_encodings.txt.

table.py DRIVER > tests/support/asm_encodings.txt: two instructions of each
form (sweep.py makes them), the bytes that GNU as and the assembler both
make, and where compiler/cc/asm.mlx, mlx-cc's assembler, reads the same
instruction in AT&T's syntax and makes the same bytes, that text (objdump
writes it). What mlx-cc's makes otherwise is said on standard error.

With `--check FILE` nothing is written: GNU as is asked for the bytes of
FILE's instructions.
"""
import collections
import os
import random
import re
import subprocess
import sys
import tempfile

import sweep

HEADER = """// Instructions and their bytes, two of every form of the assembler's tables:
// GNU as makes the same. Behind the bytes ` OFFSET ADDEND NAME` of a symbol
// that they name, and in the third column the instruction in AT&T's syntax
// where mlx-cc's assembler makes the same bytes of it.
// (Written by tools/assembler/table.py; tests/912_asm_encodings_runtime.mlx
// and tests/913_asm_both_assemblers_runtime.mlx read it.)
"""


def at_t(codes, directory):
    """Each code as objdump writes it, or None."""
    source, made = os.path.join(directory, "t.s"), os.path.join(directory, "t.o")
    with open(source, "w") as file:
        for i, code in enumerate(codes):
            file.write(f"L{i}: .byte " + ",".join("0x" + code[k:k + 2] for k in range(0, len(code), 2)) + "\n")
    subprocess.run(["as", "--64", source, "-o", made], check=True)
    out = subprocess.run(["objdump", "-d", "-M", "suffix", "--insn-width=15", made], capture_output=True, text=True, check=True).stdout
    found = [[] for _ in codes]
    at = None
    for line in out.splitlines():
        match = re.match(r"[0-9a-f]+ <L(\d+)>:", line)
        if match:
            at = int(match.group(1))
        match = re.match(r" +[0-9a-f]+:\t[0-9a-f ]+\t(.*)", line)
        if match and at is not None:
            found[at].append(re.sub(r"\s+", " ", re.sub(r"\s*(#|<).*", "", match.group(1))).strip())
    return [one[0] if len(one) == 1 and "(bad)" not in one[0] else None for one in found]


def check(path):
    lines = [line.rstrip("\n").split(" => ") for line in open(path) if " => " in line and not line.startswith("//")]
    with tempfile.TemporaryDirectory() as directory:
        theirs, _ = sweep.gnu([line[0] for line in lines], directory)
    failures = [(line[0], line[1], code) for line, code in zip(lines, theirs) if line[1] != code]
    for text, ours, code in failures[:20]:
        print(f"{text}: {ours} in the table, {code} from GNU as")
    print(f"{len(lines)} instructions of the table, {len(failures)} otherwise in GNU as")
    return 1 if failures else 0


def main():
    if sys.argv[1] == "--check":
        return check(sys.argv[2])
    driver = sys.argv[1]
    rng = random.Random(912)
    rows = [sweep.Row(line) for line in subprocess.run([driver], input="forms\n", capture_output=True, text=True, check=True).stdout.splitlines()]
    every = sweep.addresses(rng)
    texts, owners = [], []
    for number, row in enumerate(rows):
        for text, wrong in sweep.statements(row, rng, rng.sample(every, 12)):
            if not wrong and not re.search(r"\b1f\b", text):
                texts.append("1: " + text if re.search(r"\b1b\b", text) else text)
                owners.append(number)
    chosen = collections.defaultdict(list)
    with tempfile.TemporaryDirectory() as directory:
        mine, (theirs, _) = subprocess.run([driver], input="lines\n" + "\n".join(texts) + "\n", capture_output=True, text=True, check=True).stdout.split("\n"), sweep.gnu(texts, directory)
        for text, owner, a, b in zip(texts, owners, mine, theirs):
            if a == b and not a.startswith("!"):
                chosen[owner].append((text, a))
        table = []
        for number in range(len(rows)):
            some = chosen[number]
            if not some:
                print(f"no instruction of {rows[number].line}", file=sys.stderr)
                continue
            plain = [one for one in some if "[" not in one[0]]
            memory = [one for one in some if "[" in one[0]]
            high = [one for one in plain if re.search(r"\br(8|9|1\d)|mm(8|9|1\d)", one[0])]
            table += dict.fromkeys(([rng.choice(high or plain)] if plain else []) + ([rng.choice(memory)] if memory else []) + ([rng.choice(plain)] if not memory else []))
        table = list(dict.fromkeys(table))
        other = at_t([code.split(" ")[0] for _, code in table], directory)
    asked = [i for i, (text, code) in enumerate(table) if other[i] and " " not in code and not text.startswith("1:")]
    made = subprocess.run([driver], input="cc\n" + "\n".join(other[i] for i in asked) + "\n", capture_output=True, text=True, check=True).stdout.split("\n")
    kinds = collections.Counter()
    for i, code in zip(asked, made):
        if code != table[i][1]:
            kinds["refuses" if code.startswith("!") else "makes otherwise"] += 1
            if not code.startswith("!"):
                print(f"mlx-cc's assembler: {other[i]}: {code}, not {table[i][1]}", file=sys.stderr)
            other[i] = None
        else:
            kinds["makes the same"] += 1
    for i in set(range(len(table))) - set(asked):
        other[i] = None
    print(HEADER)
    for (text, code), more in zip(table, other):
        print(f"{text} => {code}" + (f" => {more}" if more else ""))
    print(f"{len(table)} instructions; mlx-cc's assembler " + ", ".join(f"{k} of {n}" for k, n in kinds.most_common()), file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
