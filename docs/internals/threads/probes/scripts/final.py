import json, re, collections
exec(open('scripts/addr.py').read().split("res = collections.Counter()")[0])
def kinds(o):
    path, line, name, writes, addr, atomic = o
    mut, intaddr, constonly = [], [], []
    for a in addr:
        where, text = a.split(' | ', 1)
        if re.search(r'@intFromPtr\(\s*&\s*([A-Za-z_][A-Za-z0-9_]*\.)?' + re.escape(name) + r'\b', text):
            intaddr.append(where); continue
        ci = argindex(text, name); ok = False
        if ci:
            callee, k = ci
            consts = []
            for c in fns.get(callee, []):
                decl = L(F[c[2]], c[3]); m = re.search(r'\((.*)\)', decl)
                if not m: continue
                params = [p.strip() for p in re.split(r',(?![^\[\(]*[\]\)])', m.group(1))]
                if k < len(params): consts.append('const' in params[k].split(':', 1)[-1])
            ok = bool(consts) and all(consts)
        (constonly if ok else mut).append(where)
    return mut, intaddr, constonly
out = json.load(open('globals.json'))
cls = {}
for o in out:
    path, line, name, writes, addr, atomic = o
    mut, intaddr, constonly = kinds(o)
    n = name
    if not writes and not mut and not intaddr: c = 'C'
    elif not writes and not mut: c = 'I'
    elif atomic and re.search(r'(?i)lock|guard', n): c = 'L'
    elif re.search(r'(?i)lock$|guard$|Lock$|Guard$', n): c = 'L'
    elif atomic: c = 'A'
    elif re.search(r'(Ready|Done|Made|Set|Known|ready)$|^(loaded|installed|tried|known|located|primed)$', n): c = 'O'
    elif re.search(r'(?i)cache|kept', n): c = 'K'
    else: c = 'M'
    cls[(path, name)] = c
cnt = collections.Counter(cls.values()); print(cnt, sum(cnt.values()))
byfile = collections.defaultdict(lambda: collections.defaultdict(list))
for (p, n), c in cls.items(): byfile[p][c].append(n)
with open('appendix.txt', 'w') as f:
    for p in sorted(byfile):
        parts = ['%s %s' % (c, ' '.join(byfile[p][c])) for c in 'CIOLAKM' if byfile[p][c]]
        f.write('- `%s`: %s\n' % (p, '; '.join(parts)))
json.dump({'%s:%s' % k: v for k, v in cls.items()}, open('classes.json', 'w'))
