#!/usr/bin/env python3
"""What the @asm assembler's tables say of each instruction, held against
the processor this runs on.

processor.py DRIVER [-v] [MNEMONIC ...]: writes the instructions of every form a program may
run, with several registers and kinds of memory, and has DRIVER (driver.mlx,
`run`; processor.mlx says what is compared) run them. The forms that are not
run are listed by name with the reason: the kernel's, those that would end or
stop the program, and those this processor has not.
"""
import concurrent.futures
import random
import re
import subprocess
import sys

from sweep import CONDITIONS, LETTER, MORE_PREDICATES, PREDICATES, REGISTERS, SAID, Row, choices, memory_width, split

# The features of the tables by Linux's names of them, where they differ.
LINUX = {"sse3": "pni", "lzcnt": "abm", "sha": "sha_ni"}

NOT_RUN = {
    "the kernel's": """clac cli clts hlt in insb insd insw out outsb outsd outsw invd invlpg invpcid iretd iretq lgdt lidt lldt lmsw ltr monitor mwait
        rdmsr rdpmc retfq rfe sti stac swapgs sysenter sysexitq sysretd sysretq wbinvd wrmsr xrstors xrstors64 xsaves xsaves64 xsetbv
        sgdt sidt sldt smsw str""",
    "a way through the text": "call j? jecxz jmp jrcxz loop loope loopne loopnz loopz ret int int3 into syscall ud2",
    "the program's own state": "wrfsbase wrgsbase cld std",
    "a memory image": "fxrstor fxrstor64 fxsave fxsave64 xrstor xrstor64 xsave xsave64 xsavec xsavec64 xsaveopt xsaveopt64",
}


def reason(row, have):
    for why, names in NOT_RUN.items():
        if row.name in names.split():
            return why
    if re.search(r"\b(cr|dr|sr)\b", " ".join(split(s)[0] for s in row.slots)) and row.slots and any(split(s)[0] in ("cr", "dr") for s in row.slots):
        return "the kernel's"
    if any(split(s)[0] in ("sr", "fs", "gs") for s in row.slots) and split(row.slots[0])[0] in ("sr", "fs", "gs") and row.name != "push":
        return "the program's own state"
    features = [f for f in re.split(r"[&|]", row.features) if f != "-"]
    if any(LINUX.get(f, f) not in have for f in features):
        return "not in this processor"
    return ""


def texts(row, rng, few):
    names = [row.name]
    if "?" in row.name:
        some = CONDITIONS if not row.name.startswith(("cmp?", "vcmp?")) else MORE_PREDICATES if row.name[0] == "v" else PREDICATES
        names = [row.name.replace("?", c) for c in some]
    lengths = [128, 256] if re.search(r"(^|,)[hl]?(v|V|mv)", row.operands) else [128]
    made = []
    for width in [LETTER[c] for c in row.letters] or [0]:
        for length in lengths:
            lists, wide = [], []
            for slot in row.slots:
                kind, _ = split(slot)
                vector = "ymm" if kind[0] == "y" else "xmm"
                bits = memory_width(slot, width, length)
                word = f"{SAID[bits]} " if bits else ""
                if kind[1:] == "i":
                    memory = [f"[rbx + {vector}14*4]", f"[rbp + {vector}13 + 32]"]
                elif slot.endswith("@"):
                    memory = ["[rbx + rcx*4 + 7]", "[rsi + rdi]", "[r9]", "[eax + 5]", "[edx + r8d*2]", "[rbp + 1]"]
                else:
                    # (A text writes no memory whose address names rbp.)
                    third = "[rbx + 32]" if "=" in slot or "+" in slot else "[rbx + rbp*8]"
                    memory = [word + a for a in ("[rbx]", "[rbx + 64]", third, "[ebx]", "[rsp]", "[rsp]")]
                every = choices(slot, width, length, memory)
                if row.name in ("div", "idiv", "ldmxcsr", "vldmxcsr"):
                    every = [c for c in every if "64]" not in c and "rbp*" not in c]
                every = [c for c in every if not re.match(r"\[[xy]mm", c)]
                # (The stack's pointer and the memory's stay what they are.)
                keep = [c for c in every if not re.fullmatch(r"[re]?(sp|bp|bx)|[sb]pl|b[lh]|[xy]mm1[34]", c)]
                lists.append(keep or every)
                wide.append(bits)
            for number in range(few):
                chosen = [rng.choice(l) for l in lists]
                places = [i for i, l in enumerate(lists) if any("[" in c for c in l)]
                if places and number >= 4:
                    # (Every kind of memory in turn.)
                    kinds = [c for c in lists[places[0]] if "[" in c]
                    chosen[places[0]] = kinds[number % len(kinds)]
                if number == 1:
                    # The same register at each place it can stand.
                    first = next((c for c in chosen if "[" not in c and c[0].isalpha()), None)
                    chosen = [first if first in l else c for c, l in zip(chosen, lists)]
                if row.name in ("div", "idiv") and re.fullmatch(r"[re]?[ad]x|[ad][lh]", chosen[0]):
                    chosen[0] = REGISTERS[width][1]
                text = (rng.choice(names) + " " + ", ".join(chosen)).strip()
                made.append(text)
                if "rep" in row.more or "repe" in row.more:
                    made.append("rep " + text)
                if "repe" in row.more:
                    made.append("repne " + text)
                if "lock" in row.more and "[" in (text if row.name == "xchg" else text.split(", ")[0]):
                    made.append("lock " + text)
    return list(dict.fromkeys(made))


def run(driver, lines):
    """What DRIVER says of each line; an instruction may end the program."""
    said = []
    while len(said) < len(lines):
        made = subprocess.run([driver], input="run\n" + "\n".join(lines[len(said):]) + "\n", capture_output=True, text=True)
        if made.returncode == 2 and not made.stdout:
            return []
        said += made.stdout.split("\n")[:-1][:len(lines) - len(said)]
        if len(said) < len(lines):
            said.append(f"ended the program ({made.returncode})")
    return said


def main():
    driver, verbose = sys.argv[1], "-v" in sys.argv
    wanted = [a for a in sys.argv[2:] if a != "-v"]
    have = set(re.search(r"^flags\s*:(.*)$", open("/proc/cpuinfo").read(), re.M).group(1).split())
    rows = [Row(line) for line in subprocess.run([driver], input="forms\n", capture_output=True, text=True, check=True).stdout.splitlines()]
    rng = random.Random(4711)
    lines, owners, left = [], [], {}
    for number, row in enumerate(rows):
        if wanted and row.name not in wanted:
            continue
        why = reason(row, have)
        if why:
            left.setdefault(why, []).append(row)
            continue
        for text in texts(row, rng, 12):
            lines.append(text)
            owners.append(number)
    failures, said, ran, missed = 0, {}, set(), {}
    # In two halves side by side, and answers in the order of the lines.
    half = len(lines) // 2
    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        answers = sum(pool.map(lambda some: run(driver, some), [lines[:half], lines[half:]]), [])
    if not answers:
        print("processor.py: no memory that instructions may run in: nothing was checked")
        return 2
    for text, owner, answer in zip(lines, owners, answers, strict=True):
        # (The generator writes numbers that do not fit, too.)
        if answer.startswith("not assembled: "):
            missed.setdefault(owner, []).append(f"{text}: {answer}")
            continue
        ran.add(owner)
        if answer:
            failures += 1
            said.setdefault(owner, []).append(f"{text}: {answer.strip()}")
    for owner in set(owners) - ran - set(said):
        failures += 1
        said[owner] = missed.get(owner, ["nothing ran"])
    for owner, answers in list(said.items())[:400 if verbose else 40]:
        print(rows[owner].line)
        for answer in answers[:6 if verbose else 2]:
            print("    " + answer)
    for why, some in left.items():
        names = {row.name if all(r in some for r in rows if r.name == row.name) else f"{row.name} {row.operands}" for row in some}
        print(f"not run, {why}: {', '.join(sorted(names))}")
    print(f"{len(ran)} of {len(rows)} forms run in {len(lines) - sum(map(len, missed.values()))} instructions, {len(said)} forms do otherwise than the tables say")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
