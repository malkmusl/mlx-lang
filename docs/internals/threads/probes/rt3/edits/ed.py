# Helpers for the round-3 edits of SMART-RUNTIME.md and SMART-INTERFACE.md.
import sys
BASE = '/tmp/smart-threads-scratch/brix/'

class Doc:
    def __init__(self, name):
        self.path = BASE + name
        self.s = open(self.path).read()
    def rep(self, old, new):
        n = self.s.count(old)
        if n != 1:
            raise SystemExit('rep: %d occurrences of: %r' % (n, old[:90]))
        self.s = self.s.replace(old, new)
    def block(self, start, end, new):
        # Replaces from the start of `start` up to (not including) `end`.
        if self.s.count(start) != 1:
            raise SystemExit('block: %d occurrences of start: %r' % (self.s.count(start), start[:90]))
        a = self.s.index(start)
        b = self.s.find(end, a + len(start))
        if b < 0:
            raise SystemExit('block: end not found after start: %r' % end[:90])
        self.s = self.s[:a] + new + self.s[b:]
    def save(self):
        open(self.path, 'w').write(self.s)
