#!/usr/bin/env python3
"""Every form of the @asm assembler's tables against GNU as and llvm-mc.

sweep.py DRIVER [-v]: takes the tables' lines from DRIVER (driver.mlx),
writes each form with every register, every way to address memory, every
limit of its numbers, and compares the bytes. GNU as is what the assembler
follows: a difference is a failure, and so is what GNU as refuses and the
assembler takes. What the assembler refuses and GNU as takes must be a
reason of REFUSED. llvm-mc is the second witness: where its bytes differ,
its disassembler must read both the same. Without it GNU as is asked alone.
"""
import bisect
import collections
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile

LOW = ["al", "cl", "dl", "bl", "spl", "bpl", "sil", "dil"] + [f"r{n}b" for n in range(8, 16)]
WORD = ["ax", "cx", "dx", "bx", "sp", "bp", "si", "di"]
REGISTERS = {
    8: LOW + ["ah", "ch", "dh", "bh"],
    16: WORD + [f"r{n}w" for n in range(8, 16)],
    32: ["e" + w for w in WORD] + [f"r{n}d" for n in range(8, 16)],
    64: ["r" + w for w in WORD] + [f"r{n}" for n in range(8, 16)],
    128: [f"xmm{n}" for n in range(16)],
    256: [f"ymm{n}" for n in range(16)],
}
LETTER = {"b": 8, "w": 16, "d": 32, "q": 64}
SAID = {8: "byte", 16: "word", 32: "dword", 64: "qword", 128: "xmmword", 256: "ymmword"}
CONDITIONS = "o no b nae c ae nb nc e z ne nz be na a nbe s ns p pe np po l nge ge nl le ng g nle".split()
PREDICATES = "eq lt le unord neq nlt nle ord".split()
MORE_PREDICATES = PREDICATES + """eq_uq nge ngt false neq_oq ge gt true eq_os lt_oq le_oq unord_s
neq_us nlt_uq nle_uq ord_s eq_us nge_uq ngt_uq false_os neq_os ge_oq gt_oq true_us""".split()

SEVENTY = [0, 1, -1, 127, -128, 128, -129, 2147483647, -2147483648]


def addresses(rng):
    """Memory in all its forms, without the word for its width."""
    all_ = []
    for base in REGISTERS[64]:
        index = f"r{rng.choice(['ax', 'bp', '9', '12', '13'])}*{rng.choice([1, 2, 4, 8])}"
        all_ += [f"[{base}]", f"[{base} + 8]", f"[{base}+300]", rng.choice([f"[{base} + {index}]", f"[{index} + {base}]", f"[{index} + 5 + {base}]"])]
    for index in REGISTERS[64]:
        if index != "rsp":
            all_ += [f"[rax + {index}]", f"[r13 + {index}*4 - 16]", f"[8*{index} + 64]"]
    for number in SEVENTY:
        signed = f"- {-number}" if number < 0 else f"+ {number}"
        all_ += [f"[rdx {signed}]", f"[r12 + rcx*2 {signed}]", f"[{number} + rdx]"]
    all_ += ["[4096]", "[-16]", "[rcx*1]", "[rcx*1 + rdx]", "[rsp + rcx]", "[rcx + rsp]", "[{S}]", "[{S} + 24]", "[{S} - 7]", "[rip + {S}]", "[8 + {S}]"]
    all_ += ["[eax]", "[r8d]", "[esp]", "[ebp + ecx*2 + 8]", "[r9d*4 - 300]", "[r13d + r14d]", "[ecx + 0xffffffff]"]
    all_ += ["fs:[0]", "gs:[rax]", "fs:[r8d + 40]", "es:[rdi]", "cs:[rax]", "ss:[rax]", "ds:[rbp]", "ds:[rax]", "ss:[rsp]", "fs:[-8]", "ss:[r12]", "ds:[r13]"]
    return all_


def indexed(names):
    return [f"[rax + {n}*4]" for n in names] + [f"[{b} + {names[1]}*{s}]" for b in REGISTERS[64] for s in (1, 8)] + [
        f"[rbp + {names[9]}*2 + 300]", f"[{names[2]}*1]", f"[{names[12]}*8 - 8]", f"[eax + {names[3]}*2]", f"fs:[r9 + {names[3]}*2]", f"[{names[5]} + rcx]", f"[rcx + {names[5]}]"]


def immediates(kind, bits, width):
    if kind in ("one", "three"):
        return ["1" if kind == "one" else "3"]
    if kind == "u" or bits == 8 and kind == "i":
        return ["0", "1", "2", "3", "31", "127", "128", "255", "-1", "-128", "0x7f"]
    if kind == "s":
        return ["0", "1", "-1", "127", "-128", "8"] + ([f"{(1 << width) - 1}", f"{(1 << width) - 128}"] if width in (16, 32) else [])
    if bits == 64:
        return ["0", "-1", "0x0123456789abcdef", "2147483648", "-2147483649", "4294967296", "0x7fffffffffffffff", "-9223372036854775808", "0xffffffffffffffff"]
    if bits == 16:
        return ["0", "1", "128", "-129", "32767", "65535", "-32768", "256"]
    if bits == 32:
        return ["0", "1", "128", "-129", "2147483647", "4294967295", "-2147483648", "65536"]
    return ["0", "1", "128", "-129", "2147483647", "-2147483648", "65536"]


class Row:
    def __init__(self, line):
        fields = line.split()
        self.line = line
        self.name, self.widths, self.operands, self.code, self.flags, self.features = fields[:6]
        self.more = fields[6:]
        self.letters = "" if self.widths == "-" else self.widths.lower()
        self.slots = [] if self.operands == "-" else self.operands.split(",")


def split(slot):
    if slot.startswith("xmm0"):
        return "xmm0", 0
    match = re.match(r"([A-Za-z]+)(\d*)", slot)
    return match.group(1), int(match.group(2) or 0)


def memory_width(slot, width, length):
    """How wide the memory of a slot is; 0 when no word says it."""
    kind, bits = split(slot)
    if kind in ("r", "rm", "R", "o", "hr", "B", "m"):
        wide = 0 if slot == "m@" else bits or width
    elif kind[1:] == "i":
        wide = 0
    else:
        wide = bits or (256 if "y" in kind.lower() else length if "v" in kind.lower() else 128)
    return wide if wide in SAID else 0


def choices(slot, width, length, memory):
    """All an operand may be: registers and memory, or numbers."""
    kind, bits = split(slot)
    registers, places = [], []
    if kind in ("r", "rm", "R", "o", "hr", "B", "m"):
        if kind != "m":
            registers = REGISTERS[bits or width]
        if kind in ("m", "rm"):
            places = memory
    elif kind == "a":
        registers = [REGISTERS[bits or width][0]]
    elif kind in ("cl", "dx", "fs", "gs", "xmm0"):
        registers = [kind]
    elif kind == "sr":
        registers = ["es", "ss", "ds", "fs", "gs"]
    elif kind == "cr":
        registers = ["cr0", "cr2", "cr3", "cr4", "cr8"]
    elif kind == "dr":
        registers = [f"dr{n}" for n in (0, 1, 2, 3, 6, 7)]
    elif kind in ("i", "s", "u", "one", "three"):
        return immediates(kind, bits or (width if kind == "i" else 8), width)
    elif kind == "j":
        return ["1b", "1f"] + ([] if bits else ["{F}"])
    elif kind[1:] == "i":
        places = indexed(REGISTERS[256 if kind[0] == "y" else 128])
    else:
        size = 256 if "y" in kind.lower() else length if "v" in kind.lower() else 128
        if kind != "mv":
            registers = REGISTERS[size]
        if kind.endswith("m") or kind == "mv":
            places = memory
    return registers + places


def statements(row, rng, memory):
    """Texts of a form, and whether a word in them is not the right one."""
    names = [row.name]
    if "?" in row.name:
        some = CONDITIONS if not row.name.startswith(("cmp?", "vcmp?")) else MORE_PREDICATES if row.name[0] == "v" else PREDICATES
        names = [row.name.replace("?", c) for c in some]
    widths = [LETTER[c] for c in row.letters] or [0]
    lengths = [128, 256] if re.search(r"(^|,)[hl]?(v|V|mv)", row.operands) else [128]
    for width in widths:
        for length in lengths:
            lists = [choices(slot, width, length, memory) for slot in row.slots]
            wide = [memory_width(slot, width, length) for slot in row.slots]
            seen = set()

            def say(mnemonic, operands):
                # The word before an address: mostly the right one, else none
                # or another.
                wrong = False
                written = []
                for operand, bits in zip(operands, wide):
                    if "[" in operand:
                        chance = rng.random()
                        if chance < 0.06:
                            other = rng.choice([w for w in SAID if w != bits])
                            wrong = True
                            operand = f"{SAID[other]} {operand}"
                        elif bits and chance < 0.75:
                            operand = f"{SAID[bits]} {'ptr ' if chance < 0.2 else ''}{operand}"
                    written.append(operand)
                text = (mnemonic + " " + ", ".join(written)).strip()
                if text not in seen:
                    seen.add(text)
                    return [(text, wrong)]
                return []

            base = [rng.choice(one) for one in lists]
            out = []
            for name in names:
                out += say(name, base)
            for at, one in enumerate(lists):
                for value in one:
                    operands = [rng.choice(l) if rng.random() < 0.3 else b for l, b in zip(lists, base)]
                    operands[at] = value
                    out += say(rng.choice(names), operands)
            if lists:
                for _ in range(12):
                    out += say(rng.choice(names), [rng.choice(one) for one in lists])
                    # Registers alone.
                    out += say(rng.choice(names), [rng.choice([o for o in one if "[" not in o] or one) for one in lists])
            for text, wrong in out:
                yield text, wrong
                first = text.split(", ")[0]
                if "lock" in row.more and "[" in (text if row.name == "xchg" else first) and rng.random() < 0.4:
                    yield "lock " + text, wrong
                if "rep" in row.more or "repe" in row.more:
                    yield "rep " + text, wrong
                if "repe" in row.more:
                    yield "repe " + text, wrong
                    yield "repne " + text, wrong


def labelled(text, line):
    if re.search(r"\b1b\b", text):
        return "1: " + text
    if re.search(r"\b1f\b", text):
        return text + line + "1:"
    return text


def others(text):
    """A text as GNU as and llvm-mc read it: `ptr` behind a width, `rip` with a symbol."""
    text = re.sub(r"\b(byte|word|dword|qword|xmmword|ymmword) (?!ptr)", r"\1 ptr ", text)
    return re.sub(r"\{(\w)\}", r"\1", re.sub(r"(rip \+ )?\{S\}", "rip + S", text))


def ours(driver, texts):
    lines = "\n".join(labelled(t, "\x01") for t in texts)
    out = subprocess.run([driver], input="lines\n" + lines + "\n", capture_output=True, text=True, check=True).stdout.split("\n")[:-1]
    assert len(out) == len(texts), (len(out), len(texts))
    return out


def gnu(texts, directory):
    """Bytes and relocation of each text, or what GNU as says against it."""
    source, listing, made = (os.path.join(directory, n) for n in ("a.s", "a.lst", "a.o"))
    said, warned = {}, {}
    # (With an error in it there are no addresses: those lines go first.)
    for _ in range(2):
        with open(source, "w") as file:
            file.write(".intel_syntax noprefix\n" + "\n".join("" if i in said else labelled(others(t), "; ") for i, t in enumerate(texts)) + "\n")
        run = subprocess.run(["as", "--64", f"-aln={listing}", "--listing-lhs-width=8", source, "-o", made], capture_output=True, text=True)
        for line in run.stderr.splitlines():
            match = re.match(r".*?:(\d+): (Error|Warning): (.*)", line)
            if match:
                (said if match.group(2) == "Error" else warned).setdefault(int(match.group(1)) - 2, match.group(3))
    code, starts = [""] * len(texts), {}
    for line in open(listing):
        match = re.match(r" *(\d+) ([0-9a-f]{4,}) ((?:[0-9A-F]+ ?)+)", line)
        if match:
            number = int(match.group(1)) - 2
            code[number] += match.group(3).replace(" ", "").lower()
            starts.setdefault(int(match.group(2), 16), number)
    relocations = {}
    out = subprocess.run(["readelf", "-rW", made], capture_output=True, text=True).stdout
    begins = sorted(starts)
    for line in out.splitlines():
        match = re.match(r"([0-9a-f]{16}) +[0-9a-f]+ +R_X86_64_(\w+) +[0-9a-f]* *(\w+) ([-+]) ([0-9a-f]+)", line)
        if match:
            at = int(match.group(1), 16)
            begin = begins[bisect.bisect_right(begins, at) - 1]
            addend = int(match.group(5), 16) * (-1 if match.group(4) == "-" else 1)
            relocations[starts[begin]] = f" {at - begin} {addend} {match.group(3)}"
    return [("! " + said[i]) if i in said else code[i] + relocations.get(i, "") for i in range(len(texts))], warned


def llvm(texts, directory):
    source = os.path.join(directory, "l.s")
    with open(source, "w") as file:
        file.write(".intel_syntax noprefix\n")
        for i, text in enumerate(texts):
            file.write(f"L{i}:\n{labelled(others(text), '; ')}\n")
    run = subprocess.run(["llvm-mc", "--triple=x86_64-linux-gnu", "--mattr=+avx2,+bmi", "--show-encoding", source], capture_output=True, text=True)
    code, at = [None] * len(texts), -1
    for line in run.stdout.splitlines():
        match = re.match(r"L(\d+):", line)
        if match:
            at = int(match.group(1))
            code[at] = ""
        match = re.search(r"encoding: \[([^\]]*)\]", line)
        if match:
            code[at] += "".join(b[2:] if re.fullmatch("0x[0-9a-f]{2}", b) else "??" for b in match.group(1).split(","))
    for line in run.stderr.splitlines():
        match = re.match(r".*?:(\d+):\d+: error: (.*)", line)
        if match:
            code[(int(match.group(1)) - 2) // 2] = "! " + match.group(2)
    return code


def sorted_operands(line):
    """An instruction with its operands in one order: a sum's may change places."""
    name, _, operands = line.partition(" ")
    return name, sorted(re.split(r", (?![^(]*\))", operands))


def disassembled(codes):
    """What llvm-mc's disassembler reads in each (an int3 stands between)."""
    text = "\n".join(" ".join("0x" + (c[i:i + 2] if c[i] != "?" else "00") for i in range(0, len(c), 2)) + " 0xcc" for c in codes)
    run = subprocess.run(["llvm-mc", "--triple=x86_64-linux-gnu", "--disassemble", "--mattr=+avx2"], input=text, capture_output=True, text=True)
    lines = [re.sub(r"\s+", " ", line.strip()) for line in run.stdout.splitlines() if line.strip() and not line.strip().startswith(".")]
    # (A segment the address has anyway may be written or not.)
    lines = [re.sub(r"%[ds]s:(?=\S*\()", "", re.sub(r" # imm.*", "", line)) for line in lines]
    return [one.strip(" |").replace("lock | ", "lock ") for one in " | ".join(lines).split("int3")[:-1]]


# What GNU as takes and the assembler refuses, by what the assembler says.
REFUSED = [
    # A number of 8 bits that has no sign: GNU as takes -1 in some
    # instructions and not in others.
    (r".", r"-\d+ does not fit `\w+`, which takes 0 to 255 here"),
    # A number that has more bits than the instruction: GNU as cuts it,
    # with a warning at most.
    (r".", r"-?\d+ does not fit `\w+`, which takes (-128 to 255|-32768 to 65535|-2147483648 to 4294967295) here"),
    # No instruction to the processor: GNU as warns.
    (r"v\w*gather", r"takes a register of its own for the result"),
    # No instruction to the processor, and GNU as says nothing.
    (r"mov cs, ", r"does not write `cs`"),
    # GNU as takes 64 bits and says nothing.
    (r"push|pop", r"does not say how wide"),
]


# Where llvm-mc puts the sources of a sum the other way round for a shorter
# prefix, and where it writes another width that does the same.
COMMUTES = re.compile(r"xchg |v(add|mul|and|or|xor|cmp|max|min|pcmpeq|padd|pand|por|pxor|pavg|pmul|pmadd|pmax|pmin|psad|unpck|punpck)")
NARROWER = re.compile(r"(sldt|str) r|(push|pop) [fg]s$|mov \w+, [c-gs]s$|mov [c-gs]s, ")


# What the assembler takes and GNU as calls ambiguous: a 16-bit register is
# extended from 8 bits alone.
TAKEN = re.compile(r"mov[sz]x (r\d+w|[a-ds][xpi]),")


def main():
    driver = sys.argv[1]
    verbose = "-v" in sys.argv
    rng = random.Random(20250)
    rows = [Row(line) for line in subprocess.run([driver], input="forms\n", capture_output=True, text=True, check=True).stdout.splitlines()]
    failures = 0
    texts, owners, wrongs = [], [], []
    every = addresses(rng)
    for row in rows:
        # Fewer addresses for a form of many like it.
        memory = every if rng.random() < 0.12 else rng.sample(every, 24)
        for text, wrong in statements(row, rng, memory):
            texts.append(text)
            wrongs.append(wrong)
            owners.append(row)
    witness = shutil.which("llvm-mc") is not None
    with tempfile.TemporaryDirectory() as directory:
        mine = ours(driver, texts)
        theirs, warned = gnu(texts, directory)
        second = llvm(texts, directory) if witness else [None] * len(texts)
    kinds = collections.Counter()
    shown = collections.Counter()
    covered = collections.Counter()
    differ = []
    for i, text in enumerate(texts):
        a, b = mine[i], theirs[i]
        # (Where GNU as warns that it guesses a width, the assembler refuses.)
        if i in warned and "no instruction mnemonic suffix given" in warned[i]:
            b = "! " + warned[i]
        # (Another width may be another form's: then both witnesses take it.)
        if witness and not a.startswith("!") and wrongs[i] and (second[i] is None or second[i].startswith("!")):
            b = "! the width is wrong"
        if not a.startswith("!") and a == b:
            kinds["same"] += 1
            covered[owners[i].line] += 1
            if second[i] is not None and not second[i].startswith("!"):
                bytes_ = a.split(" ")[0]
                if len(bytes_) != len(second[i]) or any(y != "??" and x != y for x, y in zip(re.findall("..", bytes_), re.findall(r"..", second[i]))):
                    differ.append((text, bytes_, second[i]))
                else:
                    kinds["llvm-mc the same"] += 1
            elif witness:
                kinds["llvm-mc refuses"] += 1
                if verbose:
                    key = ("llvm", owners[i].name)
                    if shown[key] == 0:
                        print(f"llvm-mc refuses: {text}: {second[i]}")
                    shown[key] += 1
            continue
        if wrongs[i] and a.startswith("! 8010") and re.search(r" bits, and `|an address without a width", a):
            kinds["a wrong width refused"] += 1
            continue
        kind = "both refuse" if a.startswith("!") and b.startswith("!") else "only the assembler refuses" if a.startswith("!") else "only GNU as refuses" if b.startswith("!") else "different bytes"
        if kind == "only the assembler refuses" and any(re.match(t, text) and re.search(m, a) for t, m in REFUSED):
            kind = "refused on purpose"
        if kind == "only GNU as refuses" and TAKEN.match(text) and "ambiguous" in b and not (second[i] or "").startswith("!"):
            kind = "taken on purpose"
        kinds[kind] += 1
        if kind in ("taken on purpose", "both refuse", "refused on purpose"):
            continue
        failures += 1
        key = (kind, owners[i].line)
        shown[key] += 1
        if shown[key] <= (3 if verbose else 1) and sum(1 for k in shown if k[0] == kind) <= (400 if verbose else 25):
            print(f"{kind}: {text}: {a} / {b}" + (f" (warning: {warned[i]})" if i in warned else ""))
    if differ:
        # The same instruction, only written otherwise?
        left, right = disassembled([d[1] for d in differ]), disassembled([d[2] for d in differ])
        if len(left) != len(right) or len(left) != len(differ):
            print(f"llvm-mc's disassembler reads {len(left)} and {len(right)} instructions in {len(differ)}")
            failures += 1
        else:
            for (text, a, b), l, r in zip(differ, left, right):
                if l == r:
                    kinds["llvm-mc another code of the same instruction"] += 1
                elif COMMUTES.match(text) and sorted_operands(l) == sorted_operands(r):
                    kinds["llvm-mc the sources the other way round"] += 1
                elif NARROWER.match(text):
                    kinds["llvm-mc another width of the same instruction"] += 1
                else:
                    kinds["llvm-mc another instruction"] += 1
                    failures += 1
                    key = ("another", text.split()[0])
                    shown[key] += 1
                    if shown[key] <= 1:
                        print(f"llvm-mc: {text}: {a} {l} / {b} {r}")
    for row in rows:
        if covered[row.line] == 0:
            print(f"no text of this form is the same: {row.line}")
            failures += 1
    print(f"{len(rows)} forms, {len(texts)} instructions: " + ", ".join(f"{n} {k}" for k, n in kinds.most_common()))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
