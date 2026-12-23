#!/usr/bin/env python3
"""The @asm assembler's tables are written as forms.mlx says.

tables.py TABLE...: the tables (compiler/selfhost/backend/x86_64/assembler/
forms_*.mlx) are sorted by the bytes of the mnemonics, a mnemonic is in one
of them only, and every field is one that forms.mlx reads: the reader takes
a table's word for it. No line says twice what another says.
"""
import re
import sys

KIND = r"(?:rm|r|m|o|a|R|hr|B|xm|x|X|hx|lx|ym|y|Y|hy|ly|vm|v|V|hv|lv|mv|xt|Xt|sr|cr|dr|fs|gs|i|cl|dx|xmm0|one|three|j)"
OPERAND = re.compile(rf"(?:s8|u8|i64|j8|xi(?:32|64)|yi(?:32|64)|{KIND}(?:8|16|32|64|128|256)?|m(?:0|80|4096))(?::\d+)?[=+@]?(?:\d+)?")
CODE = re.compile(r"(?:V\.)?(?:(?:66|F2|F3|67)\.)*(?:W\.)?(?:L1\.)?(?:0F\.|0F38\.|0F3A\.)?[0-9A-F]{2}(?:/[0-7]|:[0-9A-F]{2})?")
FLAGS = re.compile(r"-|[.wur+m?]{6}")
MARKS = set("lock rep repe same truth count plain d64 push pop branch jump call return leaves stops keeps cld std zeroupper zeroall vectors= vectors~ perhaps".split())
NAMED = "al ah ax eax rax cl cx ecx rcx dx edx rdx bx ebx rbx rsi rdi rsp rbp r8 r9 r10 r11 xmm0 A C D".split()
IMPLICIT = re.compile(rf"(?:{'|'.join(NAMED)}|\[(?:rax|rsi|rdi|rbx)\]\d*)[=+*@]?")
FEATURES = set("sse3 ssse3 sse4_1 sse4_2 popcnt avx avx2 fma f16c bmi1 bmi2 lzcnt movbe adx aes vaes pclmulqdq vpclmulqdq sha cx16 rdrand rdseed rdtscp rdpid xsave xsaveopt xsavec xsaves fsgsbase invpcid smap clflushopt clwb".split())


def lines_of(path):
    """The table's lines with their numbers in the file."""
    with open(path, encoding="utf-8") as file:
        text = file.read()
    start = text.index('pub const FORMS = "') + len('pub const FORMS = "')
    end = text.index('"', start)
    first = text.count("\n", 0, start) + 1
    if not text[start:end].endswith("\n"):
        print(f"{path}: the last line does not end")
    return [(first + i, line) for i, line in enumerate(text[start:end].split("\n")[:-1])]


def wrong_in(line):
    fields = line.split()
    if len(fields) < 6 or line != line.rstrip() or "\t" in line:
        return "six fields at least, and nothing behind the last"
    name, widths, operands, code, flags, features, *more = fields
    if not re.fullmatch(r"[a-z][a-z0-9]*\??[a-z0-9]*", name):
        return f"`{name}` is no mnemonic"
    if not re.fullmatch(r"-|(?=.)[bB]?[wW]?[dD]?[qQ]?", widths):
        return f"widths `{widths}`"
    if operands != "-":
        for operand in operands.split(","):
            if not OPERAND.fullmatch(operand):
                return f"operand `{operand}`"
        if len(operands.split(",")) > 4:
            return "more than four operands"
        # (A vector is as wide as its registers; an address that is only
        # computed has the width of nothing.)
        if widths == "-" and any(re.fullmatch(r"(?:rm|r|m|o|a|R|hr|B)[=+]?", operand) for operand in operands.split(",")):
            return "an operand of the instruction's width, which has none"
    if not CODE.fullmatch(code):
        return f"code `{code}`"
    if not FLAGS.fullmatch(flags):
        return f"flags `{flags}`"
    if features != "-":
        for feature in re.split(r"[&|]", features):
            if feature not in FEATURES:
                return f"feature `{feature}`"
    for word in more:
        if word not in MARKS and not IMPLICIT.fullmatch(word):
            return f"`{word}` says nothing"
    if len(more) != len(set(more)):
        return "a word stands twice"
    if sum(word not in MARKS for word in more) > 6:
        return "more than six registers and memories"
    return None


def main():
    failures = count = 0
    table_of = {}
    for path in sys.argv[1:]:
        before, seen = "", {}
        for number, line in lines_of(path):
            count += 1
            name = line.split(" ")[0]
            said = wrong_in(line)
            if name.encode() < before.encode():
                said = f"`{name}` stands behind `{before}`"
            if table_of.setdefault(name, path) != path:
                said = f"`{name}` is in {table_of[name]} too"
            same = " ".join(line.split()[:4])
            if same in seen:
                said = f"line {seen[same]} is the same form"
            seen[same] = number
            before = name
            if said:
                print(f"{path}:{number}: {said}")
                failures += 1
    print(f"{count} forms of {len(table_of)} mnemonics, {failures} written wrongly")
    return 1 if failures or count == 0 else 0


if __name__ == "__main__":
    sys.exit(main())
