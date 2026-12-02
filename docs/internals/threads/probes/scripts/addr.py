import json, re, collections
d = json.load(open('codemap.json')); F, S = d['files'], d['symbols']
out = json.load(open('globals.json'))
fns = collections.defaultdict(list)
for s in S:
    if s[0] == 'function': fns[s[1].split('.')[-1]].append(s)
src = {}
def L(path, n):
    if path not in src: src[path] = open('/home/user/mlx-lang/' + path, errors='replace').read().split('\n')
    return src[path][n-1]
def argindex(text, name):
    # find the call whose argument list holds &...name: callee and index
    pos = text.find('&'); 
    m = None
    for mm in re.finditer(r'([A-Za-z_][A-Za-z0-9_]*)\(', text):
        start = mm.end()
        depth = 1; i = start; args = 0; argstart = start
        while i < len(text) and depth:
            c = text[i]
            if c in '([': depth += 1
            elif c in ')]': depth -= 1
            elif c == ',' and depth == 1: args += 1
            if depth and re.match(r'&\s*([A-Za-z_][A-Za-z0-9_]*\.)?' + re.escape(name) + r'\b', text[i:]) and depth == 1:
                m = (mm.group(1), args)
            i += 1
    return m
res = collections.Counter(); unclear = []
for o in out:
    path, line, name, writes, addr, atomic = o
    if writes or not addr: continue
    ok = True
    for a in addr:
        where, text = a.split(' | ', 1)
        ci = argindex(text, name)
        if not ci: ok = False; unclear.append((path, name, a)); break
        callee, k = ci
        cands = fns.get(callee, [])
        consts = []
        for c in cands:
            decl = L(F[c[2]], c[3])
            m = re.search(r'\((.*)\)', decl)
            if not m: continue
            params = [p.strip() for p in re.split(r',(?![^\[\(]*[\]\)])', m.group(1))]
            if k < len(params): consts.append('const' in params[k].split(':', 1)[-1])
        if not consts or not all(consts): ok = False; unclear.append((path, name, a)); break
    res['const-only' if ok else 'mutable or unclear'] += 1
print(res)
for u in unclear: print(u)
