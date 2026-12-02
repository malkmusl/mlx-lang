import json, re, sys
out = json.load(open('globals.json'))
info = {(o[0], o[2]): o for o in out}
app = {}
for l in open('../SMART-RUNTIME.md'):
    m = re.match(r'- `([^`]+)`: (.*)', l)
    if not m or not m.group(1).startswith('std/'): continue
    path = m.group(1)
    for part in m.group(2).split(';'):
        part = part.strip()
        mm = re.match(r'([CMOLAK]) (.*)', part)
        if not mm: continue
        for n in mm.group(2).split():
            app[(path, n)] = mm.group(1)
print('appendix entries', len(app))
bad = []
for k, c in app.items():
    o = info.get(k)
    if o is None: print('missing', k); continue
    if c == 'C' and (o[3] or o[4]): bad.append((k, 'written' if o[3] else 'address taken', (o[3] or o[4])[:3]))
for b in bad: print(b)
print('C wrongly:', len(bad))
missing = [k for k in info if k not in app]
print('not in appendix', len(missing), missing[:10])
# C candidates by the graph
nw = [(o[0], o[2]) for o in out if not o[3] and not o[4]]
print('graph never-written', len(nw))
print('appendix C', sum(1 for c in app.values() if c == 'C'))
# appendix non-C that graph says never written
for k in nw:
    if app.get(k) != 'C': print('never written but', app.get(k), k)
