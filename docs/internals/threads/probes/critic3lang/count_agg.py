import os, re, sys
roots = ["std", "projects", "tools", "compiler"]
skip = ("projects/webkit", ".claude")
decl = re.compile(r'^(pub )?const (\w+) = (struct|packed struct|@noncopy\(struct\)|@nocopy\(struct\)) \{')
field = re.compile(r'^\s+(pub )?\w+: .*(std\.ArrayList\(|ArrayList\(|HashMap\(|HashSet\()')
types = []   # (file, name, hasContainerField, hasDeinit, noncopy)
for root in roots:
    for d, _, fs in os.walk(root):
        if any(s in d for s in skip): continue
        for f in fs:
            if not f.endswith(".mlx"): continue
            p = os.path.join(d, f)
            try: lines = open(p, encoding="utf-8", errors="replace").read().split("\n")
            except: continue
            i = 0
            while i < len(lines):
                m = decl.match(lines[i])
                if m:
                    name = m.group(2); nc = "noncopy" in m.group(3) or "nocopy" in m.group(3)
                    depth = 0; hasF = False; hasD = False; j = i
                    while j < len(lines):
                        l = lines[j]
                        if depth == 1 and field.match(l) and "[*]" not in l and ": *" not in l and ": ?*" not in l: hasF = True
                        if depth == 1 and re.match(r'^\s+(pub )?fn deinit\(', l): hasD = True
                        depth += l.count("{") - l.count("}")
                        if depth <= 0 and j > i: break
                        j += 1
                    types.append((p, name, hasF, hasD, nc))
                    i = j
                i += 1
agg = [t for t in types if t[2] and not t[4]]
nc = [t for t in types if t[4]]
print("struct declarations scanned:", len(types))
print("explicit @noncopy structs:", len(nc), " with deinit:", len([t for t in nc if t[3]]))
print("plain structs that hold a std container by value AND declare deinit (automatic drop today):", len(agg))
print("plain structs that hold a container by value, no deinit:", len([t for t in types if t[2] and not t[3] and not t[4]]))
from collections import Counter
c = Counter(t[0].split("/")[0] + "/" + t[0].split("/")[1] for t in agg)
for k, v in c.most_common(10): print("  ", v, k)
names = set(t[1] for t in agg)
open("docs/internals/threads/probes/critic3lang/agg_types.txt","w").write("\n".join(sorted(t[0]+":"+t[1] for t in agg)))
