# Classify every module-level var of std (std/src, std/bootstrap) from the
# code graph (mlx-codemap json): written anywhere (assignment, compound
# assignment, field/index store, address taken other than @intFromPtr)?
import json, re, sys, collections
root = sys.argv[2]
d = json.load(open(sys.argv[1]))
F, S, U = d['files'], d['symbols'], d['uses']
nfiles = len(F)
lines_cache = {}
def line(fi, ln):
    if fi not in lines_cache:
        try: lines_cache[fi] = open(root + '/' + F[fi], encoding='utf-8', errors='replace').read().split('\n')
        except Exception: lines_cache[fi] = []
    L = lines_cache[fi]
    return L[ln-1] if 0 < ln <= len(L) else ''
gl = {}
for i, s in enumerate(S):
    if s[0] == 'var' and s[5] == s[2] and (F[s[2]].startswith('std/src/') or F[s[2]].startswith('std/bootstrap/')):
        gl[i] = s
uses = collections.defaultdict(list)
for u in U:
    if u[0] in gl: uses[u[0]].append(u)
ASSIGN = re.compile(r'^\s*(\.[A-Za-z_][A-Za-z0-9_]*|\[[^\]]*\])*\s*(=(?!=)|\+=|-=|\*=|/=|%=|<<=|>>=|&=|\|=|\^=)')
out = []
for i, s in gl.items():
    name = s[1]
    writes, addr, atomic = [], [], False
    for u in uses[i]:
        if u[4] == 'declaration': continue
        text = line(u[1], u[2])
        col = u[3] - 1
        if '@atomic' in text or '@cmpxchg' in text: atomic = True
        where = '%s:%d' % (F[u[1]], u[2])
        if u[4] == 'write': writes.append(where); continue
        # the name at col; what follows it
        after = text[col + len(name):] if text[col:col+len(name)] == name else ''
        if after and ASSIGN.match(after): writes.append(where); continue
        before = text[:col]
        b = re.sub(r'[A-Za-z_][A-Za-z0-9_]*\.$', '', before)  # module prefix
        bs = b.rstrip()
        if bs.endswith('&') and not bs.endswith('&&'):
            if re.search(r'@ptrCast\(\s*(\[\*\]|\*)const [^,]*,\s*&$', bs): continue
            addr.append(where + ' | ' + text.strip()[:140])
    out.append((F[s[2]], s[3], name, writes, addr, atomic))
out.sort()
json.dump(out, open(sys.argv[3], 'w'))
print('module vars', len(out), 'files', len(set(o[0] for o in out)))
print('never written (no write, no & taken):', sum(1 for o in out if not o[3] and not o[4]))
print('address taken only:', sum(1 for o in out if not o[3] and o[4]))
print('written:', sum(1 for o in out if o[3]))
