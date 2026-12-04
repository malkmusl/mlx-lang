#!/usr/bin/env bash
# The kernel reads a program's memory once for each value it acts on
# (SMART-RUNTIME.md 1.7, fetch once; SMART-THREADS.md, step 5): another
# thread of the program may change its memory while a call runs, so a
# count, an address, a handle, a record or a path the kernel checks and
# then uses is read once into a local or a copy in the kernel, and the
# kernel goes on with the copy. Bytes it only moves are payload. Held by
# the code graph (tools/codemap, built from the tree as
# tools/check_brix_passes.sh builds it):
#
#  (a) every place the kernel prepares the program's memory (mlx-codemap
#      refs of Process.prepare, Process.prepareRead, Process.prepareString
#      and Process.fetchString: its file, its function and the call) is in
#      tools/brix_fetch.audit with its verdict (once: each value read
#      once; payload; room: written, not read back; safe: why), as many
#      times as the tree has it, and the audit has no place the tree has
#      not;
#  (b) in the call layers (kernel/linux, kernel/native, trap.mlx,
#      events.mlx, process.mlx) the program's memory is read and written
#      through bytes.mlx's User: Bytes.pointer (mlx-codemap refs) only of
#      a kernel address (layout.Memory.virtual(...), @intFromPtr(...)) or
#      at a place the audit lists as "kernel"; @ptrFromInt, @ptrCast of
#      other than an address taken (&) and @bitCast to a pointer only at
#      a place the audit lists as "kernel" (builtins, which the graph does
#      not index: these are found in the files' text);
#  (c) no function there reads one place twice. A read is a
#      User.read8/16/32/64 or a User.once of an address, or a User.fetch
#      of one (its second argument; the graph's calls of each), keyed by
#      the address's text: its spaces gone, a const local that holds an
#      address put in its place, "+0" dropped. A read helper is a
#      function of the call layers whose reads' addresses name its own
#      parameters, or one the audit lists as "reader"; a call of it is a
#      read, in the caller, of each such address with the caller's
#      arguments put in for the parameters, and a function that passes
#      its own parameter on so is a helper too (to a fixpoint, so a path
#      read three calls down is a read in the call that has it). Two
#      reads of one address in a function fail, unless the audit lists
#      them as "twice" (with how many and why). In a function the audit
#      lists as "dispatch" (a call's number picks one branch), reads in
#      two of its `if NUMBER ...` branches are of two calls and are not
#      counted together, and the function passes no read on;
#  (d) no value is read out of a User.payload or a User.room (payload is
#      moved, room written): not with Bytes.read8/16/32/64 of one or of a
#      local holding one, not by indexing one or such a local (a store
#      `X[k] = v` writes); and a User.once copy kept in a local is read
#      once at each place (Bytes.readN(X, OFFSET) once an OFFSET);
#  (e) each User read (not a helper's call) lies in a range a
#      Process.prepare or prepareRead of its function made before it in
#      the text (the same base name; with a number for the offset and the
#      length, the read's bytes within them), or the address is the
#      function's parameter and each caller prepared its argument before
#      the call so; in a dispatch, the prepare in the read's branch or in
#      none. The audit lists any other as "unprepared" with why.
#
# What these do not see, held by the audit and by review: two texts of one
# address that the rules above do not make one (a var that holds it, an
# order of terms); one read in a loop that runs twice over one place;
# branches outside a dispatch of which a call runs one (the audit's
# "twice" says so); a helper whose read address is not its parameter's
# text or a const local of it (unless listed as "reader"); a prepare that
# is before a read in the text but not on every path to it, and offsets
# or lengths that are not numbers; and a function outside the call
# layers handed the program's memory (tools/brix_fetch.audit lists each
# as "handed", with what it does with it).
#
#   tools/check_brix_fetch.sh [COMPILER]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
audit=tools/brix_fetch.audit
kernel=projects/brix/kernel

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; exit 1; }
ok() { echo "ok   $1"; }
# A reader that stops early, its pipe read to the end (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

[[ -f "$audit" ]] || fail "no $audit"
"$compiler" --quiet tools/codemap/main.mlx -o "$work/mlx-codemap" || fail "tools/codemap does not build with $compiler"
codemap() { "$work/mlx-codemap" -C "$repo_root" "$@"; }
layers="$kernel/linux/ $kernel/native/ $kernel/trap.mlx $kernel/events.mlx $kernel/process.mlx"
in_layers() { local f; for f in $layers; do [[ $1 == "$f"* ]] && return 0; done; return 1; }
# The refs (on stdin) in the call layers' files.
to_layers() { grep -E "^$kernel/(linux/|native/|trap\.mlx:|events\.mlx:|process\.mlx:)"; }

# A ref's call as "file <TAB> function <TAB> call text" (the call from the
# name the graph points at to its closing parenthesis; the function the
# one whose outline line is the last before it).
calls() {
    local refs=$1 file line column text
    while IFS=: read -r file line column _; do
        [[ $file == projects/* ]] || continue
        if [[ ! -f "$work/outline.${file//\//_}" ]]; then
            codemap outline "$file" | awk '$2 == "function" { print $1, $3 }' > "$work/outline.${file//\//_}"
        fi
        awk -v line="$line" -v column="$column" -v file="$file" '
            FILENAME == ARGV[1] { if ($1 + 0 <= line + 0) holder = $2; next }
            FNR == line {
                rest = substr($0, column); depth = 0; text = ""
                for (k = 1; k <= length(rest); k++) {
                    c = substr(rest, k, 1); text = text c
                    if (c == "(") depth++
                    else if (c == ")") { depth--; if (depth == 0) break }
                }
                print file "\t" holder "\t" text
            }' "$work/outline.${file//\//_}" "$file"
    done < <(grep ': call:' "$refs")
}

# (a) The audit and the tree's places.
: > "$work/sites"
for symbol in Process.prepare Process.prepareRead Process.prepareString Process.fetchString; do
    codemap refs "$kernel/process.mlx:$symbol" > "$work/refs"
    grep -q ': call:' "$work/refs" || fail "mlx-codemap found no call of $symbol"
    calls "$work/refs" >> "$work/sites"
done
sort "$work/sites" > "$work/sites.sorted"
awk -F '\t' '!/^#/ && NF >= 4 && $1 ~ /^projects\// { print $1 "\t" $2 "\t" $3 }' "$audit" | sort > "$work/audited"
awk -F '\t' '!/^#/ && NF >= 4 && $1 ~ /^projects\// && $4 !~ /^(once|payload|room|safe): ./ { print }' "$audit" > "$work/unjudged"
[[ ! -s "$work/unjudged" ]] || fail "$audit: a place without a verdict (once:, payload:, room: or safe: and why): $(head -n 1 "$work/unjudged")"
missing=$(comm -23 "$work/sites.sorted" "$work/audited" | to_end head -n 1)
[[ -z $missing ]] || fail "a place the kernel prepares the program's memory that $audit does not judge: $missing"
stale=$(comm -13 "$work/sites.sorted" "$work/audited" | to_end head -n 1)
[[ -z $stale ]] || fail "$audit judges a place the tree does not have (any more): $stale"
ok "the $(wc -l < "$work/sites.sorted") places the kernel prepares the program's memory (Process.prepare, prepareRead, prepareString, fetchString) each have their verdict in $audit"

# (b) Raw pointers in the call layers.
codemap refs "$kernel/bytes.mlx:Bytes.pointer" > "$work/refs"
grep -q ': call:' "$work/refs" || fail "mlx-codemap found no call of Bytes.pointer"
to_layers < "$work/refs" > "$work/refs.layers" || true
calls "$work/refs.layers" > "$work/pointers.all"
: > "$work/pointers"
while IFS=$'\t' read -r file holder text; do
    in_layers "$file" || continue
    case "$text" in
        "pointer(layout.Memory.virtual("*|"pointer(@intFromPtr("*) continue ;;
    esac
    awk -F '\t' -v f="$file" -v h="$holder" -v t="Bytes.$text" '$1 == "kernel" && $2 == f && $3 == h && index($4, t) == 1 { found = 1 } END { exit found ? 0 : 1 }' "$audit" \
        || echo "$file ($holder): Bytes.$text" >> "$work/pointers"
done < "$work/pointers.all"
[[ ! -s "$work/pointers" ]] || fail "the call layers make a pointer into memory other than through User, the kernel's own or a place $audit lists as kernel: $(head -n 1 "$work/pointers")"
for file in $(find $layers -name '*.mlx' | sort); do
    [[ -f "$work/outline.${file//\//_}" ]] || codemap outline "$file" | awk '$2 == "function" { print $1, $3 }' > "$work/outline.${file//\//_}"
    awk -v file="$file" '
        FILENAME == ARGV[1] { start[++n] = $1; name[n] = $2; next }
        index($0, "@ptrFromInt(") {
            holder = ""
            for (k = 1; k <= n; k++) if (start[k] <= FNR) holder = name[k]
            text = substr($0, index($0, "@ptrFromInt("))
            print file "\t" holder "\t" text
        }' "$work/outline.${file//\//_}" "$file"
done > "$work/casts"
: > "$work/casts.left"
while IFS=$'\t' read -r file holder text; do
    awk -F '\t' -v f="$file" -v h="$holder" -v t="$text" '$1 == "kernel" && $2 == f && $3 == h && index(t, $4) == 1 { found = 1 } END { exit found ? 0 : 1 }' "$audit" \
        || echo "$file ($holder): $text" >> "$work/casts.left"
done < "$work/casts"
[[ ! -s "$work/casts.left" ]] || fail "the call layers cast an address to a pointer at a place $audit does not list as kernel: $(head -n 1 "$work/casts.left")"
ok "the call layers reach the program's memory through User only (Bytes.pointer and @ptrFromInt of the kernel's own memory: $(grep -c '^kernel' "$audit") places listed)"

# (c) to (e), and (b)'s casts: one read of a place in a function, no
# value out of a payload or room, each read in a prepared range (the
# graph's dump: one look for all).
codemap json > "$work/graph.json"
python3 - "$work/graph.json" "$audit" > "$work/reads.out" <<'EOF' || { cat "$work/reads.out" >&2; exit 1; }
import json, re, sys
from collections import defaultdict

graph = json.load(open(sys.argv[1]))
root, files, S, U = graph["root"], graph["files"], graph["symbols"], graph["uses"]
audit = [line.rstrip("\n").split("\t") for line in open(sys.argv[2]) if not line.startswith("#") and line.strip()]
K = "projects/brix/kernel/"
LAYERS = (K + "linux/", K + "native/", K + "trap.mlx", K + "events.mlx", K + "process.mlx")
def in_layers(f): return any(f.startswith(x) for x in LAYERS)
def fail(what):
    print("FAIL " + what)
    sys.exit(1)

text = {}
def lines(f):
    if f not in text: text[f] = open(root + "/" + f).read().split("\n")
    return text[f]

def blank(t):
    """The text with comments and strings as spaces (its length kept)."""
    out = []; k = 0; n = len(t)
    while k < n:
        if t.startswith("//", k):
            e = t.find("\n", k); e = n if e < 0 else e
            out.append(" " * (e - k)); k = e
        elif t[k] == '"':
            e = k + 1
            while e < n and t[e] not in '"\n': e += 2 if t[e] == "\\" else 1
            closed = e < n and t[e] == '"'
            out.append('"' + " " * (e - k - 1) + ('"' if closed else "")); k = e + 1 if closed else e
        else: out.append(t[k]); k += 1
    return "".join(out)

def scan(f, line, col):
    """The call from the name at line:col: its text and where it ends."""
    ls = lines(f); out = ""; depth = 0; l, c = line - 1, col - 1
    while l < len(ls):
        while c < len(ls[l]):
            ch = ls[l][c]; out += ch
            if ch == "(": depth += 1
            elif ch == ")":
                depth -= 1
                if depth == 0: return out, (l + 1, c + 1)
            c += 1
        out += " "; l += 1; c = 0
    return out, (line, col)

def arguments(t):
    k = t.find("("); depth = 0; piece = ""; out = []
    for ch in t[k + 1:]:
        if ch in "([{": depth += 1
        if ch in ")]}":
            if depth == 0: break
            depth -= 1
        if ch == "," and depth == 0: out.append(piece); piece = ""; continue
        if ch not in " \t": piece += ch
    out.append(piece)
    return out

params = defaultdict(list)
for k, sym in enumerate(S):
    if sym[0] == "parameter": params[sym[5]].append((sym[3], sym[4], sym[1]))
for k in params: params[k] = [n for _, _, n in sorted(params[k])]
by_name = {}
for k, sym in enumerate(S):
    if sym[0] == "function": by_name.setdefault((files[sym[2]], sym[1]), []).append(k)
def function(f, name):
    """A function by its file and name (Owner.name or name)."""
    owner, _, bare = name.rpartition(".")
    found = [k for k in by_name.get((f, bare), []) if not owner or S[S[k][5]][1] == owner]
    if len(found) != 1: fail("tools/codemap finds %d functions %s in %s" % (len(found), name, f))
    return found[0]
def name_of(fn): return ("%s.%s" % (S[S[fn][5]][1], S[fn][1])) if S[S[fn][5]][0] == "struct" else S[fn][1]

starts = defaultdict(list)
for sym in S:
    if sym[0] == "function": starts[files[sym[2]]].append(sym[3])
for f in starts: starts[f].sort()
def body(fn):
    f = files[S[fn][2]]; first = S[fn][3]
    later = [l for l in starts[f] if l > first]
    return first, (later[0] - 1 if later else len(lines(f)))

def method_call(f, line, col, callee):
    """Whether the call leaves the callee's self implicit (x.name(...))."""
    ps = params[callee]
    if not ps or ps[0] != "self": return False
    m = re.search(r"([A-Za-z_]\w*)\.$", lines(f)[line - 1][:col - 1])
    return not (m and m.group(1) == S[S[callee][5]][1])
def args_of(f, line, col, callee):
    a = arguments(scan(f, line, col)[0])
    return (["self"] + a) if method_call(f, line, col, callee) else a

calls_of = defaultdict(list)  # callee -> [(file, line, col, caller)]
for u in U:
    if u[4] == "call" and u[5] >= 0 and in_layers(files[u[1]]):
        calls_of[u[0]].append((files[u[1]], u[2], u[3], u[5]))

# The audit's dispatches, readers, twice and unprepared lines.
dispatch = {}
for row in audit:
    if row[0] == "dispatch":
        if len(row) < 5 or not row[4]: fail("an audit dispatch line wants FILE FUNCTION PARAMETER WHY: %s" % "\t".join(row))
        fn = function(row[1], row[2])
        if row[3] not in params[fn]: fail("%s's %s has no parameter %s (audit dispatch)" % (row[1], row[2], row[3]))
        dispatch[fn] = row[3]
blocks = {}
def branches(fn):
    """The `if PARAMETER <compare> ...` blocks of a dispatch: (from, to)."""
    f = files[S[fn][2]]; first, last = body(fn)
    t = blank("\n".join(lines(f)[first - 1:last]))
    at = []; line = first; col = 1
    for ch in t:
        at.append((line, col))
        line, col = (line + 1, 1) if ch == "\n" else (line, col + 1)
    out = []
    for m in re.finditer(r"\bif\b", t):
        k = m.end(); depth = 0
        while k < len(t):
            if t[k] in "([": depth += 1
            elif t[k] in ")]": depth -= 1
            elif t[k] == "{" and depth == 0: break
            k += 1
        if k >= len(t) or not re.search(r"\b%s\s*(==|>=|<=|>|<)" % dispatch[fn], t[m.end():k]): continue
        start = k; depth = 0
        while k < len(t):
            if t[k] == "{": depth += 1
            elif t[k] == "}":
                depth -= 1
                if depth == 0: break
            k += 1
        out.append((at[start], at[min(k, len(t) - 1)]))
    return out
def branch(fn, place):
    if fn not in dispatch: return None
    if fn not in blocks: blocks[fn] = branches(fn)
    inner = None
    for b in blocks[fn]:
        if b[0] <= place <= b[1] and (inner is None or b[0] > inner[0]): inner = b
    return inner

PATH = re.compile(r"[A-Za-z_]\w*(?:\.\*?\.?[A-Za-z_]\w*)*")
NAME = re.compile(r"(?<![\w.@])[A-Za-z_]\w*(?:\.\*?\.?[A-Za-z_]\w*)*")
aliases = {}
def alias(fn):
    """The function's const locals: name -> value (one line each)."""
    if fn not in aliases:
        f = files[S[fn][2]]; first, last = body(fn); out = {}
        for t in lines(f)[first - 1:last]:
            m = re.match(r"\s*const\s+(\w+)\s*(?::[^=]+)?=\s*(.+?)\s*$", blank(t))
            if m and m.group(1) not in out: out[m.group(1)] = m.group(2).replace(" ", "")
        aliases[fn] = out
    return aliases[fn]
def norm(fn, key):
    """The address as one text: const locals put in their place, "+0" and
    parentheses round a name gone."""
    for _ in range(4):
        hit = [False]
        def put(m):
            name = m.group(0)
            if name in alias(fn) and name not in params[fn]:
                hit[0] = True; value = alias(fn)[name]
                return value if PATH.fullmatch(value) else "(" + value + ")"
            return name
        key = NAME.sub(put, key)
        if not hit[0]: break
    key = re.sub(r"\+0$", "", key)
    while key.startswith("(") and key.endswith(")") and PATH.fullmatch(key[1:-1]): key = key[1:-1]
    return key
def template(fn, key):
    """The address with the function's parameters as places; None when it
    names none (or the function is a dispatch)."""
    if fn in dispatch: return None
    ps = params[fn]; hit = [False]
    def put(m):
        if m.group(0) in ps and m.group(0) != "self":
            hit[0] = True
            return "\x01%d\x01" % ps.index(m.group(0))
        return m.group(0)
    t = re.sub(r"(?<![\w.@])[A-Za-z_]\w*", put, key)
    return t if hit[0] else None
def fill(t, args):
    if any(int(i) >= len(args) for i in re.findall("\x01(\\d+)\x01", t)): return None
    return re.sub("\x01(\\d+)\x01", lambda m: args[int(m.group(1))], t)

bytes_ = K + "bytes.mlx"
readers = {function(bytes_, "User." + n): (n, 1) for n in ("read8", "read16", "read32", "read64", "once")}
readers[function(bytes_, "User.fetch")] = ("fetch", 2)
WIDTH = {"read8": 1, "read16": 2, "read32": 4, "read64": 8}
direct = []  # (file, fn, line, col, key, reader)
for r, (name, position) in readers.items():
    for f, line, col, fn in calls_of[r]:
        a = arguments(scan(f, line, col)[0])
        direct.append((f, fn, line, col, norm(fn, a[position - 1]), name))
if not direct: fail("mlx-codemap found no User.read8/16/32/64, once or fetch in the call layers")

# The helpers, to a fixpoint.
T = defaultdict(set)
for f, fn, line, col, key, name in direct:
    t = template(fn, key)
    if t: T[fn].add(t)
for row in audit:
    if row[0] == "reader":
        if len(row) < 5 or not row[4]: fail("an audit reader line wants FILE FUNCTION PARAMETER WHY: %s" % "\t".join(row))
        fn = function(row[1], row[2])
        if row[3] not in params[fn]: fail("%s's %s has no parameter %s (audit reader)" % (row[1], row[2], row[3]))
        T[fn].add("\x01%d\x01" % params[fn].index(row[3]))
changed = True
while changed:
    changed = False
    for h in list(T):
        for f, line, col, g in calls_of[h]:
            a = args_of(f, line, col, h)
            for t in list(T[h]):
                key = fill(t, a)
                tg = template(g, norm(g, key)) if key is not None else None
                if tg and tg not in T[g]: T[g].add(tg); changed = True

reads = [(f, fn, (line, col), key, "User." + name) for f, fn, line, col, key, name in direct]
helper_calls = 0
for h in T:
    for f, line, col, g in calls_of[h]:
        a = args_of(f, line, col, h); helper_calls += 1
        for key in sorted(set(norm(g, k) for k in (fill(t, a) for t in T[h]) if k is not None)):
            reads.append((f, g, (line, col), key, name_of(h)))

# (c) Two reads of one address in a function (in a dispatch, in one branch).
twice = {(row[1], row[2], row[3]): row for row in audit if row[0] == "twice"}
left = []; used = set()
places = defaultdict(list)
for f, fn, at, key, via in reads: places[(f, fn, key)].append((at, via))
for (f, fn, key), found in sorted(places.items(), key=lambda x: (x[0][0], S[x[0][1]][1], x[0][2])):
    if len(found) < 2: continue
    groups = defaultdict(int); loose = 0
    for at, via in found:
        b = branch(fn, at)
        if b is None: loose += 1
        else: groups[b] += 1
    most = max(list(groups.values()) + [0]) + loose
    if most < 2: continue
    row = twice.get((f, S[fn][1], key))
    if row and len(row) >= 6 and row[4] == str(most) and row[5]: used.add((f, S[fn][1], key)); continue
    left.append("%s (%s): %s, %d reads (%s)" % (f, S[fn][1], key, most, ", ".join("%s at %d" % (via, at[0]) for at, via in sorted(found))))
if left: fail("a function of the call layers reads one place of the program's memory twice (User.read, once or fetch of the same address, or a read helper's read of it; read it once into a local): " + "; ".join(left[:20]))
stale = [k for k in twice if k not in used]
if stale: fail("tools/brix_fetch.audit lists as twice what the tree does not read twice (any more): %s %s %s" % stale[0])

# (d) A value read out of a payload or a room.
views = []
layer_files = sorted(set(files[sym[2]] for sym in S if sym[0] == "function" and in_layers(files[sym[2]])))
def where(f, first, t, k): return "%s:%d" % (f, first + t.count("\n", 0, k))
def closing(t, k, o, c):
    depth = 0
    while k < len(t):
        if t[k] == o: depth += 1
        elif t[k] == c:
            depth -= 1
            if depth == 0: return k
        k += 1
    return len(t) - 1
def stored(t, k):
    """Whether the index that closes at k is a store's place (X[i] = v)."""
    after = t[k + 1:k + 4].lstrip()
    return after.startswith("=") and not after.startswith("==")
for f in layer_files:
    for fn in [k for k in range(len(S)) if S[k][0] == "function" and files[S[k][2]] == f]:
        first, last = body(fn)
        t = blank("\n".join(lines(f)[first - 1:last]))
        held = set(m.group(1) for m in re.finditer(r"\b(?:const|var)\s+(\w+)\s*(?::[^=\n]+)?=\s*User\.(?:payload|room)\(", t))
        for x in held:
            for m in re.finditer(r"(?<![\w.])%s\s*\[" % re.escape(x), t):
                if not stored(t, closing(t, m.end() - 1, "[", "]")): views.append("%s (%s): %s[...] read" % (where(f, first, t, m.start()), S[fn][1], x))
            for m in re.finditer(r"Bytes\.read(?:8|16|32|64)\(\s*%s\s*[,)]" % re.escape(x), t):
                views.append("%s (%s): %s" % (where(f, first, t, m.start()), S[fn][1], m.group(0)))
        for m in re.finditer(r"User\.(?:payload|room)\(", t):
            k = closing(t, m.end() - 1, "(", ")")
            mm = re.match(r"\s*\[", t[k + 1:])
            if mm and not stored(t, closing(t, k + mm.end(), "[", "]")): views.append("%s (%s): %s...)[...] read" % (where(f, first, t, m.start()), S[fn][1], m.group(0)))
        for m in re.finditer(r"Bytes\.read(?:8|16|32|64)\(\s*User\.(?:payload|room)\(", t):
            views.append("%s (%s): %s" % (where(f, first, t, m.start()), S[fn][1], m.group(0)))
        copies = set(m.group(1) for m in re.finditer(r"\b(?:const|var)\s+(\w+)\s*(?::[^=\n]+)?=\s*User\.once\(", t))
        for x in copies:
            seen = defaultdict(int)
            for m in re.finditer(r"Bytes\.read(8|16|32|64)\(\s*%s\s*,([^)]*)\)" % re.escape(x), t):
                seen[(m.group(1), m.group(2).replace(" ", ""))] += 1
            for (w, at), n in sorted(seen.items()):
                if n > 1: views.append("%s (%s): Bytes.read%s(%s, %s) %d times, a User.once copy's place read twice" % (f, S[fn][1], w, x, at, n))
if views: fail("the call layers read a value out of a User.payload or User.room (payload is moved and room written, not read as a value; read it once with User.read or User.once), or a User.once copy's place twice: " + views[0])

# (e) Each User read in a prepared range.
PREPARE = [function(K + "process.mlx", "Process." + n) for n in ("prepare", "prepareRead", "prepareString")]
def split(fn, key):
    """The address's base (its leading name) and offset (a number, or None)."""
    m = PATH.match(key.lstrip("("))
    if not m: return key, None
    base = m.group(0); rest = key.lstrip("(")[len(base):]
    if rest == "": return base, 0
    if re.fullmatch(r"\+\d+", rest): return base, int(rest[1:])
    return base, None
prepares = defaultdict(list)  # fn -> [(place, base, offset, length)]
for pr in PREPARE:
    for f, line, col, fn in calls_of[pr]:
        a = args_of(f, line, col, pr)
        base, offset = split(fn, norm(fn, a[1]))
        prepares[fn].append(((line, col), base, offset, a[2] if len(a) > 2 else "1"))
def prepared(fn, at, base, offset, width, seen):
    here = branch(fn, at)
    for place, pbase, poffset, length in prepares[fn]:
        if place >= at or pbase != base: continue
        b = branch(fn, place)
        if b is not None and b != here: continue
        if not length.isdigit() or offset is None or poffset is None: return True
        if poffset <= offset and offset + width <= poffset + int(length): return True
    if base in params[fn] and fn not in seen and calls_of[fn]:
        index = params[fn].index(base)
        for f, l, c, g in calls_of[fn]:
            a = args_of(f, l, c, fn)
            if index >= len(a): return False
            gbase, goffset = split(g, norm(g, a[index]))
            o = None if offset is None or goffset is None else offset + goffset
            if not prepared(g, scan(f, l, c)[1], gbase, o, width, seen | {fn}): return False
        return True
    return False
excused = {(row[1], row[2], row[3]) for row in audit if row[0] == "unprepared" and len(row) >= 5 and row[4]}
bare = []
for f, fn, line, col, key, name in direct:
    if (f, S[fn][1], key) in excused: continue
    base, offset = split(fn, key)
    if not prepared(fn, (line, col), base, offset, WIDTH.get(name, 1), frozenset()):
        bare.append("%s:%d (%s): User.%s of %s" % (f, line, S[fn][1], name, key))
if bare: fail("a read of the program's memory in no range a Process.prepare or prepareRead made before it (in its function, or for a parameter in each caller; prepare it first, or the audit's unprepared says why): " + bare[0])

# (b) Casts of an address to a pointer.
kernel = [row for row in audit if row[0] == "kernel"]
casts = []
for f in layer_files:
    t = blank("\n".join(lines(f)))
    found = [m.start() for m in re.finditer(r"@ptrCast\(", t) if re.match(r"@ptrCast\(\s*[^,]+,\s*[^&\s]", t[m.start():])]
    found += [m.start() for m in re.finditer(r"@bitCast\(\s*(?:\??\*|\[\*\])", t)]
    for k in found:
        line = t.count("\n", 0, k) + 1
        holder = ""
        for sym in S:
            if sym[0] == "function" and files[sym[2]] == f and sym[3] <= line and (not holder or sym[3] >= holder[1]): holder = (sym[1], sym[3])
        cast = lines(f)[line - 1][k - t.rfind("\n", 0, k) - 1:]
        if not any(row[1] == f and row[2] == (holder[0] if holder else "") and cast.startswith(row[3]) for row in kernel):
            casts.append("%s:%d (%s): %s" % (f, line, holder[0] if holder else "", cast.strip()))
if casts: fail("the call layers cast an address to a pointer (@ptrCast of other than &, @bitCast to a pointer) at a place tools/brix_fetch.audit does not list as kernel: " + casts[0])

print("ok   no function of the call layers reads one place of the program's memory twice (%d reads through User, %d calls of %d functions that read, to their callers' callers; %d dispatches by branch; %d addresses read more than once listed with why), and none reads a value out of a payload or a room, or a User.once copy's place twice" % (len(direct), helper_calls, len(T), len(dispatch), len(used)))
print("ok   each of the %d reads through User lies in a range a Process.prepare or prepareRead made before it (in its function, or in each caller for a parameter; %d listed as unprepared with why), and no cast in the call layers makes the program's memory a pointer" % (len(direct), len(excused)))
EOF
cat "$work/reads.out"
echo PASS
