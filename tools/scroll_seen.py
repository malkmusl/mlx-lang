#!/usr/bin/env python3
"""How a page scrolled as it was seen: from the test host's records.

    tools/scroll_seen.py TIMES ROWS [--top 40] [--from N] [--to N]
                                    [--pixels N] [--rows]

TIMES and ROWS are the files of tools/wayland-test-host's script lines
`times FILE` and `rows FILE`: when each of the window's pictures came,
when each wheel motion was sent, and a few hashes of every row of each
picture. From the rows this finds how far each picture is scrolled
against the one before (the distance after which most of the two is the
same), so that the page itself has to say nothing. It writes, for the
time from the first wheel motion (--from: the N-th) to the last (--to)
and half a second more:

  shown    the pictures a second that differ from the one before, and
           those of them that are scrolled further; the time from one to
           the next (half of them, 95 of 100, the longest)
  latency  for each wheel motion, the time from when it was sent until a
           picture came that is scrolled at least as far as all the
           motions up to it ask (the same three); each motion asks for
           --pixels, or for its part of the whole way
  bare     with the script line `bare RRGGBB`: the share of a picture of
           that colour

--rows writes a line for every picture. A picture that nothing in it says
how far it is scrolled (all one colour) counts as not scrolled further.
Needs numpy.
"""
import sys

import numpy

TOP = 40


def read_times(path):
    pictures, steps = [], []
    for line in open(path):
        parts = line.split()
        if len(parts) == 3 and parts[1] == 'step':
            steps.append(int(parts[0]))
        elif len(parts) >= 2:
            pictures.append((int(parts[0]), parts[1], int(parts[2]) / 100 if len(parts) > 2 else None))
    return pictures, steps


def read_rows(path):
    data = open(path, 'rb').read()
    at, records = 0, []
    while at + 12 <= len(data):
        time = int.from_bytes(data[at:at + 8], 'little')
        height = int.from_bytes(data[at + 8:at + 12], 'little')
        end = at + 12 + height * 32
        if end > len(data):
            break
        records.append((time, numpy.frombuffer(data, '<u4', height * 8, at + 12).reshape(height, 8)))
        at = end
    return records


def once(column):
    """The hashes found once in COLUMN, and in which row."""
    values, first, count = numpy.unique(column, return_index=True, return_counts=True)
    single = count == 1
    return values[single], first[single]


def moved(before, after):
    """How many rows AFTER is scrolled down against BEFORE."""
    if before.shape != after.shape:
        return 0
    votes = []
    for part in range(8):
        a, a_rows = once(before[TOP:, part])
        b, b_rows = once(after[TOP:, part])
        common, in_a, in_b = numpy.intersect1d(a, b, assume_unique=True, return_indices=True)
        if len(common):
            votes.append(a_rows[in_a].astype(int) - b_rows[in_b].astype(int))
    if not votes:
        return 0
    # Of the distances some rows speak for, the one after which the most of
    # the two pictures is the same.
    values, count = numpy.unique(numpy.concatenate(votes), return_counts=True)
    best, most = 0, (before[TOP:] == after[TOP:]).mean()
    for by in values[numpy.argsort(count)[::-1][:24]]:
        by = int(by)
        if by == 0 or abs(by) > (len(before) - TOP) * 3 // 4:
            continue
        a = before[TOP + max(by, 0):len(before) + min(by, 0)]
        b = after[TOP + max(-by, 0):len(after) - max(by, 0)]
        # (A page whose sides stand still, or a bar over it, is scrolled
        # all the same: a little less is enough against standing still.)
        same = (a == b).mean()
        if same > most * (1.02 if best else 0.98) or best and same > most:
            best, most = by, same
    return best


def three(values):
    values = sorted(values)
    if not values:
        return 'none'
    n = len(values)
    return '%.0f / %.0f / %.0f ms' % (values[n >> 1], values[min(n - 1, int(n * .95))], values[-1])


def main():
    global TOP
    arguments = sys.argv[1:]
    options = {'--top': 40, '--from': 1, '--to': 0, '--pixels': 0}
    every = '--rows' in arguments
    if every:
        arguments.remove('--rows')
    for name in list(options):
        if name in arguments:
            at = arguments.index(name)
            options[name] = int(arguments[at + 1])
            del arguments[at:at + 2]
    if len(arguments) != 2:
        sys.exit(__doc__)
    TOP = options['--top']
    pictures, steps = read_times(arguments[0])
    records = read_rows(arguments[1])
    if options['--to']:
        steps = steps[:options['--to']]
    steps = steps[options['--from'] - 1:]
    if not steps:
        sys.exit('no wheel motions')
    begin, end = steps[0], steps[-1] + 500
    # (A record of ROWS is a line of TIMES, in their order.)
    n = min(len(pictures), len(records))
    pictures, records = pictures[-n:], records[-n:]
    position, last, seen, bare = 0, None, [], []
    for (time, look, share), (_, rows) in zip(pictures, records):
        if time < begin:
            last = (look, rows)
            continue
        if time > end:
            break
        by = moved(last[1], rows) if last and look != last[0] else 0
        # (The page's end gives way to nothing: motions past it move nothing.)
        position += by
        seen.append((time, position, by, last is None or look != last[0]))
        if share is not None:
            bare.append(share)
        if every:
            print('%8d ms  at %6d  by %5d%s' % (time - begin, position, by, '' if seen[-1][3] else '  the same'))
        last = (look, rows)
    span = (steps[-1] - begin) / 1000 or 1
    inside = [s for s in seen if s[0] <= steps[-1]]
    new = [s[0] for s in inside if s[3]]
    further = [s[0] for s in inside if s[2]]
    gaps = [b - a for a, b in zip(further, further[1:])]
    print('shown    %.1f a second (%.1f scrolled further, %.1f commits) in %.1f s; from one scrolled to the next %s' % (len(new) / span, len(further) / span, len(inside) / span, span, three(gaps)))
    each = options['--pixels'] or position / len(steps)
    late, missing = [], 0
    at = 0
    for k, sent in enumerate(steps, 1):
        while at < len(seen) and (abs(seen[at][1]) + 0.5 < abs(each) * k or seen[at][0] < sent):
            at += 1
        if at < len(seen):
            late.append(seen[at][0] - sent)
        else:
            missing += 1
    print('latency  %s (%d motions, %.1f pixels a motion scrolled%s)' % (three(late), len(steps), position / len(steps), ', %d never seen' % missing if missing else ''))
    if bare:
        print('bare     %.1f %% of a picture, at most %.1f %%' % (sum(bare) / len(bare), max(bare)))


main()
