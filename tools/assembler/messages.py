#!/usr/bin/env python3
"""The assembler's messages, the specification and the cases that hold them.

messages.py SPEC CASES...: every message of the groups MLX-E8010 to E8013
and E8003 in SPEC (spec/00-language/asm.xml) that the assembler says must be
the answer of a case (tests/support/asm_*.txt), and every answer with a
message must be one of SPEC's. OTHERS are the ones the compiler around the
assembler says; tests/asm holds those.
"""
import re
import sys
import xml.etree.ElementTree

CODES = {"MLX-E8003", "MLX-E8010", "MLX-E8011", "MLX-E8012", "MLX-E8013"}
# What the compiler says of the operands before the assembler is asked.
OTHERS = [
    "operand `{name}` stands twice",
    "`{word}` is no place",
    "`{register}` holds the function's frame: it is no place",
    "`{register}` holds the thread's value arena: it is no place",
    "`{register}` is the place of `{name}` and of `{name}`",
    "`{register}` is the place of `{name}` and in `clobber`",
    "no register is left for `{name}`",
    "a slice does not go into a register",
    "a {type} does not go into a register",
    "a number without a type does not say its width",
    "a {type} goes into `{place}`, not into `{place}`",
    "a bool goes into `flag`, not a {type}",
    "`{name}` is given {bits} bits and gives {bits}",
    "field `{field}` of {type} has no output",
    "output `{name}` is no field of {type}",
    "`{name}` is an output, and the type is `{type}`",
    "one output is wanted for a {type}, {count} are there",
    "a {type} is no output",
    "a tuple does not name its outputs",
    "`{word}` is no condition",
    "`{word}` is no feature this compiler knows",
    "`symbol` does not take `{name}`: it is",
]
# (Of `clobber`; the same words of a register in the text are 8010.)
CLOBBER = ("8011", "`{word}` is no register")


def pattern(message):
    """The message as a pattern: `{...}` is anything, `{{...}}` with braces."""
    out, at = "", 0
    while at < len(message):
        if message.startswith("{{", at):
            end = message.index("}}", at)
            out += r"\{.+\}"
            at = end + 2
        elif message[at] == "{" and message[at + 1] not in "`":
            depth, end = 0, at
            while True:
                depth += {"{": 1, "}": -1}.get(message[end], 0)
                end += 1
                if depth == 0:
                    break
            out += ".+"
            at = end
        else:
            out += re.escape(message[at])
            at += 1
    return out


def main():
    root = xml.etree.ElementTree.parse(sys.argv[1]).getroot()
    wanted = []
    for group in root.iter():
        for message in group:
            code = message.get("code") or group.get("code")
            if message.tag.endswith("Message") and code in CODES:
                wanted.append((code[5:], "".join(message.itertext()), message.get("help") or ""))
    answers = []
    for path in sys.argv[2:]:
        with open(path, encoding="utf-8") as file:
            for number, line in enumerate(file, 1):
                # (A ` | ` between backquotes is the text's own.)
                match = re.match(r"=> (8\d\d\d) (?:\{\w+\}|\d+:\d+\+\d+(?: from \d+:\d+)?) ((?:`[^`]*`|.)*?)(?: \| (.*))?$", line.rstrip("\n"))
                if match:
                    answers.append((path, number) + match.groups())
    failures = 0
    said = set()
    for path, number, code, words, help_line in answers:
        of = [i for i, (c, m, _) in enumerate(wanted) if c == code and re.fullmatch(pattern(m), words)]
        if not of:
            print(f"{path}:{number}: not in the specification: {code} {words}")
            failures += 1
        elif not any(re.fullmatch(pattern(wanted[i][2]) if wanted[i][2] else "", help_line or "") or "{" in wanted[i][2] for i in of):
            print(f"{path}:{number}: the specification has another help: {wanted[of[0]][2]!r}, not {help_line!r}")
            failures += 1
        said.update(of)
    for i, (code, message, _) in enumerate(wanted):
        if i not in said and (code, message) != CLOBBER and not any(message.startswith(other) for other in OTHERS):
            print(f"no case is answered with {code} {message}")
            failures += 1
    print(f"{len(wanted)} messages in the specification, {len(answers)} answers, {len(said)} messages said by a case")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
