#!/usr/bin/env python3
"""The frame chain of a page in Voyager, read from its time line.

    MLX_TRACE_COMPOSITOR=2 voyager URL 2> log
    tools/voyager_chain.py log [--from MS] [--frames 100] [--rows]

MLX_TRACE_COMPOSITOR=2 makes the port write every step of the chain from
the display's tick to the frame the window takes ("chain MS WHO WHAT",
MlxLayerTreeHost.cpp). This reads those lines and says, for the rendering
updates that asked for a frame (--frames of them, from the monotonic
clock's millisecond --from on):

  late     how long the update was due before it began (it waited for the
           compositor to take the one before, for its pace, or for the
           main thread)
  script   scripts, style and layout (Page::updateRendering)
  record   the layers recorded and flushed
  tiles    from the update's end until its tiles were painted
  queue    from then until the compositor began its frame (it was still
           painting the frame before)
  take     the compositor taking the update's layers and tiles
  paint    the frame composed, until it is handed to the window
  window   from then until the window took the frame (the main thread)
  period   from this update's beginning to the next one's
  shown    from the update's beginning until the window took its frame

and in sum: which thread worked how much of the time, how much of it both
the main thread and the compositor worked at once, and what the main
thread waited for. --rows writes every update's line (a Markdown table).
"""
import re
import sys


def read(path, start):
    events = []
    for line in open(path, errors='replace'):
        if not line.startswith('chain '):
            continue
        parts = line.rstrip('\n').split(' ', 3)
        if len(parts) < 4:
            continue
        try:
            at = float(parts[1])
        except ValueError:
            continue
        if at >= start:
            events.append((at, parts[2], parts[3]))
    return events


def updates(events):
    """Each update that asked for a frame, with the times of its steps."""
    found = []
    current = None
    waiting_tiles = None
    queued = []     # updates whose frame has not begun
    painting = None  # the update whose frame is being composed
    reading = []    # frames whose pixels come back from the GPU (or None: no update's)
    handed = []     # updates whose frame waits for the window
    early = False   # the frame being composed has been handed over before it ended
    due = None
    for at, who, what in events:
        if who == 'main' and what.startswith('update due'):
            if due is None:
                due = (at, 'compositor' if 'compositor' in what else 'pace')
        elif who == 'main' and what.startswith('update begins'):
            wanted = re.search(r'wanted (-?[\d.]+) ms ago', what)
            current = {'begin': at, 'late': float(wanted[1]) if wanted else 0.0, 'why': due[1] if due else 'main'}
            due = None
        elif who == 'main' and what.startswith('update: scripts') and current:
            current['script'] = at
        elif who == 'main' and what.startswith('update ends') and current:
            current['end'] = at
            tiles = re.search(r'(\d+) tiles being painted', what)
            current['tiles'] = int(tiles[1]) if tiles else 0
            if 'a frame asked for' in what:
                found.append(current)
                queued.append(current)
                if current['tiles']:
                    waiting_tiles = current
                else:
                    current['tiles_done'] = at
            current = None
        elif who == 'paint' and what.startswith("the update's tiles are painted") and waiting_tiles:
            waiting_tiles['tiles_done'] = at
            waiting_tiles = None
        elif who == 'compositor' and what.startswith('frame begins'):
            painting = None
            early = False
            if "an update's" in what and queued:
                painting = queued.pop(0)
                # (An update made before this one was taken with it.)
                while queued:
                    queued.pop(0)['merged'] = True
                painting['frame'] = at
                painting.setdefault('tiles_done', painting['end'])
        elif who == 'compositor' and what.startswith('frame: the layers') and painting:
            painting['taken'] = at
        elif who == 'compositor' and what.startswith('frame ends'):
            if painting:
                painting.setdefault('composed', at)
            if 'read back' in what and not early:
                reading.append(painting)
            painting = None
        elif who == 'compositor' and what.startswith(('frame: handed', 'frame: read back for nothing')):
            # (Its own, or, pixels that come back from the GPU, the oldest
            # one's, whether an update's or not.)
            early = not reading
            done = painting if early else reading.pop(0)
            if done:
                done['composed'] = at
                handed += [done] if 'handed' in what else []
        elif who == 'window' and what.startswith('takes the frame'):
            for update in handed:
                update['window'] = at
            handed = []
    return found


def busy(events):
    """The spans in which the main thread updated and the compositor composed."""
    main, compositor = [], []
    begun = None
    frame = None
    for at, who, what in events:
        if who == 'main' and what.startswith('update begins'):
            begun = at
        elif who == 'main' and what.startswith('update ends') and begun is not None:
            main.append((begun, at))
            begun = None
        elif who == 'compositor' and what.startswith('frame begins'):
            frame = at
        elif who == 'compositor' and what.startswith('frame ends') and frame is not None:
            compositor.append((frame, at))
            frame = None
    return main, compositor


def total(spans):
    return sum(b - a for a, b in spans)


def overlap(first, second):
    both = 0.0
    j = 0
    for a, b in first:
        while j < len(second) and second[j][1] <= a:
            j += 1
        k = j
        while k < len(second) and second[k][0] < b:
            both += max(0.0, min(b, second[k][1]) - max(a, second[k][0]))
            k += 1
    return both


def middle(values, part=0.5):
    values = sorted(values)
    return values[min(len(values) - 1, int(len(values) * part))] if values else 0.0


def main():
    arguments = sys.argv[1:]
    if not arguments or arguments[0].startswith('-'):
        sys.exit(__doc__)
    path = arguments.pop(0)
    start, count, rows = 0.0, 100, False
    while arguments:
        argument = arguments.pop(0)
        if argument == '--from':
            start = float(arguments.pop(0))
        elif argument == '--frames':
            count = int(arguments.pop(0))
        elif argument == '--rows':
            rows = True
        else:
            sys.exit(__doc__)
    events = read(path, start)
    found = [u for u in updates(events) if 'window' in u and 'taken' in u]
    found = found[:count + 1]
    if len(found) < 3:
        sys.exit('voyager_chain: fewer than three updates with a frame in %s' % path)
    columns = ['late', 'script', 'record', 'tiles', 'queue', 'take', 'paint', 'window', 'period', 'shown']
    table = []
    for update, following in zip(found, found[1:]):
        table.append({
            'at': update['begin'],
            'why': update['why'],
            'late': update['late'],
            'script': update.get('script', update['end']) - update['begin'],
            'record': update['end'] - update.get('script', update['end']),
            'tiles': update['tiles_done'] - update['end'],
            'queue': update['frame'] - update['tiles_done'],
            'take': update['taken'] - update['frame'],
            'paint': update['composed'] - update['taken'],
            'window': update['window'] - update['composed'],
            'period': following['begin'] - update['begin'],
            'shown': update['window'] - update['begin'],
        })
    first, last = table[0]['at'], found[len(table)]['begin']
    span = last - first
    inside = [e for e in events if first <= e[0] <= last]
    main_spans, compositor_spans = busy(inside)
    print('%d updates with a frame in %.0f ms: %.1f a second' % (len(table), span, len(table) * 1000 / span))
    print()
    if rows:
        print('| at ms | ' + ' | '.join(columns) + ' | late for |')
        print('|---|' + '---|' * (len(columns) + 1))
        for row in table:
            print('| %.1f | ' % (row['at'] - first) + ' | '.join('%.1f' % row[c] for c in columns) + ' | %s |' % (row['why'] if row['late'] >= 1 else ''))
        print()
    print('| ms | ' + ' | '.join(columns) + ' |')
    print('|---|' + '---|' * len(columns))
    for label, part in (('half of them under', 0.5), ('19 of 20 under', 0.95)):
        print('| %s | ' % label + ' | '.join('%.1f' % middle([row[c] for row in table], part) for c in columns) + ' |')
    print('| mean | ' + ' | '.join('%.1f' % (sum(row[c] for row in table) / len(table)) for c in columns) + ' |')
    print()
    both = overlap(main_spans, compositor_spans)
    print('the main thread updates %.0f %% of the time, the compositor composes %.0f %%, both at once %.0f %%, neither %.0f %%' % (
        total(main_spans) * 100 / span, total(compositor_spans) * 100 / span, both * 100 / span,
        (span - total(main_spans) - total(compositor_spans) + both) * 100 / span))
    late = {}
    for row in table:
        if row['late'] >= 1:
            late[row['why']] = late.get(row['why'], 0) + row['late']
    names = {'compositor': 'for the compositor to take the update before', 'pace': 'for its pace', 'main': 'for the main thread (or the tick)'}
    for why, waited in sorted(late.items(), key=lambda x: -x[1]):
        print('updates began late by %.0f ms in all (%.0f %% of the time) waiting %s' % (waited, waited * 100 / span, names[why]))


if __name__ == '__main__':
    main()
