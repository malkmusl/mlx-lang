#!/usr/bin/env bash
# The scalar passes of the fast back end (compiler/selfhost/backend/fx/passes:
# clean, simplify, gvn, sccp, dse, ifconv, narrow, divide, thread, libcalls, loads, tails, stores, sink, limits), each on its own functions
# of tests/fx/scalar: NAME.fx holds, for every rule of the pass, a
# function where the rule acts and one where it must not; NAME.expected
# is what the pass (then dce and clean) makes of them. The verifier and
# the interpreter's comparison run after every pass, and the result is
# compared with the input once more as a whole. Then 2000 random
# functions go through the passes in four orders, checked the same way,
# and 1000 divisions by constants are compared with the exact quotient.
#
#   tools/check_fx_scalar.sh [MLX-FX]     (default: built here from tools/fx/main.mlx)
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (head, grep -q), and after it the pipe read to its end (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
work=$(mktemp -d /tmp/mlx-fx-scalar.XXXXXX)
trap 'rm -rf -- "${work:?}"' EXIT
fail() { echo "FAIL $1" >&2; exit 1; }
fx=${1:-}
if [[ -z "$fx" ]]; then
    fx="$work/mlx-fx"
    "${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}" --quiet tools/fx/main.mlx -o "$fx" || fail "tools/fx does not compile"
fi
tests=tests/fx/scalar
total=0
for name in clean simplify gvn sccp dse ifconv narrow divide thread libcalls loads tails stores sink limits; do
    [[ -f "$tests/$name.fx" ]] || continue
    "$fx" verify "$tests/$name.fx" > /dev/null || fail "$name.fx is not taken by the verifier"
    "$fx" pass "$name,dce,clean" "$tests/$name.fx" > "$work/$name.out" || fail "$name: $(tail -1 "$work/$name.out")"
    cmp -s "$tests/$name.expected" "$work/$name.out" || fail "$name makes otherwise: $(diff "$tests/$name.expected" "$work/$name.out" | to_end head -n 8)"
    "$fx" compare "$tests/$name.fx" "$work/$name.out" > "$work/$name.cmp" || fail "$name changes what a function does: $(grep different "$work/$name.cmp" | to_end head -n 3)"
    # Running the pass again on its own result finds nothing wrong either.
    "$fx" pass "$name,dce,clean" "$work/$name.out" > "$work/$name.twice" || fail "$name on its own result: $(tail -1 "$work/$name.twice")"
    total=$((total + $(grep -c '^func ' "$tests/$name.fx")))
done

# Random functions: an acyclic graph of blocks, in one case of three
# with a counted loop; integer operations (divisions and shifts by
# anything among them, in Mlx's functions checked ones), compares, selects, extensions, loads and stores
# of two local objects. Every pass runs under the verifier and the
# interpreter's comparison, in four orders.
cat > "$work/functions.py" <<'PY'
# gen.py SEED COUNT: COUNT random functions in the fx text form: an
# acyclic graph of blocks (or one counted loop), integer operations,
# compares, selects, extensions, loads and stores of a local object.
import random, sys
seed, count = int(sys.argv[1]), int(sys.argv[2])
R = random.Random(seed)
BIN = ["add", "sub", "mul", "and", "or", "xor", "shl", "shr", "sar"] * 3 + ["sdiv", "srem", "udiv", "urem"]
# Mlx's checked operations, unsigned and (.4) signed: a function that has
# them is Mlx's, where a trap nobody reads still traps, and most of its
# branches ask how two values stand.
CHECKED = ["addt", "addt.4", "subt", "subt.4", "mult", "mult.4"]
UN = ["neg", "not", "sext8", "sext16", "sext32", "zext8", "zext16", "zext32"]
PRED = ["eq", "ne", "lt", "le", "gt", "ge", "ult", "ule", "ugt", "uge"]
CONSTS = [0, 1, 2, 3, 4, 7, 8, 16, 31, 32, 63, 64, 255, 256, 65535, 0xffffffff, -1, -2, -8, 0x7fffffff, -0x80000000, 0x100000000, 1000003, 0x7fffffffffffffff, -0x8000000000000000]
def function(index):
    out = []
    mlx = R.random() < 0.4
    blocks = R.randint(1, 7 + (seed % 3) * 4)
    loop = R.random() < 0.3 and blocks >= 3
    nid = [0]
    def new():
        nid[0] += 1
        return "v%d" % (nid[0] - 1)
    succs = {}
    for b in range(blocks - 1):
        if R.random() < 0.6 and b + 2 < blocks:
            other = R.randint(b + 2, blocks - 1)
            succs[b] = [b + 1, other] if R.random() < 0.5 else [other, b + 1]
        else:
            succs[b] = [b + 1]
    succs[blocks - 1] = []
    # One counted loop: block `head` gets a back edge from `latch`.
    head = latch = None
    if loop:
        head = R.randint(1, blocks - 2)
        latch = R.randint(head, blocks - 2)
        if len(succs[latch]) == 1:
            succs[latch] = [succs[latch][0], head] if R.random() < 0.5 else [head, succs[latch][0]]
        else:
            loop = False
            head = latch = None
    preds = {b: [] for b in range(blocks)}
    for b in range(blocks):
        for k, t in enumerate(succs[b]):
            preds[t].append((b, k))
    # Dominators over the forward edges (the back edge's source is dominated by the head when it is inside).
    idom = {0: None}
    def chain(b):
        r = []
        while b is not None:
            r.append(b); b = idom[b]
        return r
    for b in range(1, blocks):
        fw = [p for p, _ in preds[b] if p < b]
        common = None
        for p in fw:
            c = chain(p)
            common = c if common is None else [x for x in common if x in c]
        idom[b] = max(common)
    if loop and head not in chain(latch):
        return None
    defs = {b: [] for b in range(blocks)}
    lines = {b: [] for b in range(blocks)}
    def avail(b):
        r = []
        for d in chain(b):
            r += defs[d]
        return r
    p0, p1 = new(), new()
    lines[0].append("  %s: i64 = param int 0" % p0)
    lines[0].append("  %s: i64 = param int 1" % p1)
    base0 = new()
    lines[0].append("  %s: i64 = oaddr o0 + 0" % base0)
    base1 = new()
    lines[0].append("  %s: i64 = oaddr o1 + 0" % base1)
    bases = [base0, base0, base1]
    defs[0] += [p0, p1]
    pending = []
    counter = None
    for b in range(blocks):
        if len(preds[b]) >= 2 or (loop and b == head):
            for _ in range(R.randint(1, 2)):
                v = new()
                pending.append((b, v))
                defs[b].append(v)
            if loop and b == head:
                counter = new()
                defs[b].append(counter)
        for _ in range(R.randint(0, 6)):
            a = avail(b)
            kind = R.random()
            v = new()
            if kind < 0.18:
                lines[b].append("  %s: i64 = const %d" % (v, R.choice(CONSTS)))
            elif kind < 0.55:
                op = R.choice(BIN + CHECKED * 5) if mlx else R.choice(BIN)
                if op in CHECKED and R.random() < 0.5:
                    one = v
                    v = new()
                    lines[b].append("  %s: i64 = const %d" % (one, R.choice([1, 1, 1, 0, 2, 8])))
                    lines[b].append("  %s: i64 = %s %s, %s" % (v, op, R.choice(a), one))
                    defs[b].append(one)
                else:
                    lines[b].append("  %s: i64 = %s %s, %s" % (v, op, R.choice(a), R.choice(a)))
            elif kind < 0.67:
                lines[b].append("  %s: i64 = %s %s" % (v, R.choice(UN), R.choice(a)))
            elif kind < 0.78:
                lines[b].append("  %s: i64 = icmp.%s %s, %s" % (v, R.choice(PRED), R.choice(a), R.choice(a)))
            elif kind < 0.83:
                lines[b].append("  %s: i64 = select %s, %s, %s" % (v, R.choice(a), R.choice(a), R.choice(a)))
            elif kind < 0.92:
                w = R.choice([1, 2, 4, 8])
                lines[b].append("  %s: i64 = load.%d%s %s + %d !w" % (v, w, R.choice(["", "s"]) if w < 8 else "", R.choice(bases), R.choice([0, 4, 8, 16])))
            else:
                w = R.choice([1, 2, 4, 8])
                lines[b].append("  store.%d %s + %d, %s !w" % (w, R.choice(bases), R.choice([0, 4, 8, 16]), R.choice(a)))
                nid[0] -= 1
                continue
            defs[b].append(v)
    # Terminators; the loop's latch counts down from 3.
    step = None
    for b in range(blocks):
        a = avail(b)
        if b == blocks - 1:
            lines[b].append("  ret %s" % R.choice(a))
        elif loop and b == latch:
            one, nxt, test = new(), new(), new()
            lines[b].append("  %s: i64 = const 1" % one)
            lines[b].append("  %s: i64 = sub %s, %s" % (nxt, counter, one))
            lines[b].append("  %s: i64 = icmp.%s %s, %s" % (test, "gt" if succs[b][0] == head else "le", nxt, one))
            lines[b].append("  brif %s, b%d, b%d" % (test, succs[b][0], succs[b][1]))
            step = nxt
            defs[b].append(nxt)
        elif len(succs[b]) == 1:
            lines[b].append("  br b%d" % succs[b][0])
        else:
            asked = R.choice(a)
            if mlx and R.random() < 0.7:
                asked = new()
                lines[b].append("  %s: i64 = icmp.%s %s, %s" % (asked, R.choice(PRED), R.choice(a), R.choice(a)))
            lines[b].append("  brif %s, b%d, b%d" % (asked, succs[b][0], succs[b][1]))
    three = None
    phis = {b: [] for b in range(blocks)}
    def edge(p, k):
        return "b%d" % p if k == 0 else "b%d.%d" % (p, k)
    for b, v in pending:
        args = []
        for p, k in preds[b]:
            args.append("[%s: %s]" % (edge(p, k), R.choice(avail(p))))
        phis[b].append("  %s: i64 = phi %s" % (v, " ".join(args)))
    if loop:
        three = new()
        lines[0].insert(4, "  %s: i64 = const 3" % three)
        args = []
        for p, k in preds[head]:
            args.append("[%s: %s]" % (edge(p, k), step if p == latch else three))
        phis[head].append("  %s: i64 = phi %s" % (counter, " ".join(args)))
    out.append("func @f%d %s (int, int) -> (int) {" % (index, "mlx" if mlx else "sysv"))
    out.append("  obj o0 24 align 8 words 0")
    out.append("  obj o1 24 align 8 words 0")
    for b in range(blocks):
        out.append("b%d:%s" % (b, " ; entry" if b == 0 else ""))
        out += phis[b]
        out += lines[b]
    out.append("}")
    return "\n".join(out)
made = 0
index = 0
while made < count:
    text = function(index)
    index += 1
    if text is None:
        continue
    print(text)
    made += 1
PY
random_count=0
for seed in 1 2 3 4 5 6 7 8; do
    python3 "$work/functions.py" "$seed" 250 > "$work/random.fx"
    case $((seed % 4)) in
        0) order=simplify,gvn,loads,sccp,thread,dse,ifconv,narrow,simplify,divide,gvn,sccp,dse,narrow,stores,tails,limits,sink ;;
        1) order=limits,sink,thread,tails,sccp,ifconv,sccp,gvn,simplify,narrow,loads,dse,ifconv,sccp ;;
        2) order=narrow,loads,gvn,dse,sink,thread,sccp,simplify,ifconv,simplify,sccp,limits,tails,gvn,sink ;;
        *) order=ifconv,limits,ifconv,limits,simplify,stores,tails,sccp,loads,thread,divide,narrow,sink,gvn,sccp,dse,simplify,sink ;;
    esac
    "$fx" pass "$order" "$work/random.fx" > "$work/random.out" || fail "random functions of seed $seed through $order: $(grep -m 3 -v '^  \|^func\|^b[0-9]*:\|^}' "$work/random.out")"
    random_count=$((random_count + 250))
done
for kind in same other; do
    for count in 60 5000; do
        python3 tools/fx/branch_chain.py "$count" "$kind" > "$work/chain.fx"
        timeout 60 "$fx" pass thread,clean "$work/chain.fx" > "$work/chain.out" || fail "a chain of $count branches ($kind) through thread: $(tail -c 300 "$work/chain.out")"
        [[ $count == 60 ]] || continue
        "$fx" compare "$work/chain.fx" "$work/chain.out" > "$work/chain.cmp" || fail "thread changes what a chain of branches ($kind) does: $(cat "$work/chain.cmp")"
        left=$(grep -c "  brif" "$work/chain.out")
        [[ $kind == same && $left -gt 2 ]] && fail "thread leaves $left branches of 60 on one condition"
        [[ $kind == other && $left != 60 ]] && fail "thread leaves $left branches of 60 on 60 conditions"
    done
done
mkdir -p "$work/divisions"
for seed in 1 2 3 4; do
    python3 tools/fx/random_divisions.py "$fx" 250 "$seed" "$work/divisions" > "$work/divisions.out" || fail "divisions by constants, seed $seed: $(tail -5 "$work/divisions.out")"
done
echo "ok   the scalar passes make of $total test functions what tests/fx/scalar expects, and keep what each one does; so for $random_count random functions; 1000 divisions by constants are multiplications and right on 300 dividends each"
