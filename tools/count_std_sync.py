#!/usr/bin/env python3
"""What Smart Threads step 19 (S2) changes in std's existing sources, counted
from the code graph: what is migrated and what is not.

Two counts, both made from `mlx-out/bin/mlx-codemap json` (every symbol and
every use of the repository) and the sources' own lines:

  globals   std's module-level `var`s (std/src and std/bootstrap), classified
            as docs/internals/threads/SMART-RUNTIME.md 5.1 and Appendix A do:
            C never written, I never assigned but its address leaves as an
            integer, L a lock word, A written with atomics, O a once flag,
            K a cache, M other written state, and S for one that is
            declared `@shared(T)`: its own module synchronizes it, and
            says so. What the step looks at is L, A, O and K outside the
            compiler's import closure; those left there are not
            synchronized (a plain once flag, a cache without a lock, state
            of the one thread that draws), or hold an address (an
            Allocator), which a `@shared` place cannot.
  waits     std's functions that wait, by the kind each declares
            (SMART-INTERFACE.md 6): `bounded`, `sibling` and `raw` are
            std.sync's and std.thread's own; `kernel` is every function
            that calls one of the kernel's waiting calls directly, and
            declares it (`blocking(kernel)`) unless it is in the closure.
            One that does not is listed as unmarked, and the exit status
            is 1.

The closure is the compiler's on both systems: a module's brixOS side
(`x.brixos.mlx`) and what that imports are in it when the module is.

The classes are made by rule, as the plan's own scripts made them, and a
rule reads names: a class is a candidate list for the person who migrates,
not a verdict. The lists are printed with --list.

  tools/count_std_sync.py [globals|waits] [--list] [--graph FILE]
"""
import collections
import json
import os
import re
import subprocess
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

# The calls that wait in the kernel, by the file that wraps them. A name
# that the graph does not have is reported, not counted.
KERNEL_WAITS = {
    "std/bootstrap/os/brix.mlx": [
        "wait", "read", "write", "receive", "send", "socketReceive", "socketSend",
        "socketAccept", "socketConnect", "sleep", "processWait",
    ],
    "std/bootstrap/os/linux.mlx": ["read", "write", "sleepMilliseconds", "fsync"],
    "std/bootstrap/os/linux/event.mlx": ["poll", "pollRestarting", "epollWait", "ioUringEnter", "waitReady", "waitEvents"],
    "std/bootstrap/os/linux/socket.mlx": [
        "connect", "accept", "accept4", "send", "sendTo", "sendMessage", "receive",
        "receiveFrom", "receiveMessage", "receiveWithDescriptors", "sendWithDescriptors",
    ],
    "std/bootstrap/os/linux/process.mlx": ["waitProcess"],
}

# What std.sync and std.thread declare themselves (SMART-INTERFACE 6).
DECLARED = {
    "raw": [("std/bootstrap/os/wait.mlx", "wait"), ("std/bootstrap/os/wait.brixos.mlx", "wait"),
            ("std/src/sync/word.mlx", "wait"), ("std/src/sync.mlx", "wait"), ("std/src/sync/park.mlx", "park")],
    "bounded": [("std/src/sync/word.mlx", "lockWord"), ("std/src/sync.mlx", "lockWord"), ("std/src/sync.mlx", "lock"),
                ("std/src/sync.mlx", "callFn"), ("std/src/sync/mutex.mlx", "lock"), ("std/src/sync/rwlock.mlx", "read", "ReadGuard("),
                ("std/src/sync/rwlock.mlx", "write"), ("std/src/sync/lazy.mlx", "getFn"), ("std/src/sync/lazy.mlx", "tryGetFn"),
                ("std/src/sync.mlx", "lazyTryGetFn")],
    "sibling": [("std/src/sync/channel.mlx", "send"), ("std/src/sync/channel.mlx", "receive"), ("std/src/sync/channel.mlx", "next"),
                ("std/src/sync/signal.mlx", "wait"), ("std/src/sync/signal.mlx", "acquire"), ("std/src/thread.mlx", "join"),
                ("std/src/thread.mlx", "joinUntil")],
}


def load(path):
    if path is None:
        text = subprocess.run([os.path.join(ROOT, "mlx-out/bin/mlx-codemap"), "-C", ROOT, "json"],
                              capture_output=True, text=True, check=True).stdout
        return json.loads(text)
    with open(path) as handle:
        return json.load(handle)


class Graph:
    def __init__(self, data):
        self.files = data["files"]
        self.symbols = data["symbols"]   # kind, name, file, line, column, parent
        self.uses = data["uses"]         # symbol, file, line, column, kind, the function it is in
        self.lines = {}

    def line(self, file_index, number):
        if file_index not in self.lines:
            try:
                with open(os.path.join(ROOT, self.files[file_index]), errors="replace") as handle:
                    self.lines[file_index] = handle.read().split("\n")
            except OSError:
                self.lines[file_index] = []
        lines = self.lines[file_index]
        return lines[number - 1] if 0 < number <= len(lines) else ""

    def closure(self, root):
        edges = collections.defaultdict(set)
        for symbol, file_index, _, _, kind, _ in self.uses:
            if kind == "import" and self.symbols[symbol][0] == "file":
                edges[file_index].add(self.symbols[symbol][2])
        # (The side of a module that brixOS builds instead of it.)
        places = {path: index for index, path in enumerate(self.files)}
        for path, index in places.items():
            other = places.get(path[:-len(".mlx")] + ".brixos.mlx") if path.endswith(".mlx") else None
            if other is not None:
                edges[index].add(other)
        start = self.files.index(root)
        seen, todo = set(), [start]
        while todo:
            at = todo.pop()
            if at in seen:
                continue
            seen.add(at)
            todo.extend(edges[at])
        return seen


def in_std(path):
    return path.startswith("std/src/") or path.startswith("std/bootstrap/")


ONCE = re.compile(r"(Ready|Done|Loaded|Installed)$|^(loaded|installed|primed|located|known|ready|done)$")
CACHE = re.compile(r"cache|kept", re.IGNORECASE)
LOCK = re.compile(r"(lock|guard)$", re.IGNORECASE)


def globals_report(graph, closure, listing):
    wanted = {}
    for index, (kind, name, file_index, line, _, parent) in enumerate(graph.symbols):
        if kind == "var" and parent >= 0 and graph.symbols[parent][0] == "file" and in_std(graph.files[file_index]):
            wanted[index] = {"writes": 0, "integer": False, "atomic": False, "lock": False}
    for symbol, file_index, line, column, kind, _ in graph.uses:
        facts = wanted.get(symbol)
        if facts is None or kind == "declaration":
            continue
        if kind == "write":
            facts["writes"] += 1
            continue
        text = graph.line(file_index, line)
        before = text[:column - 1]
        if not re.search(r"&(\w+\.)*$", before):
            continue
        if re.search(r"@intFromPtr\(\s*&(\w+\.)*$", before):
            facts["integer"] = True
        if re.search(r"@(atomicStore|atomicRmw|cmpxchgStrong|cmpxchgWeak)\(\s*\w+\s*,\s*&(\w+\.)*$", before):
            facts["atomic"] = True
        if re.search(r"[lL]ockWord\(\s*&(\w+\.)*$", before):
            facts["lock"] = True
    classes = collections.defaultdict(list)
    for index, facts in wanted.items():
        _, name, file_index, _, _, _ = graph.symbols[index]
        if "@shared(" in graph.line(file_index, graph.symbols[index][3]).split("=")[0]:
            letter = "S"
        elif facts["lock"] or LOCK.search(name):
            letter = "L"
        elif facts["atomic"]:
            letter = "A"
        elif facts["writes"] == 0:
            letter = "I" if facts["integer"] else "C"
        elif ONCE.search(name):
            letter = "O"
        elif CACHE.search(name):
            letter = "K"
        else:
            letter = "M"
        classes[letter].append((graph.files[file_index], name, file_index in closure))
    total = sum(len(entries) for entries in classes.values())
    files = len({path for entries in classes.values() for path, _, _ in entries})
    print(f"std's module-level vars: {total} in {files} files")
    for letter in "CILAOKMS":
        entries = classes[letter]
        inside = sum(1 for _, _, closed in entries if closed)
        print(f"  {letter} {len(entries):4d}   in the compiler's closure {inside:3d}, outside it {len(entries) - inside:4d}")
    shared = [(path, name, letter) for letter in "LAOK" for path, name, closed in classes[letter] if not closed]
    by_file = collections.defaultdict(list)
    for path, name, letter in shared:
        by_file[path].append(f"{letter} {name}")
    redeclared = classes["S"]
    print(f"declared @shared(T): {len(redeclared)} vars in {len({path for path, _, _ in redeclared})} files")
    print(f"L, A, O and K outside the closure that are not: {len(shared)} vars in {len(by_file)} files")
    if listing:
        for path in sorted(by_file):
            print(f"  {path}: {'; '.join(sorted(by_file[path]))}")


def find(graph, path, name):
    try:
        file_index = graph.files.index(path)
    except ValueError:
        return []
    return [index for index, symbol in enumerate(graph.symbols)
            if symbol[0] == "function" and symbol[1] == name and symbol[2] == file_index]


# The lines of `path` that define a function `name` of a kind (the methods of a
# generic type are not symbols of the graph, so the source is read); with
# `having`, only those lines that have that text (a lock's `read`, not its
# guards').
def defined(kind, path, name, having=""):
    try:
        with open(os.path.join(ROOT, path), errors="replace") as handle:
            lines = handle.read().split("\n")
    except OSError:
        return []
    pattern = re.compile(r"^\s*(pub\s+)?(inline\s+|noinline\s+)?(unsafe\s+)?(blocking\(" + kind + r"\)\s+)fn\s+" + re.escape(name) + r"\(")
    return [number + 1 for number, line in enumerate(lines) if pattern.search(line) and having in line]


def waits_report(graph, closure, listing):
    print("std's functions that wait, by the kind each declares (SMART-INTERFACE 6):")
    for kind in ("raw", "bounded", "sibling"):
        found = [(entry[0], entry[1], line) for entry in DECLARED[kind] for line in defined(kind, *entry)]
        print(f"  {kind:8s} {len(found):3d} functions of std.sync, std.thread and the wait seam")
        if listing:
            for path, name, line in found:
                print(f"    {path}:{line}:{name}")
    primitives, missing = {}, []
    for path, names in KERNEL_WAITS.items():
        for name in names:
            found = find(graph, path, name)
            if not found:
                missing.append(f"{path}:{name}")
            for index in found:
                primitives[index] = f"{path}:{name}"
    callers = collections.defaultdict(set)
    for symbol, file_index, _, _, kind, inside in graph.uses:
        if kind != "call" or symbol not in primitives or inside < 0 or inside in primitives:
            continue
        path = graph.files[file_index]
        if not in_std(path) or path.startswith("std/bootstrap/os/wait"):
            continue
        if graph.symbols[inside][0] != "function":
            continue
        callers[inside].add(primitives[symbol])
    inside_closure = [index for index in callers if graph.symbols[index][2] in closure]
    outside = [index for index in callers if graph.symbols[index][2] not in closure]
    files = len({graph.symbols[index][2] for index in callers})
    marked = lambda index: "blocking(kernel) fn" in graph.line(graph.symbols[index][2], graph.symbols[index][3])
    unmarked = [index for index in outside if not marked(index)]
    print(f"  kernel   {len(callers):3d} functions in {files} files call one of the {len(primitives)} waiting calls of the kernel directly:")
    print(f"           {len(outside)} outside the compiler's closure, {len(outside) - len(unmarked)} of them marked, {len(inside_closure)} in it")
    if missing:
        print(f"  (not in the graph, not counted: {', '.join(missing)})")
    if listing:
        for index in sorted(callers, key=lambda at: (graph.files[graph.symbols[at][2]], graph.symbols[at][3])):
            _, name, file_index, line, _, _ = graph.symbols[index]
            mark = "closure" if file_index in closure else "marked " if marked(index) else "UNMARKED"
            print(f"    {mark} {graph.files[file_index]}:{line}:{name}  <- {', '.join(sorted(callers[index]))}")
    for index in unmarked:
        print(f"  unmarked: {graph.files[graph.symbols[index][2]]}:{graph.symbols[index][3]}:{graph.symbols[index][1]} calls {', '.join(sorted(callers[index]))}")
    return 1 if unmarked else 0


def main(arguments):
    listing = "--list" in arguments
    path = None
    if "--graph" in arguments:
        path = arguments[arguments.index("--graph") + 1]
    which = [argument for argument in arguments if argument in ("globals", "waits")] or ["globals", "waits"]
    graph = Graph(load(path))
    closure = graph.closure("compiler/selfhost/main.mlx")
    print(f"the compiler's import closure: {len(closure)} modules")
    if "globals" in which:
        globals_report(graph, closure, listing)
    return waits_report(graph, closure, listing) if "waits" in which else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
