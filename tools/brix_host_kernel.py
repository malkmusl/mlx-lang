#!/usr/bin/env python3
"""A copy of the brixOS kernel's sources that runs on the host.

    tools/brix_host_kernel.py DEPFILE DIR

DEPFILE lists the kernel's sources (mlx4 --depfile of
projects/brix/kernel/main.mlx, paths from the repository's root). They are
copied to DIR under the same paths, and what touches the machine is put
out in the copy: the kernel's own operations by SYSCALL, the locks, the
interrupts to other processors, page tables, frames, the file tree's
descriptors. The scheduler, the thread table, the call layer and the trap
path (trap.mlx's handle and deliver) stay as they are, word for word, and
get entries a host program calls (the names that begin with "sim"):

- smp.simSet(id, count): the entries that follow are processor id's of
  count; smp.simPokes: a bit for each processor that was sent an
  interrupt;
- cpu.simNow: the clock (nanoseconds);
- process.simLow, process.simHigh: the memory every process has;
- trap.simEnter(frame), simSlice(frame), simLook(frame): an entry of the
  kernel from user mode, the end of a time slice, an idle processor's
  look; scheduler.simIdle: the processor found nothing to run.

tools/check_brix_waits.sh is its user. A place that is not in the sources
as it is written here ends the script with its name: the sources changed,
and the copy's text has to follow.
"""
import re
import sys
from pathlib import Path

KERNEL = "projects/brix/kernel/"


def stop(why):
    sys.exit(f"brix_host_kernel.py: {why}")


class Source:
    def __init__(self, root, path):
        self.path = path
        self.file = root / (KERNEL + path)
        self.text = self.file.read_text()

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.file.write_text(self.text)

    def put(self, old, new):
        if self.text.count(old) != 1:
            stop(f"{KERNEL}{self.path} has {self.text.count(old)} times: {old}")
        self.text = self.text.replace(old, new)

    def cut(self, start, end, new):
        """What lies from `start` up to `end` replaced."""
        if self.text.count(start) != 1 or self.text.count(end) != 1:
            stop(f"{KERNEL}{self.path} has not once each: {start} ... {end}")
        self.text = self.text[:self.text.index(start)] + new + self.text[self.text.index(end):]

    def body(self, head, new=""):
        """The body of the function whose line begins with `head`."""
        found = [m.start() for m in re.finditer(re.escape(head), self.text)]
        if len(found) != 1:
            stop(f"{KERNEL}{self.path} has {len(found)} times: {head}")
        first = self.text.index("{\n", found[0]) if "{" not in head else found[0] + head.index("{")
        depth = 0
        at = first
        while True:
            depth += {"{": 1, "}": -1}.get(self.text[at], 0)
            if depth == 0:
                break
            at += 1
        self.text = self.text[:first] + "{ " + new + " }" + self.text[at + 1:]

    def end(self, new):
        self.text += new


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    root = Path(sys.argv[2])
    for source in Path(sys.argv[1]).read_text().split():
        if source.startswith("/"):
            stop(f"{sys.argv[1]} has a path that is not the repository's: {source}")
        (root / source).parent.mkdir(parents=True, exist_ok=True)
        (root / source).write_bytes(Path(source).read_bytes())

    with Source(root, "cpu.mlx") as s:
        s.put('extern("syscall") fn op1(number: usize, a1: usize) -> isize {}', """pub var simCpu: usize = 0
pub var simNow: usize = 1000
fn op1(number: usize, a1: usize) -> isize {
    if number == layout.Op.CPU_ID { return @bitCast(isize, simCpu) }
    if number == layout.Op.INB { return 0x20 }
    return 0
}""")
        s.put('extern("syscall") fn op2(number: usize, a1: usize, a2: usize) -> isize {}', "fn op2(number: usize, a1: usize, a2: usize) -> isize { return 0 }")
        s.body("pub fn timestamp() -> usize {", "return simNow")
        s.body("pub fn perCpu(offset: usize) -> usize {", "return 0")
        s.body("pub fn get(offset: usize) -> usize {", "return 0")
    with Source(root, "clock.mlx") as s:
        s.body("pub fn monotonic(self: *const Self) -> usize {", "return cpu.simNow")
    with Source(root, "process.mlx") as s:
        s.body("pub fn prepare(self: *Self, address: usize, length: usize, write: bool) -> bool {", "return length == 0 || (address >= simLow && address <= simHigh && length <= simHigh - address)")
        s.body("pub fn prepareRead(self: *Self, address: usize, length: usize, written: usize) -> bool {", "return length == 0 || (address >= simLow && address <= simHigh && length <= simHigh - address)")
        s.body("pub fn unmapNow(self: *Self, address: usize, length: usize) -> void {")
        s.body("pub fn releaseMemory(self: *Self) -> void {")
        s.body("pub fn releaseNodes(self: *Self) -> void {")
        s.body("pub fn awaitLeft(self: *const Self) -> void {")
        s.end("\npub var simLow: usize = 0\npub var simHigh: usize = 0\n")
    with Source(root, "memory.mlx") as s:
        s.body("pub fn activate(self: Self, set: ?*processors.Mask) -> usize {", "return 0")
    with Source(root, "vfs.mlx") as s:
        s.body("pub fn retain(self: *Self, index: usize) -> void {")
        s.body("pub fn release(self: *Self, index: usize) -> void {")
    with Source(root, "files.mlx") as s:
        # (The kind of a descriptor's node: the file tree is not made.)
        s.body("fn holdsSound(d: *const Descriptor) -> bool {", "return false")
    with Source(root, "smp.mlx") as s:
        s.body("pub fn unlock() -> void {")
        s.body("pub fn lock(id: usize) -> void {")
        s.body("pub fn unlockToUser() -> void {")
        s.body("pub fn poke(id: usize) -> void {", "simPokes |= @intCast(usize, 1) << @intCast(u6, id)")
        s.body("pub fn wakeOne(me: usize) -> bool {", "return false")
        s.body("pub fn cover(id: usize, deadline: usize) -> void {")
        s.body("pub fn arenaMark() -> usize {", "return 0")
        s.body("pub fn arenaRelease(mark: usize) -> void {")
        s.body("fn get(offset: usize) -> u32 {", "return 0")
        s.body("fn put(offset: usize, value: u32) -> void {")
        s.end("""
pub var simPokes: usize = 0
pub fn simSet(id: usize, count: usize) -> void {
    current = id
    cpu.simCpu = id
    lockDepth = 1
    found.running = count
}
""")
    with Source(root, "scheduler.mlx") as s:
        s.put("const first = memory.allFrames().allocateContiguous((bytes + memory.Page.SIZE - 1) / memory.Page.SIZE)", """if bytes + 4096 > simRoom.length { return false }
        const first = (@intFromPtr(&simRoom) + 4095) & ~@intCast(usize, 4095)""")
        s.put("const base = layout.Memory.virtual(first)", "const base = first")
        s.put("                self.terminalSignals()\n", "")
        s.put("            self.terminalSignals()\n", "")
        # (switchFrom's idle loop: the processor would halt here.)
        s.cut("            if !next.2 && !next.3 && id == 0 {", "var table: Scheduler = undefined", """            simIdle = true
            return true
        }
        return false
    }
}

var simRoom: [1 << 23]u8 = undefined
pub var simIdle: bool = false

""")
    with Source(root, "trap.mlx") as s:
        s.put("    while frame.fromUser() {\n        const now = table.runningPair()", "    while frame.fromUser() {\n        if scheduler.simIdle { return }\n        const now = table.runningPair()")
        s.end("""
// (brix_trap without the lock, the timers and the devices.)
pub fn simEnter(frame: *Frame) -> void {
    scheduler.simIdle = false
    const notice = handle(frame)
    if notice != 0 { gaveWay(frame) }
    deliver(frame)
}

pub fn simSlice(frame: *Frame) -> void {
    scheduler.simIdle = false
    const table = scheduler.processes()
    const notice = @intCast(usize, table.runningThread().*.notice)
    next(frame, table.suspend(frame, wait.Wait.none(), 0))
    if notice != 0 && !scheduler.simIdle { gaveWay(frame) }
    deliver(frame)
}

pub fn simLook(frame: *Frame) -> void {
    scheduler.simIdle = false
    next(frame, scheduler.processes().switchTo(frame))
    deliver(frame)
}
""")


main()
