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
#   - sroa divides the objects of tests/fx/sroa.fx it may and leaves the
#     others (tests/fx/sroa.expected), the same to the interpreter;
#   - a load takes the value a store or a memzero before it wrote, or
#     reads the source of a memcpy, and only then
#     (tests/fx/forward.expected);
#   - alias.mlx gives every access of tests/fx/alias.fx its class (an
#     object whose address stays in its own loads and stores is a class
#     of its own; one given away, merged, stored or used as an index is
#     the world's) and says which pairs of nodes are apart
#     (tests/fx/alias.expected);
#   - the inliner puts a callee's body in place of its call and what
#     comes of it does what the same function written out by hand does
#     (tests/fx/inline.fx, inline.flat, inline.expected), and leaves the
#     calls that must stay;
#   - a word that is two halves put together only to be taken apart
#     again comes apart, one read whole does not (tests/fx/halves.fx,
#     halves.expected);
#   - operations several ways through a function end with alike are there
#     once (tests/fx/ends.fx);
#   - an object that is only lent to calls is in registers between them,
#     one a call may keep is not (tests/fx/borrow.fx);
#   - an object that is one copy of constant data is read there, one the
#     program can tell from it is not (tests/fx/images.fx);
#   - 128-bit values: the vector passes make rows of lanes of scalars and
#     leave what is no row (tools/check_fx_vector.sh, random rows too);
#     the verifier refuses a lane that is not there and a width no wide
#     access has (tests/fx/verify/vector*.fx);
#   - the parallel copy resolver orders 300 random sets of moves so that
#     doing them one after another gives what doing them at once gives;
#   - the register allocation takes random machine functions, its
#     checker proves every allocation and refuses wrong ones;
#   - the C test programs (compiler/cc/tests), built at -O2 with
#     MLX_FX=1 and with the verifier and the interpreter's comparison
#     after every pass, print what they should; at least nine functions
#     in ten are taken; the same with MLX_FX=2 (the inliner beside
#     mlx-cc's own, alone with MLX_CC_INLINE=0, and with our own machine
#     code, where a function is lowered once); without MLX_FX the
#     objects are those of MLX_FX=2;
#   - a fence of the compiler's order, a keep_alive and an opaque_value
#     of the LIR are imported, kept by every pass and exported
#     (compiler/cc/tests/barriers.c);
#   - with --cpp the C++ test programs too (five minutes).
#
#   tools/check_fx.sh [--cpp]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (head, grep -q), and after it the pipe read to its end (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
work=$(mktemp -d /tmp/mlx-fx.XXXXXX)
trap 'rm -rf -- "${work:?}"' EXIT
fail() { echo "FAIL $1" >&2; exit 1; }
compiler=${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}
fx_dir=compiler/selfhost/backend/fx
# The way back to the LIR where a row names no other: the passes are seen
# there by themselves.
export MLX_FX_BACKEND=lir

"$compiler" --quiet "$fx_dir/selfcheck.mlx" -o "$work/selfcheck" || fail "the fast back end's modules do not compile"
if [[ -x zig-out/bin/mlx0 ]]; then
    zig-out/bin/mlx0 "$fx_dir/selfcheck.mlx" -o "$work/selfcheck0" > "$work/mlx0.log" 2>&1 || fail "mlx0 does not compile the fast back end: $(grep -v '^\[mlx0' "$work/mlx0.log" | to_end head -n 5)"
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
    cmp -s "$file" "$work/dump.fx" || fail "$file is not its own round trip: $(diff "$file" "$work/dump.fx" | to_end head -n 6)"
    "$fx" verify "$file" > "$work/verify.out" || fail "$file: $(grep -v '^ok ' "$work/verify.out" | to_end head -n 3)"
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
cmp -s "$tests/ops.expected" "$work/ops.out" || fail "the interpreter computes otherwise: $(diff "$tests/ops.expected" "$work/ops.out" | to_end head -n 6)"
"$fx" compare "$tests/ops.fx" "$tests/ops.fx" > "$work/same.out" || fail "a function differs from itself: $(grep different "$work/same.out" | to_end head -n 3)"
sed 's/v2: i64 = xor v0, v1/v2: i64 = or v0, v1/; s/v3: i64 = select v2, v0, v1/v3: i64 = select v2, v1, v0/; s/store.4 v2 + 8, v0 !w/store.4 v2 + 8, v1 !w/' "$tests/ops.fx" > "$work/changed.fx"
if "$fx" compare "$tests/ops.fx" "$work/changed.fx" > "$work/changed.out"; then fail "three changed functions pass for the same"; fi
[[ $(grep -c '^different ' "$work/changed.out") == 3 ]] && grep -q '^different xor ' "$work/changed.out" && grep -q '^different select ' "$work/changed.out" && grep -q '^different memory ' "$work/changed.out" || fail "the changed functions are not the ones found: $(grep '^different' "$work/changed.out" | tr '\n' ' ')"
echo "ok   the interpreter: $(wc -l < "$tests/ops.expected") functions as expected, each the same as itself, three changed ones found"

"$fx" pass mem2reg,dce,clean "$tests/mem2reg.fx" > "$work/mem2reg.out" || fail "mem2reg: $(tail -1 "$work/mem2reg.out")"
cmp -s "$tests/mem2reg.expected" "$work/mem2reg.out" || fail "mem2reg makes otherwise: $(diff "$tests/mem2reg.expected" "$work/mem2reg.out" | to_end head -n 8)"
"$fx" compare "$tests/mem2reg.fx" "$work/mem2reg.out" > "$work/mem2reg.cmp" || fail "mem2reg changes what a function does: $(grep different "$work/mem2reg.cmp")"
"$fx" pass all "$tests/ops.fx" > "$work/all.fx" || fail "the passes on ops.fx: $(tail -1 "$work/all.fx")"
"$fx" compare "$tests/ops.fx" "$work/all.fx" > "$work/all.cmp" || fail "the passes change what a function does: $(grep different "$work/all.cmp")"
echo "ok   mem2reg promotes four functions' slots and leaves two (an address given away, a narrower read); the passes keep what every test function does"
tools/check_fx_scalar.sh "$fx" || fail "the scalar passes (tools/check_fx_scalar.sh)"
tools/check_fx_vector.sh "$fx" || fail "the vector passes (tools/check_fx_vector.sh)"

"$fx" pass sroa,mem2reg,dce,clean "$tests/sroa.fx" > "$work/sroa.out" || fail "sroa: $(tail -1 "$work/sroa.out")"
cmp -s "$tests/sroa.expected" "$work/sroa.out" || fail "sroa makes otherwise: $(diff "$tests/sroa.expected" "$work/sroa.out" | to_end head -n 8)"
"$fx" compare "$tests/sroa.fx" "$work/sroa.out" > "$work/sroa.cmp" || fail "sroa changes what a function does: $(grep different "$work/sroa.cmp")"
"$fx" pass all "$tests/sroa.fx" > "$work/sroa.all" || fail "the passes on sroa.fx: $(tail -1 "$work/sroa.all")"
"$fx" compare "$tests/sroa.fx" "$work/sroa.all" > "$work/sroa.cmp" || fail "the passes change what a function of sroa.fx does: $(grep different "$work/sroa.cmp")"
# Twelve come apart whole (no address of a frame object is left);
# four stay as they are.
for name in pair floats word cleared chosen merged union constants value blank filled; do
    awk -v f="func @$name " 'index($0, f) == 1 {on = 1; next} /^func / {on = 0} on' "$work/sroa.out" > "$work/one"
    grep -q 'oaddr' "$work/one" && fail "sroa: @$name keeps an object"
done
# A constant of sixteen bytes asks for a vector only where the bytes go as one.
awk 'index($0, "func @blank ") == 1 {on = 1; next} /^func / {on = 0} on' "$work/sroa.out" > "$work/one"
grep -q 'v128' "$work/one" && fail "sroa: the four numbers of @blank are a vector"
awk 'index($0, "func @filled ") == 1 {on = 1; next} /^func / {on = 0} on' "$work/sroa.out" | to_end grep -q 'v128 = phi' || fail "sroa: the sixteen bytes of @filled are not one vector"
awk 'index($0, "func @copied ") == 1 {on = 1; next} /^func / {on = 0} on' "$work/sroa.out" > "$work/one"
grep -q 'oaddr\|memcpy' "$work/one" && fail "sroa: @copied keeps its object or a memcpy"
for name in written given indexed straddle; do
    awk -v f="func @$name " 'index($0, f) == 1 {on = 1; next} /^func / {on = 0} on' "$work/sroa.out" | to_end grep -q 'oaddr' || fail "sroa: @$name lost an object it must keep"
done
echo "ok   sroa: twelve functions' objects come apart (copies of {int,int} and of four floats, a word with a byte written into it, a memcpy from and to memory, a memzero, addresses through select and phi, a float read as an integer, two floats written by one 64-bit constant and by one 64-bit value, four integers a constant of sixteen bytes starts, sixteen bytes that go as one) and four stay (written between phi and load, given away, indexed, a word across two)"

"$fx" pass forward,dce,clean "$tests/forward.fx" > "$work/forward.out" || fail "forward: $(tail -1 "$work/forward.out")"
cmp -s "$tests/forward.expected" "$work/forward.out" || fail "forward makes otherwise: $(diff "$tests/forward.expected" "$work/forward.out" | to_end head -n 8)"
"$fx" compare "$tests/forward.fx" "$work/forward.out" > "$work/forward.cmp" || fail "forward changes what a function does: $(grep different "$work/forward.cmp")"
"$fx" pass all "$tests/forward.fx" > "$work/forward.all" || fail "the passes on forward.fx: $(tail -1 "$work/forward.all")"
"$fx" compare "$tests/forward.fx" "$work/forward.all" > "$work/forward.cmp" || fail "the passes change what a function of forward.fx does: $(grep different "$work/forward.cmp")"
loads() { awk -v f="func @$1 " 'index($0, f) == 1 {on = 1; next} /^func / {on = 0} on' "$work/forward.out" | grep -c ' = load' || true; }
for name in stored zeroed; do [[ $(loads $name) == 0 ]] || fail "forward: @$name keeps a load"; done
for name in between narrow rewritten joined called; do [[ $(loads $name) == 1 ]] || fail "forward: @$name has $(loads $name) loads, not 1"; done
for name in copied chain; do
    awk -v f="func @$name " 'index($0, f) == 1 {on = 1; next} /^func / {on = 0} on' "$work/forward.out" > "$work/one"
    awk '/ = load/ && !/ v0 \+ / {n++} END {exit n == 0}' "$work/one" && fail "forward: @$name still reads the copy"
done
echo "ok   forward: a load reads what a store, a memzero or a memcpy (also through two) brought; it stays behind a store through another pointer, a call that has the address, a wider store, a store into the copy and a join"

"$fx" alias "$tests/alias.fx" > "$work/alias.out" || fail "alias: $(tail -1 "$work/alias.out")"
cmp -s "$tests/alias.expected" "$work/alias.out" || fail "the alias classes are others: $(diff "$tests/alias.expected" "$work/alias.out" | to_end head -n 8)"
if grep -q 'one way' "$work/alias.out"; then fail "apart(a, b) is not apart(b, a)"; fi
echo "ok   alias classes: $(grep -c '^func' "$tests/alias.fx") functions, $(grep -c '^m[0-9]' "$tests/alias.expected") memory nodes, each with what it writes, reads and is apart from"

"$fx" pass inline,clean,dce "$tests/inline.fx" > "$work/inline.out" || fail "inline: $(tail -1 "$work/inline.out")"
cmp -s "$tests/inline.expected" "$work/inline.out" || fail "inline makes otherwise: $(diff "$tests/inline.expected" "$work/inline.out" | to_end head -n 8)"
"$fx" compare "$work/inline.out" "$tests/inline.flat" > "$work/inline.cmp" || fail "an inlined body does something else than the function written out by hand: $(grep different "$work/inline.cmp")"
[[ $(grep -c '^same ' "$work/inline.cmp") == 43 ]] || fail "inline: not every function is decided the same: $(grep -v '^same ' "$work/inline.cmp" | to_end head -n 3)"
[[ $(grep -c 'call @' "$work/inline.out") == 19 ]] || fail "inline: $(grep -c 'call @' "$work/inline.out") calls are left, not the 19 that must stay"
[[ $(sed -n '/^func @c_stays /,/^}/p' "$work/inline.out" | tail -3) == $'  call @stays sysv (v0, v1) -> none noreturn\n  trap 0\n}' ]] || fail "inline: something is left behind the call of a body that never returns"
for name in c_mode_small c_rounds_none; do
    [[ $(sed -n "/^func @$name /,/^}/p" "$work/inline.out" | grep -c 'call @') == 0 ]] || fail "inline: $name keeps its call: a constant argument leaves little of the body"
done
for name in c_mode_any c_mode_large c_rounds_nine; do
    [[ $(sed -n "/^func @$name /,/^}/p" "$work/inline.out" | grep -c 'call @') == 1 ]] || fail "inline: $name takes a body its argument leaves whole or too large"
done
echo "ok   inline: 19 callers take their callees' bodies (two returns, a loop, a local, two result words, a float, a body that never returns, a body with its own calls inlined, parameters in memory, a float of the other width, results nothing reads and one the body does not give, a large body named once), and leave the calls that must stay (recursion, noinline, too large, a cold site, one before a trap, other arguments, a constant that leaves the body as large as it is or half of it)"

"$fx" pass inline,sroa,mem2reg,inline,clean,dce "$tests/direct.fx" > "$work/direct.out" || fail "direct calls: $(tail -1 "$work/direct.out")"
"$fx" compare "$work/direct.out" "$tests/direct.flat" > "$work/direct.cmp" || fail "a call made direct does something else: $(grep different "$work/direct.cmp")"
[[ $(grep -c '^same ' "$work/direct.cmp") == 9 ]] || fail "direct calls: not every function is decided the same: $(grep -v '^same ' "$work/direct.cmp" | to_end head -n 3)"
[[ $(grep -c 'call v' "$work/direct.out") == 4 && $(grep 'call @' "$work/direct.out") == *'call @kept sysv (v0) -> int' ]] || fail "direct calls: $(grep 'call ' "$work/direct.out")"
echo "ok   inline: a function's address handed down as an argument or in a struct is a call of the function, and its body where it may stand; one of two addresses and an unknown one stay calls through the address"

"$fx" pass narrow,halves,simplify,dce,narrow,dce,clean "$tests/halves.fx" > "$work/halves.out" || fail "halves: $(tail -1 "$work/halves.out")"
cmp -s "$tests/halves.expected" "$work/halves.out" || fail "halves makes otherwise: $(diff "$tests/halves.expected" "$work/halves.out" | to_end head -n 8)"
"$fx" compare "$tests/halves.fx" "$work/halves.out" > "$work/halves.cmp" || fail "halves changes what a function does: $(grep different "$work/halves.cmp")"
"$fx" pass all "$tests/halves.fx" > "$work/halves.all" || fail "the passes on halves.fx: $(tail -1 "$work/halves.all")"
"$fx" compare "$tests/halves.fx" "$work/halves.all" > "$work/halves.cmp" || fail "the passes change what a function of halves.fx does: $(grep different "$work/halves.cmp")"
body() { awk -v f="func @$1 " 'index($0, f) == 1 {on = 1; next} /^func / {on = 0} on' "$work/halves.out"; }
for name in h_unpack h_pack h_through h_web h_float; do
    body $name > "$work/one"
    ! grep -qE '= (shl|or) ' "$work/one" || fail "halves: @$name still puts a word together: $(body $name | grep -E '= (shl|or) ' | to_end head -n 3)"
done
body h_unpack > "$work/one"
body h_pack > "$work/other"
! grep -q 'load\.8' "$work/one" && ! grep -q 'store\.8' "$work/other" || fail "halves: a word of two halves is still read or written whole"
body h_float | to_end grep -q 'f32 = phi' && body h_slot | to_end grep -q 'f32 = phi' && body h_double | to_end grep -q 'f64 = phi' || fail "halves: a phi of a float is an integer"
body h_both | to_end grep -q 'i64 = phi' || fail "halves: @h_both's word, also read as an integer, became a float"
for name in h_whole h_class; do body $name | to_end grep -q 'load\.8' || fail "halves: @$name lost a load of a word it reads whole"; done
[[ $(body h_webwhole | grep -c 'phi') == 1 ]] || fail "halves: @h_webwhole's word, read whole, came apart"
echo "ok   halves: words of two floats or two integers come apart where they are only put together and taken apart (through memory, through the other register class, over a join), and stay where they are read whole; a phi between floats is a float"

"$fx" pass ends,dce,clean "$tests/ends.fx" > "$work/ends.out" || fail "ends: $(tail -1 "$work/ends.out")"
cmp -s "$tests/ends.expected" "$work/ends.out" || fail "ends makes otherwise: $(diff "$tests/ends.expected" "$work/ends.out" | to_end head -n 8)"
"$fx" compare "$tests/ends.fx" "$work/ends.out" > "$work/ends.cmp" || fail "ends changes what a function does: $(grep different "$work/ends.cmp")"
[[ $(grep -c '^same ' "$work/ends.cmp") == 13 ]] || fail "ends: not every function is decided the same: $(grep -v '^same ' "$work/ends.cmp" | to_end head -n 3)"
for name in $(sed -n 's/^func @\(s_[a-z]*\) .*/\1/p' "$tests/ends.fx"); do
    was=$(sed -n "/^func @$name /,/^}/p" "$tests/ends.fx" | grep -c '= call ' || true)
    now=$(sed -n "/^func @$name /,/^}/p" "$work/ends.out" | grep -c '= call ' || true)
    case $name in
        s_between | s_readers) [[ $now == $((was - 1)) ]] || fail "ends: @$name has $now calls of $was" ;;
        *) [[ $now == "$was" ]] || fail "ends: @$name has $now calls of $was: its ends are not alike" ;;
    esac
done
echo "ok   ends: what the ways through a function end with alike is there once (returns, joins, branches, a switch's cases, ends with other objects dead, failed checks, a lone call of a report), an operand that differs is a phi; a loop's edge back, addresses of two objects, calls in another order, a value read outside and what is too small stay"

"$fx" pass borrow,mem2reg,simplify,gvn,dce,clean "$tests/borrow.fx" > "$work/borrow.out" || fail "borrow: $(tail -1 "$work/borrow.out")"
cmp -s "$tests/borrow.expected" "$work/borrow.out" || fail "borrow makes otherwise: $(diff "$tests/borrow.expected" "$work/borrow.out" | to_end head -n 8)"
"$fx" compare "$tests/borrow.fx" "$work/borrow.out" > "$work/borrow.cmp" || fail "borrow changes what a function does: $(grep different "$work/borrow.cmp")"
[[ $(grep -c '^same ' "$work/borrow.cmp") == 20 ]] || fail "borrow: not every function is decided the same: $(grep -v '^same ' "$work/borrow.cmp" | to_end head -n 3)"
for name in $(sed -n 's/^func @\([ls]_[a-z]*\) .*/\1/p' "$tests/borrow.fx"); do
    # (The loop without the way that calls.)
    left=$(sed -n "/^func @$name /,/^}/p" "$work/borrow.out" | sed -n '/^b1:/,/^b2:/p; /^b3:/,/^b4:/p' | grep -c 'load\|store' || true)
    case $name in
        l_*) [[ $left == 1 ]] || fail "borrow: @$name still reads and writes its object in the loop" ;;
        *) [[ $left == 6 ]] || fail "borrow: @$name has $left accesses in its loop: its object must stay where it is" ;;
    esac
done
echo "ok   borrow: an object lent to a cold call (one that lends it on, is given a part of it, gives it back, gets it twice, never returns, is noinline) is in registers in the loop; not one that is kept, given to an unknown function, whose address comes back and is read, that is lent as often as used, stored or indexed"

"$fx" pass sroa,dce "$tests/images.fx" > "$work/images.out" || fail "images: $(tail -1 "$work/images.out")"
cmp -s "$tests/images.expected" "$work/images.out" || fail "sroa makes otherwise of images.fx: $(diff "$tests/images.expected" "$work/images.out" | to_end head -n 8)"
"$fx" compare "$tests/images.fx" "$work/images.out" > "$work/images.cmp" || fail "sroa changes what a function of images.fx does: $(grep different "$work/images.cmp")"
[[ $(grep -c '^same ' "$work/images.cmp") == 14 ]] || fail "images: not every function is decided the same: $(grep -v '^same ' "$work/images.cmp" | to_end head -n 3)"
for name in $(sed -n 's/^func @\([is]_[a-z]*\) .*/\1/p' "$tests/images.fx"); do
    left=$(sed -n "/^func @$name /,/^}/p" "$work/images.out" | grep -c 'oaddr' || true)
    case $name in
        i_*) [[ $left == 0 ]] || fail "images: @$name keeps its object" ;;
        *) [[ $left -ge 1 ]] || fail "images: @$name lost an object it must keep" ;;
    esac
done
echo "ok   images: an object that is one copy of constant data, whole or word by word, is read there, at any index; not one written besides, copied twice or in part, given away, or out of data somebody writes"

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

# The register allocation alone (ra/): random machine functions through
# the scan, every allocation proven by the checker and walked by the
# simulation of both worlds; wrong allocations made on purpose are
# refused by the checker whenever the simulation finds them wrong.
"$fx" random-mir 1 600 > "$work/mir.out" || fail "the register allocation on random machine functions: $(grep -v '^random-mir\|^  ' "$work/mir.out" | to_end head -n 3)"
allocated=$(sed -n 's/^random-mir: [0-9]* functions, \([0-9]*\) allocated.*/\1/p' "$work/mir.out")
caught=$(sed -n 's/.*refused by the checker \([0-9]*\),.*/\1/p' "$work/mir.out")
[[ ${allocated:-0} -ge 590 ]] || fail "the register allocation takes only ${allocated:-0} of 600 random machine functions"
[[ ${caught:-0} -ge 3000 ]] || fail "the checker refuses only ${caught:-0} wrong allocations"
grep -q 'holes 0$' "$work/mir.out" || fail "a wrong allocation passes the checker: $(tail -1 "$work/mir.out")"
echo "ok   the register allocation: $allocated of 600 random machine functions allocated, checked and simulated; $caught wrong allocations refused by the checker, none taken that the simulation finds wrong"

# Many small ones: a loop in a loop in a dozen instructions is where a
# piece can begin in front of what the scan has given away already.
for size in 12 60; do
    "$fx" random-mir 1 4000 "$size" > "$work/mir.out" || fail "the register allocation on random machine functions of $size instructions: $(grep -v '^random-mir\|^  ' "$work/mir.out" | to_end head -n 3)"
    grep -q 'holes 0$' "$work/mir.out" || fail "a wrong allocation passes the checker: $(tail -1 "$work/mir.out")"
done
echo "ok   the register allocation of 4000 functions of 12 instructions and 4000 of 60"

run_programs() { # DIRECTORY EXTENSION LEVEL [VARIABLE=VALUE...]
    local directory=$1 extension=$2 level=$3 count=0 name source flags files input status
    shift 3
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
        env "$@" MLX_FX=$level MLX_FX_VERIFY=2 MLX_FX_SELFCHECK=2 MLX_FX_STATS=1 "$cc" -O2 "${flags[@]}" -I "$directory" -o "$work/program" "${files[@]}" 2> "$work/program.cc" || fail "$name does not compile with MLX_FX=$level $*: $(grep -v '^fx: ' "$work/program.cc" | to_end head -n 5)"
        grep '^fx: ' "$work/program.cc" >> "$work/stats" || true
        [[ -z $(grep -v '^fx: ' "$work/program.cc") ]] || fail "$name: the compiler said: $(grep -v '^fx: ' "$work/program.cc" | to_end head -n 5)"
        input=/dev/null
        [[ -f "$directory/$name.stdin" ]] && input="$PWD/$directory/$name.stdin"
        status=0
        (cd "$work/run" && exec -a "$work/$name" timeout 20 "$work/program" arg < "$input" > "$work/program.out" 2>&1) || status=$?
        echo "exit $status" >> "$work/program.out"
        cmp -s "$directory/$name.expected" "$work/program.out" || fail "$name prints otherwise with MLX_FX=$level $* (expected < > got): $(diff "$directory/$name.expected" "$work/program.out" | to_end head -n 12)"
        count=$((count + 1))
    done
    local seen taken
    seen=$(awk '/^fx: functions seen/ { n += $NF } END { print n + 0 }' "$work/stats")
    taken=$(awk '/^fx: functions taken/ { n += $NF } END { print n + 0 }' "$work/stats")
    (( seen > 0 && taken * 100 >= seen * ${least_taken:-90} )) || fail "of $seen functions only $taken are taken"
    local inlined
    inlined=$(awk '/^fx: calls inlined/ { n += $NF } END { print n + 0 }' "$work/stats")
    (( level < 2 || inlined >= ${least_inlined:-0} )) || fail "with MLX_FX=$level $* only $inlined calls are inlined, not the $least_inlined and more of before"
    echo "ok   $count programs of $directory at -O2 with MLX_FX=$level $* print what they should; $taken of $seen functions taken, $(awk '/^fx: selfcheck runs / { n += $NF } END { print n + 0 }' "$work/stats") comparisons by the interpreter$( (( level >= 2 )) && echo ", $inlined calls inlined")"
}
run_programs compiler/cc/tests c 1
# (The inliner: beside mlx-cc's own, which takes the small bodies first,
# and alone, where every call it may take is its own: the header's
# vector intrinsics, instructions the client keeps, are functions then.)
least_inlined=10 run_programs compiler/cc/tests c 2
least_taken=85 least_inlined=400 run_programs compiler/cc/tests c 2 MLX_CC_INLINE=0
# (Our own machine code: every function is lowered once with its calls
# as calls, and its body is its own code's source and its callers'.)
least_taken=85 least_inlined=400 run_programs compiler/cc/tests c 2 MLX_FX_BACKEND=x86 MLX_FX_RA=scan

# always_inline and noinline, wherever the declaration stands.
MLX_FX=2 MLX_FX_BACKEND=x86 MLX_FX_RA=scan MLX_FX_DUMP=main:sites "$cc" -O2 -c -o "$work/asks.o" compiler/cc/tests/cpp/fxinlineasks.cpp > "$work/asks.sites" 2>&1 || fail "fxinlineasks.cpp does not compile: $(head -3 "$work/asks.sites")"
for name in 7largeOfIjEj 7largeOfImEm 5largeEj 5laterEj PlainC1Ej 13largeStandardj 11largeBehindj 11plainMemberEj '__lambda#1_[0-9]*clEj' '__lambda#2_[0-9]*operator()EIjEj' '__lambda#3_[0-9]*operator()EIjEj'; do
    grep -q "^main: call of _Z.*$name[.0-9]* .*: inlined" "$work/asks.sites" || fail "inline: always_inline is not heard at $name: $(grep "$name " "$work/asks.sites" | to_end head -n 1)"
done
grep '^main: call of .*small\|^main: call of .*laterCalled\|^main: call of .*__lambda#[45]_' "$work/asks.sites" > "$work/one" || true
if grep -q ': inlined' "$work/one"; then fail "inline: a noinline function is taken: $(grep 'small.*: inlined\|lambda#[45]_.*: inlined' "$work/asks.sites" | to_end head -n 1)"; fi
echo "ok   inline: always_inline and noinline are heard on functions, members, constructors, members defined outside the class, templates and lambdas, as __attribute__ in front and behind and as [[gnu::]]"

# What the program expects of its conditions reaches the inliner.
MLX_FX=2 MLX_FX_BACKEND=x86 MLX_FX_RA=scan MLX_FX_DUMP=sites:sites "$cc" -O2 -c -o "$work/expected.o" compiler/cc/tests/cpp/fxexpected.cpp > "$work/expected.sites" 2>&1 || fail "fxexpected.cpp does not compile: $(head -3 "$work/expected.sites")"
[[ $(grep -c '^_Z5sites.*call of _Z4rareI[0-9]*E.*: too large for a cold site' "$work/expected.sites") == 12 ]] || fail "inline: a way the program does not expect is not cold: $(grep '_Z4rareI' "$work/expected.sites" | grep -v 'cold site' | to_end head -n 2)"
[[ $(grep -c '^_Z5sites.*call of _Z5oftenI[0-9]*E.*: inlined' "$work/expected.sites") == 7 ]] || fail "inline: an expected way is cold: $(grep '_Z5oftenI' "$work/expected.sites" | grep -v ': inlined' | to_end head -n 2)"
# (`x == 2` is seldom, chances.mlx, but not cold.)
grep -q '^_Z5sites.*call of _Z5oftenI6E.*: too large for the site' "$work/expected.sites" || fail "inline: a way behind an equality is not one seldom come to: $(grep '_Z5oftenI6E' "$work/expected.sites")"
echo "ok   inline: 12 sites behind [[unlikely]], an else of [[likely]] and __builtin_expect stay calls, 7 on the expected ways take the body, one behind an equality with a number is seldom, not cold"

# How large a body a site takes.
MLX_FX=2 MLX_FX_BACKEND=x86 MLX_FX_RA=scan MLX_FX_DUMP=sites:sites "$cc" -O2 -c -o "$work/sizes.o" compiler/cc/tests/cpp/fxinlinesizes.cpp > "$work/sizes.sites" 2>&1 || fail "fxinlinesizes.cpp does not compile: $(head -3 "$work/sizes.sites")"
decided() { grep "^_Z5sites.*: call of $1 " "$work/sizes.sites" | grep -c ": $2" || true; }
for name in _Z8declaredjj '_Z16declaredInstanceI1Ejj' '_ZN9Holder.*7inClassEjj' '_ZN9Holder.*13memberInClassEIjEjj'; do
    [[ $(decided "$name" inlined) == 1 ]] || fail "inline: a body declared inline is not taken: $(grep "call of $name " "$work/sizes.sites" | to_end head -n 2)"
done
for name in _Z8declaredjj '_Z8instanceI1Ejj' '_ZN9Holder.*7outsideEjj' '_Z16declaredInstanceI2Ejj'; do
    [[ $(decided "$name" 'too large for the site') == 1 ]] || fail "inline: a second copy, a template's instance not declared inline or a site seldom come to takes as much as any: $(grep "call of $name " "$work/sizes.sites" | to_end head -n 2)"
done
[[ $(decided _Z5largejj inlined) == 1 && $(grep '_Z5largejj .*: inlined' "$work/sizes.sites" | grep -c 'frequency 5984') == 1 ]] || fail "inline: the large body is not taken in the loop alone: $(grep _Z5largejj "$work/sizes.sites" | to_end head -n 2)"
[[ $(decided _Z6nestedjj inlined) == 1 && $(grep '_Z6nestedjj .*: too large for the site' "$work/sizes.sites" | grep -c 'frequency 5984') == 1 ]] || fail "inline: a body that calls itself is not taken in the inner loop alone: $(grep _Z6nestedjj "$work/sizes.sites" | to_end head -n 3)"
[[ $(decided _Z5smalljj inlined) == 2 ]] || fail "inline: the small body is not taken twice: $(grep _Z5smalljj "$work/sizes.sites" | to_end head -n 2)"
MLX_FX=2 MLX_FX_BACKEND=x86 MLX_FX_RA=scan MLX_FX_DUMP=carrie:sites "$cc" -O2 -c -o "$work/sizes.o" compiler/cc/tests/cpp/fxinlinesizes.cpp > "$work/carried.sites" 2>&1 || fail "fxinlinesizes.cpp does not compile"
grep -q '^_Z7carrierjj.*: call of _Z6middlejj .*: too large' "$work/carried.sites" || fail "inline: an always_inline function carries a body of 30 with it: $(grep '^_Z7carrier' "$work/carried.sites" | to_end head -n 2)"
[[ $(grep '^_Z7carriedjj.*: call of _Z6middlejj ' "$work/carried.sites" | grep -c ': inlined') == 1 && $(grep '^_Z7carriedjj.*: call of _Z6middlejj ' "$work/carried.sites" | grep -c ': too large') == 1 ]] || fail "inline: the call an always_inline body brings is no site of its caller: $(grep '^_Z7carriedjj' "$work/carried.sites" | to_end head -n 4)"
echo "ok   inline: a body of some 30 is taken when it is declared inline, once; not as a second copy, as a template's instance or on a seldom way; one of 85 in the loop only, one of 50 that calls itself in an inner loop only; one of 15 twice; what an always_inline function calls is decided where that function goes"

# A constexpr local is read where its bytes lie in the constant data.
MLX_FX=2 MLX_FX_BACKEND=x86 MLX_FX_RA=scan MLX_FX_DUMP=all:end "$cc" -O2 -std=c++20 -c -o "$work/images.o" compiler/cc/tests/cpp/fxconstimages.cpp > "$work/images.fx" 2>&1 || fail "fxconstimages.cpp does not compile: $(head -3 "$work/images.fx")"
in_images() { sed -n "/^func @$1 /,/^}/p" "$work/images.fx"; }
for name in _Z6nameAtm _Z5weighPKi; do
    # (weigh's five turns are written out and its weights are numbers.)
    [[ ( $name == _Z5weighPKi || $(in_images $name | grep -c 'gaddr') -ge 1 ) && $(in_images $name | grep -c 'oaddr\|memcpy\| store') == 0 ]] || fail "images: $name makes its constexpr local: $(in_images $name | grep 'oaddr\|memcpy\| store' | to_end head -n 3)"
done
for name in _Z7changedm _Z6differPK7Weightsi _Z4usesi _Z6placedi; do
    [[ $(in_images $name | grep -c 'oaddr') -ge 1 ]] || fail "images: $name has no object of its own"
done
nm "$work/images.o" > "$work/one"
! grep -q 'nameOf\|tableOf' "$work/one" || fail "images: the functions that make the table are in the object"
echo "ok   images: a constexpr local is read in the constant data (a table of names, weights in a loop), and is an object where it is changed, given away, or has a mutable member"

# The returns of a function share the ends of its objects.
MLX_FX=2 MLX_FX_BACKEND=x86 MLX_FX_RA=scan MLX_FX_DUMP=all:end "$cc" -O2 -std=c++20 -c -o "$work/ends.o" compiler/cc/tests/cpp/fxsharedends.cpp > "$work/ends.fx" 2>&1 || fail "fxsharedends.cpp does not compile: $(head -3 "$work/ends.fx")"
destroyed() { sed -n "/^func @$1 /,/^}/p" "$work/ends.fx" | grep -c 'call @_ZN5NoisyD' || true; }
[[ $(destroyed _Z5picksi) -ge 4 && $(destroyed _Z5picksi) -le 8 ]] || fail "ends: picks has $(destroyed _Z5picksi) destructor calls, not 4 to 8"
[[ $(destroyed _Z5walksiPi) -ge 3 && $(destroyed _Z5walksiPi) -le 4 ]] || fail "ends: walks has $(destroyed _Z5walksiPi) destructor calls, not 3 or 4"
echo "ok   ends: a function of seven returns destroys its four objects at $(destroyed _Z5picksi) places (written out they are 19)"

# An object lent to cold calls is in registers in the loop.
MLX_FX=2 MLX_FX_BACKEND=x86 MLX_FX_RA=scan MLX_FX_DUMP=all:end "$cc" -O2 -c -o "$work/borrow.o" compiler/cc/tests/cpp/fxborrow.cpp > "$work/borrow.fx" 2>&1 || fail "fxborrow.cpp does not compile: $(head -3 "$work/borrow.fx")"
MLX_FX=2 MLX_FX_BACKEND=x86 MLX_FX_RA=scan MLX_FX_PASSES=-borrow MLX_FX_DUMP=all:end "$cc" -O2 -c -o "$work/borrow.o" compiler/cc/tests/cpp/fxborrow.cpp > "$work/unborrowed.fx" 2>&1 || fail "fxborrow.cpp does not compile without the pass"
lent() { [[ $(sed -n "/^func @$1 /,/^}/p" "$work/borrow.fx") != "$(sed -n "/^func @$1 /,/^}/p" "$work/unborrowed.fx")" ]]; }
for name in _Z4fillj _Z3twoj _Z7countedPKij _Z6insidePKij _Z5mixedPKij; do lent "$name" || fail "borrow: $name keeps its object in memory"; done
for name in _Z7chainedPKij _Z7keepingPKij _Z6handedPKij; do ! lent "$name" || fail "borrow: $name has its object in registers over a call that keeps the address"; done
echo "ok   borrow: vectors, counters and parts of them that cold calls change are in registers between those calls; one a call keeps, itself or further down, or whose address comes back and is used, stays in memory"

# Nothing stands behind a call that never returns.
MLX_FX=2 MLX_FX_BACKEND=x86 MLX_FX_RA=scan MLX_FX_DUMP=all:end "$cc" -O2 -std=c++20 -c -o "$work/stays.o" compiler/cc/tests/cpp/fxstays.cpp > "$work/stays.fx" 2>&1 || fail "fxstays.cpp does not compile: $(head -3 "$work/stays.fx")"
in_stays() { sed -n "/^func @$1 /,/^}/p" "$work/stays.fx"; }
for name in _Z9atInClassPii _Z9atDefinedPii _Z10atStandardPii _Z7atFrontPii _Z8atBehindPii '_Z10atInferred[^ ]*'; do
    [[ $(in_stays "$name" | grep -c 'call @') -ge 1 && $(in_stays "$name" | grep -c 'call @') == $(in_stays "$name" | grep -A1 'call @' | grep -c 'trap') ]] || fail "stays: $name goes on behind a call that never returns: $(in_stays "$name" | grep -A2 'call @' | to_end head -n 4)"
done
[[ $(in_stays _Z5mayAtPii | grep -c 'trap') == 0 ]] || fail "stays: mayAt ends behind a call that may return"
echo "ok   stays: nothing is left behind the call of a function that never returns, said in the class, in front, behind the declarator, or only to be seen of its body"

# An enumerator's name cut out of __PRETTY_FUNCTION__ at compile time.
MLX_FX=2 MLX_FX_BACKEND=x86 MLX_FX_RA=scan MLX_FX_VERIFY=2 MLX_FX_SELFCHECK=2 "$cc" -O2 -std=c++20 -o "$work/names" "$tests/enumnames.cpp" > "$work/names.err" 2>&1 || fail "enumnames.cpp does not compile: $(head -3 "$work/names.err")"
"$work/names" > "$work/names.out" || fail "enumnames.cpp's program fails"
cmp -s "$tests/enumnames.expected" "$work/names.out" || fail "names: not GCC's text of __PRETTY_FUNCTION__: $(diff "$tests/enumnames.expected" "$work/names.out" | to_end head -n 6)"
nm "$work/names" > "$work/one"
! grep -q 'nameImpl\|makeNames' "$work/one" || fail "names: the functions that make the names are in the program: $(nm "$work/names" | grep 'nameImpl\|makeNames' | to_end head -n 2)"
echo "ok   names: enumerators' names out of a constexpr function's __PRETTY_FUNCTION__ are data, the text is GCC's"

# What the passes and the allocator hide: the selection without any pass
# before it, the peepholes behind the allocator that keeps nothing in a
# register.
for name in fxmemorywidths fxfloats machineforms machinewidths fxbits; do
    flags=()
    [[ -f "compiler/cc/tests/$name.flags" ]] && read -r -a flags < "compiler/cc/tests/$name.flags"
    for way in MLX_FX_PASSES=none MLX_FX_RA=simple; do
        env MLX_FX=2 MLX_FX_BACKEND=x86 "$way" "$cc" -O2 "${flags[@]}" -o "$work/plainly" "compiler/cc/tests/$name.c" 2> "$work/plainly.err" || fail "$name.c does not compile with $way: $(head -3 "$work/plainly.err")"
        { "$work/plainly" > "$work/plainly.out" && echo "exit 0" >> "$work/plainly.out"; } || fail "$name.c's program fails with $way"
        cmp -s "compiler/cc/tests/$name.expected" "$work/plainly.out" || fail "$name.c prints otherwise with $way: $(diff "compiler/cc/tests/$name.expected" "$work/plainly.out" | to_end head -n 6)"
    done
done
echo "ok   five programs of widths, bits and floats do the same without any pass, and with every value in memory"

# An unnamed bit-field takes no initializer. (Without MLX_FX it is given
# one still: the objects made without are as they were.)
for level in 1 2; do
    MLX_FX=$level MLX_FX_BACKEND=x86 MLX_FX_VERIFY=2 "$cc" -O2 -std=c++20 -o "$work/unnamed" "$tests/unnamedbits.cpp" > "$work/unnamed.err" 2>&1 || fail "unnamedbits.cpp does not compile: $(head -3 "$work/unnamed.err")"
    "$work/unnamed" > "$work/unnamed.out" || fail "unnamedbits.cpp's program fails"
    cmp -s "$tests/unnamedbits.expected" "$work/unnamed.out" || fail "unnamedbits.cpp prints otherwise with MLX_FX=$level: $(diff "$tests/unnamedbits.expected" "$work/unnamed.out" | to_end head -n 6)"
done
echo "ok   an unnamed bit-field takes no value of an initializer list"

for name in arith atomics bigswitch; do
    "$cc" -O2 -c -o "$work/plain.o" "compiler/cc/tests/$name.c" 2> /dev/null || fail "$name.c does not compile"
    MLX_FX=0 "$cc" -O2 -c -o "$work/off.o" "compiler/cc/tests/$name.c" 2> /dev/null || fail "$name.c does not compile with MLX_FX=0"
    MLX_FX=2 "$cc" -O2 -c -o "$work/two.o" "compiler/cc/tests/$name.c" 2> /dev/null || fail "$name.c does not compile with MLX_FX=2"
    cmp -s "$work/plain.o" "$work/two.o" || fail "$name.o without MLX_FX is not what MLX_FX=2 makes"
    ! cmp -s "$work/plain.o" "$work/off.o" || fail "$name.o is the old way's without MLX_FX"
    MLX_FX=0 MLX_FX_STATS=1 "$cc" -O2 -c -o "$work/quiet.o" "compiler/cc/tests/$name.c" 2> "$work/quiet.err" || fail "$name.c does not compile with MLX_FX_STATS=1"
    ! grep -q '^fx: ' "$work/quiet.err" || fail "the fast back end runs with MLX_FX=0"
    MLX_FX=1 MLX_FX_STATS=1 "$cc" -O2 -c -o "$work/on.o" "compiler/cc/tests/$name.c" 2> "$work/on.err" || fail "$name.c does not compile with MLX_FX=1"
    grep -q '^fx: functions seen' "$work/on.err" || fail "the fast back end does not run with MLX_FX=1"
done
echo "ok   without MLX_FX the objects are those of MLX_FX=2; with MLX_FX=0 the fast back end does not run"

# The fences and keep-alives of the LIR pass through: barriers.c's
# functions are taken, and after all passes each still has its own.
MLX_FX=1 MLX_FX_DUMP=all:end "$cc" -O2 -c -o "$work/barriers.o" compiler/cc/tests/barriers.c > "$work/barriers.fx" 2>&1 || fail "barriers.c does not compile with MLX_FX_DUMP"
in_func() { awk -v f="func @$1 " 'index($0, f) == 1 { on = 1 } on { print } on && /^}/ { exit }' "$work/barriers.fx"; }
for name in load_fenced load_inlined load_after_store load_loop; do
    [[ $(in_func "$name" | grep -c 'fence 7') -ge 1 ]] || fail "barriers: $name has lost its fence: $(in_func "$name" | to_end head -n 20)"
    [[ $(in_func "$name" | grep -c '= load') -ge 2 || $name == load_after_store || $name == load_loop ]] || fail "barriers: $name loads once over its fence"
done
[[ $(in_func load_keeps | grep -c ' keepalive ') == 1 ]] || fail "barriers: load_keeps has no keepalive: $(in_func load_keeps | to_end head -n 20)"
for name in opaque_constant opaque_same opaque_address opaque_double; do
    [[ $(in_func "$name" | grep -c '= opaque ') == 1 ]] || fail "barriers: $name has no opaque value: $(in_func "$name" | to_end head -n 20)"
done
# Places of the frame that only overlap by the eight bytes the front end
# says for each are no longer pinned to memory (smallplaces.c).
MLX_FX=2 MLX_FX_BACKEND=x86 MLX_FX_RA=scan MLX_FX_DUMP=unpack:import "$cc" -O2 -c -o "$work/places.o" compiler/cc/tests/smallplaces.c > "$work/places.fx" 2>&1 || fail "smallplaces.c does not compile with MLX_FX_DUMP"
grep -q '^func @unpack ' "$work/places.fx" || fail "smallplaces: unpack is not dumped"
! grep -q ' pinned' "$work/places.fx" || fail "smallplaces: a place of unpack is pinned: $(grep ' pinned' "$work/places.fx" | to_end head -n 3)"
echo "ok   the LIR's fence of the compiler's order, keep_alive and opaque_value come in and go out: 9 functions of barriers.c keep theirs through the passes"

if [[ ${1:-} == --cpp ]]; then
    run_programs compiler/cc/tests/cpp cpp 1
    least_inlined=100 run_programs compiler/cc/tests/cpp cpp 2
    least_inlined=1000 run_programs compiler/cc/tests/cpp cpp 2 MLX_CC_INLINE=0
    least_inlined=1000 run_programs compiler/cc/tests/cpp cpp 2 MLX_FX_BACKEND=x86 MLX_FX_RA=scan
fi
echo "check_fx: all passed"

# Values that each read the one before twice: what a pass finds out about
# one it finds out once. (The lanes of _mm_insert_epi32 were followed anew
# from each row: 400 of them took eleven seconds of processor time, now
# one and a half.)
awk -v steps=400 'BEGIN {
    print "#include <smmintrin.h>\n__m128i chain(__m128i a, __m128i b) {"
    for (i = 0; i < steps; i++) print "a = _mm_insert_epi32(_mm_insert_epi32(a, _mm_extract_epi32(b, 1), 2), _mm_extract_epi32(a, 3), 0); b = _mm_add_epi32(a, b);"
    print "return _mm_add_epi8(a, b); }"
}' > "$work/chain.c"
( ulimit -t 6; MLX_FX=2 MLX_FX_BACKEND=x86 "$cc" -O2 -msse4.1 -c -o "$work/chain.o" "$work/chain.c" ) > "$work/chain.err" 2>&1 || fail "a chain of 400 vector operations takes more than 6 s of processor time, or does not compile: $(head -3 "$work/chain.err")"
echo "ok   a chain of 400 vector operations compiles in seconds"
