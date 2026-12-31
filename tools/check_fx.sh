#!/usr/bin/env bash
# The fast back end (compiler/selfhost/backend/fx, docs/internals/fast-backend.md):
#
#   - every module compiles with mlx4 and, where zig-out/bin/mlx0 is
#     there, with the first compiler of the bootstrap (selfcheck.mlx);
#   - the IR's text form is its own round trip, the verifier takes the
#     right functions and refuses each wrong one of tests/fx/verify with
#     its message;
#   - the interpreter computes what tests/fx/ops.expected says, and tells
#     a function from one that differs in one operation;
#   - mem2reg promotes the slots it may and leaves the others
#     (tests/fx/mem2reg.expected), checked by the interpreter after
#     every pass;
#   - the inliner puts a callee's body in place of its call and what
#     comes of it does what the same function written out by hand does
#     (tests/fx/inline.fx, inline.flat, inline.expected), and leaves the
#     calls that must stay;
#   - the parallel copy resolver orders 300 random sets of moves so that
#     doing them one after another gives what doing them at once gives;
#   - the C test programs (compiler/cc/tests), built at -O2 with
#     MLX_FX=1 and with the verifier and the interpreter's comparison
#     after every pass, print what they should; at least nine functions
#     in ten are taken; with MLX_FX=0 and without it the objects are the
#     same bytes;
#   - with --cpp the C++ test programs too (five minutes).
#
#   tools/check_fx.sh [--cpp]
set -euo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
work=$(mktemp -d /tmp/mlx-fx.XXXXXX)
trap 'rm -rf -- "${work:?}"' EXIT
fail() { echo "FAIL $1" >&2; exit 1; }
compiler=${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}
fx_dir=compiler/selfhost/backend/fx

"$compiler" --quiet "$fx_dir/selfcheck.mlx" -o "$work/selfcheck" || fail "the fast back end's modules do not compile"
if [[ -x zig-out/bin/mlx0 ]]; then
    zig-out/bin/mlx0 "$fx_dir/selfcheck.mlx" -o "$work/selfcheck0" > "$work/mlx0.log" 2>&1 || fail "mlx0 does not compile the fast back end: $(grep -v '^\[mlx0' "$work/mlx0.log" | head -5)"
    echo "ok   every module compiles with mlx4 and with mlx0"
else
    echo "ok   every module compiles with mlx4 (no zig-out/bin/mlx0 here)"
fi

./mlx build mlx-cc mlx-fx > "$work/build.log" 2>&1 || fail "mlx-cc or mlx-fx does not build: $(tail -5 "$work/build.log")"
fx=mlx-out/bin/mlx-fx
cc=mlx-out/bin/mlx-cc
tests=tests/fx

for file in "$tests"/*.fx "$tests"/*.flat; do
    "$fx" dump "$file" > "$work/dump.fx" || fail "$file is not read"
    cmp -s "$file" "$work/dump.fx" || fail "$file is not its own round trip: $(diff "$file" "$work/dump.fx" | head -6)"
    "$fx" verify "$file" > "$work/verify.out" || fail "$file: $(grep -v '^ok ' "$work/verify.out" | head -3)"
done
echo "ok   the text form is its own round trip and the verifier takes the functions of $(ls "$tests"/*.fx | wc -l) files"

refused=0
for file in "$tests"/verify/*.fx; do
    name=$(basename "$file" .fx)
    if "$fx" verify "$file" > "$work/verify.out" 2>&1; then fail "the verifier takes verify/$name.fx"; fi
    grep -qF "$(cat "$tests/verify/$name.error")" "$work/verify.out" || fail "verify/$name.fx is refused otherwise: $(head -2 "$work/verify.out")"
    refused=$((refused + 1))
done
echo "ok   $refused wrong functions are refused, each with its message"

"$fx" run "$tests/ops.fx" 7 -3 0x20000 > "$work/ops.out" || fail "the interpreter does not run ops.fx"
cmp -s "$tests/ops.expected" "$work/ops.out" || fail "the interpreter computes otherwise: $(diff "$tests/ops.expected" "$work/ops.out" | head -6)"
"$fx" compare "$tests/ops.fx" "$tests/ops.fx" > "$work/same.out" || fail "a function differs from itself: $(grep different "$work/same.out" | head -3)"
sed 's/v2: i64 = xor v0, v1/v2: i64 = or v0, v1/; s/v3: i64 = select v2, v0, v1/v3: i64 = select v2, v1, v0/; s/store.4 v2 + 8, v0 !w/store.4 v2 + 8, v1 !w/' "$tests/ops.fx" > "$work/changed.fx"
if "$fx" compare "$tests/ops.fx" "$work/changed.fx" > "$work/changed.out"; then fail "three changed functions pass for the same"; fi
[[ $(grep -c '^different ' "$work/changed.out") == 3 ]] && grep -q '^different xor ' "$work/changed.out" && grep -q '^different select ' "$work/changed.out" && grep -q '^different memory ' "$work/changed.out" || fail "the changed functions are not the ones found: $(grep '^different' "$work/changed.out" | tr '\n' ' ')"
echo "ok   the interpreter: $(wc -l < "$tests/ops.expected") functions as expected, each the same as itself, three changed ones found"

"$fx" pass mem2reg,dce,clean "$tests/mem2reg.fx" > "$work/mem2reg.out" || fail "mem2reg: $(tail -1 "$work/mem2reg.out")"
cmp -s "$tests/mem2reg.expected" "$work/mem2reg.out" || fail "mem2reg makes otherwise: $(diff "$tests/mem2reg.expected" "$work/mem2reg.out" | head -8)"
"$fx" compare "$tests/mem2reg.fx" "$work/mem2reg.out" > "$work/mem2reg.cmp" || fail "mem2reg changes what a function does: $(grep different "$work/mem2reg.cmp")"
"$fx" pass all "$tests/ops.fx" > "$work/all.fx" || fail "the passes on ops.fx: $(tail -1 "$work/all.fx")"
"$fx" compare "$tests/ops.fx" "$work/all.fx" > "$work/all.cmp" || fail "the passes change what a function does: $(grep different "$work/all.cmp")"
echo "ok   mem2reg promotes four functions' slots and leaves two (an address given away, a narrower read); the passes keep what every test function does"

"$fx" pass inline,clean,dce "$tests/inline.fx" > "$work/inline.out" || fail "inline: $(tail -1 "$work/inline.out")"
cmp -s "$tests/inline.expected" "$work/inline.out" || fail "inline makes otherwise: $(diff "$tests/inline.expected" "$work/inline.out" | head -8)"
"$fx" compare "$work/inline.out" "$tests/inline.flat" > "$work/inline.cmp" || fail "an inlined body does something else than the function written out by hand: $(grep different "$work/inline.cmp")"
[[ $(grep -c '^same ' "$work/inline.cmp") == 25 ]] || fail "inline: not every function is decided the same: $(grep -v '^same ' "$work/inline.cmp" | head -3)"
[[ $(grep -c 'call @' "$work/inline.out") == 11 ]] || fail "inline: $(grep -c 'call @' "$work/inline.out") calls are left, not the 11 that must stay"
echo "ok   inline: 13 callers take their callees' bodies (two returns, a loop, a local, two result words, a float, a body that never returns, a body with its own calls inlined), and leave the calls that must stay (recursion, noinline, too large, a cold site, other arguments)"

python3 - "$fx" <<'PY' || fail "the parallel copy resolver"
import random, subprocess, sys
fx = sys.argv[1]
random.seed(7)
def check(moves, scratch):
    text = ",".join("%d<%d" % m for m in moves)
    args = [fx, "pcopy", text] + ([str(scratch)] if scratch is not None else [])
    out = subprocess.run(args, capture_output=True, text=True, check=True).stdout.strip()
    places = {p: p for m in moves for p in m}
    if scratch is not None: places[scratch] = scratch
    want = dict(places)
    for to, frm in moves: want[to] = places[frm]
    for step in [s for s in out.split(",") if s]:
        if "<>" in step:
            a, b = map(int, step.split("<>")); places[a], places[b] = places[b], places[a]
        else:
            a, b = map(int, step.split("<")); places[a] = places[b]
    targets = [m[0] for m in moves]
    for to in targets:
        if places[to] != want[to]: sys.exit("pcopy %s (scratch %s) gives %s" % (text, scratch, out))
    if scratch is not None:
        for p in places:
            if p != scratch and p not in targets and places[p] != p: sys.exit("pcopy %s overwrites %d: %s" % (text, p, out))
for case in range(300):
    n = random.randint(1, 9)
    targets = random.sample(range(1, 12), n)
    moves = [(t, random.choice(range(1, 12))) for t in targets]
    check(moves, 20 if case % 2 == 0 else None)
check([(1, 2), (2, 1), (3, 1)], 9)
check([(1, 2), (2, 3), (3, 1), (5, 1)], None)
PY
echo "ok   the parallel copy resolver: 302 sets of moves, with a scratch place and by exchanges"

run_programs() { # DIRECTORY EXTENSION
    local directory=$1 extension=$2 count=0 name source flags files input status
    mkdir -p "$work/run"
    : > "$work/stats"
    for source in "$directory"/*."$extension"; do
        name=$(basename "$source" ".$extension")
        [[ $extension == c && ( $name == preprocess || $name == standards || $name == *2 ) ]] && continue
        files=("$source")
        [[ $extension == c && -f "$directory/${name}2.c" ]] && files+=("$directory/${name}2.c")
        flags=()
        [[ -f "$directory/$name.flags" ]] && read -r -a flags < "$directory/$name.flags"
        # (One program at a time, under one name: nothing piles up.)
        MLX_FX=1 MLX_FX_VERIFY=2 MLX_FX_SELFCHECK=2 MLX_FX_STATS=1 "$cc" -O2 "${flags[@]}" -I "$directory" -o "$work/program" "${files[@]}" 2> "$work/program.cc" || fail "$name does not compile with MLX_FX=1: $(grep -v '^fx: ' "$work/program.cc" | head -5)"
        grep '^fx: ' "$work/program.cc" >> "$work/stats" || true
        [[ -z $(grep -v '^fx: ' "$work/program.cc") ]] || fail "$name: the compiler said: $(grep -v '^fx: ' "$work/program.cc" | head -5)"
        input=/dev/null
        [[ -f "$directory/$name.stdin" ]] && input="$PWD/$directory/$name.stdin"
        status=0
        (cd "$work/run" && exec -a "$work/$name" timeout 20 "$work/program" arg < "$input" > "$work/program.out" 2>&1) || status=$?
        echo "exit $status" >> "$work/program.out"
        cmp -s "$directory/$name.expected" "$work/program.out" || fail "$name prints otherwise with MLX_FX=1 (expected < > got): $(diff "$directory/$name.expected" "$work/program.out" | head -12)"
        count=$((count + 1))
    done
    local seen taken
    seen=$(awk '/^fx: functions seen/ { n += $NF } END { print n + 0 }' "$work/stats")
    taken=$(awk '/^fx: functions taken/ { n += $NF } END { print n + 0 }' "$work/stats")
    (( seen > 0 && taken * 10 >= seen * 9 )) || fail "of $seen functions only $taken are taken"
    echo "ok   $count programs of $directory at -O2 with MLX_FX=1 print what they should; $taken of $seen functions taken, $(awk '/^fx: selfcheck runs / { n += $NF } END { print n + 0 }' "$work/stats") comparisons by the interpreter"
}
run_programs compiler/cc/tests c

for name in arith atomics bigswitch; do
    "$cc" -O2 -c -o "$work/plain.o" "compiler/cc/tests/$name.c" 2> /dev/null || fail "$name.c does not compile"
    MLX_FX=0 "$cc" -O2 -c -o "$work/off.o" "compiler/cc/tests/$name.c" 2> /dev/null || fail "$name.c does not compile with MLX_FX=0"
    cmp -s "$work/plain.o" "$work/off.o" || fail "$name.o differs with MLX_FX=0"
    MLX_FX_STATS=1 "$cc" -O2 -c -o "$work/quiet.o" "compiler/cc/tests/$name.c" 2> "$work/quiet.err" || fail "$name.c does not compile with MLX_FX_STATS=1"
    ! grep -q '^fx: ' "$work/quiet.err" || fail "the fast back end runs without MLX_FX"
    MLX_FX=1 MLX_FX_STATS=1 "$cc" -O2 -c -o "$work/on.o" "compiler/cc/tests/$name.c" 2> "$work/on.err" || fail "$name.c does not compile with MLX_FX=1"
    grep -q '^fx: functions seen' "$work/on.err" || fail "the fast back end does not run with MLX_FX=1"
done
echo "ok   without MLX_FX and with MLX_FX=0 the fast back end does not run and the objects are the same bytes"

if [[ ${1:-} == --cpp ]]; then run_programs compiler/cc/tests/cpp cpp; fi
echo "check_fx: all passed"
