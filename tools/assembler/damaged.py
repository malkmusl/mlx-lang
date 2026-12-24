#!/usr/bin/env python3
"""Damaged texts: the @asm assembler answers every one.

damaged.py DRIVER [SEED [COUNT]]: takes the texts of tests/support/
asm_refusals.txt, asm_effects.txt and asm_macros.txt, damages each (letters,
words and lines taken out, put in, doubled, two texts joined) and gives it
to DRIVER (driver.mlx, `asked`). A text is read or refused with a message; the
driver neither crashes nor waits. The first text of each failure is printed.
"""
import random
import re
import subprocess
import sys

TABLES = ["tests/support/asm_refusals.txt", "tests/support/asm_effects.txt", "tests/support/asm_macros.txt"]
WORDS = """{ } {{ }} [ ] ( ) , : - ~ * / % << .rept .endr .macro .endm .if .else .endif .irp .set .balign 1: 1b 2f loop: jmp call ret push pop rsp
    0x 0fh 18446744073709551616 9223372036854775807 -9223372036854775808 " ' \\ ptr rel lock rep xmm0 ymm15 cr8 fs: {n} {x:8} mul cpuid std cld""".split()
WORDS += ["\n", "\t", "\x7f", "\x80", ".rept 3\n", ".endr\n", ".macro m a\n", ".endm\n", "m m\n", ".irp x, a, b\n"]
AT_ONCE = 1000
ANSWER = re.compile(r"80(?:03|1[0-3]) .|(?:reads|writes|keeps|stack|upper|returned|nothing) ?")


def cases():
    found = []
    for path in TABLES:
        with open(path, encoding="utf-8") as file:
            for case in file.read().split("\n\n"):
                lines = [line for line in case.split("\n") if not line.startswith(("=>", "//"))]
                if len(lines) > 1:
                    found.append((lines[0], "\n".join(lines[1:])))
    return found


def damaged(text, all_cases, rng):
    for _ in range(rng.choice([1, 1, 2, 4])):
        kind, at = rng.randrange(7), rng.randrange(len(text) + 1)
        if kind == 0:
            text = text[:at] + text[at + rng.choice([1, 1, 3, 9]):]
        elif kind == 1:
            text = text[:at] + chr(rng.randrange(32, 127)) + text[at:]
        elif kind == 2:
            text = f"{text[:at]} {rng.choice(WORDS)} {text[at:]}"
        elif kind == 3:
            lines = text.split("\n")
            lines.insert(rng.randrange(len(lines) + 1), rng.choice(lines))
            text = "\n".join(lines)
        elif kind == 4:
            lines = text.split("\n")
            del lines[rng.randrange(len(lines))]
            text = "\n".join(lines)
        elif kind == 5:
            other = rng.choice(all_cases)[1]
            text = text[:at] + other[rng.randrange(len(other) + 1):]
        else:
            parts = re.findall(r"\s+|\S+", text)
            if parts:
                parts[rng.randrange(len(parts))] = rng.choice(WORDS)
            text = "".join(parts)
    return text


def answers(driver, some):
    """The driver's answers, or None when it does not give one to each."""
    asked = "asked\n" + "".join(items + "\2" + text.replace("\n", "\1") + "\n" for items, text in some)
    try:
        run = subprocess.run([driver], input=asked.encode("latin-1"), capture_output=True, timeout=60)
    except subprocess.TimeoutExpired:
        return None
    lines = run.stdout.decode("latin-1").split("\n")[:-1]
    return lines if run.returncode == 0 and len(lines) == len(some) else None


def main():
    driver = sys.argv[1]
    rng = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
    count = int(sys.argv[3]) if len(sys.argv) > 3 else 20000
    known = cases()
    tests = []
    for _ in range(count):
        items, text = rng.choice(known)
        tests.append((rng.choice(known)[0] if rng.random() < 0.1 else items, damaged(text, known, rng)))
    failures = refused = 0
    for start in range(0, count, AT_ONCE):
        some = tests[start:start + AT_ONCE]
        said = answers(driver, some)
        if said is None:
            failures += 1
            while len(some) > 1:
                half = some[:len(some) // 2]
                some = half if answers(driver, half) is None else some[len(half):]
            print(f"no answer to {some[0]!r}")
            continue
        for case, answer in zip(some, said):
            refused += answer.startswith("80")
            if not ANSWER.match(answer):
                failures += 1
                print(f"{answer!r} to {case!r}")
    print(f"{count} damaged texts, {refused} refused with a message, {failures} without an answer")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
