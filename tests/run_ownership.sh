#!/usr/bin/env bash
# Smart Threads step L0 (docs/internals/threads/SMART-THREADS.md, step 14;
# spec/00-language/ownership.xml; spec/02-compiler/diagnostics.xml,
# "Warnings"): the warning channel and the ownership rules as warnings.
#
# The warning channel:
#
#   - tests/threads/warning_channel.mlx compiles with exit status 0 and
#     its two MLX-W6002 warnings, each with its `help:` line, and one
#     line that counts them (`warnings: 2 (W6002: 2)`); with --quiet a
#     warning is its first line only; its program exits 13;
#   - `mlx4 --report=ownership` prints each warning's place with its rule
#     and the function it lies in (`W6002 copy PATH:21:18 twice`), and
#     each explicit `deinit` taken as a move (`deinit-move PATH:L:C FN`);
#   - a step of `mlx build` that warns shows its warnings under
#     `warned NAME:` when its job ends, and shows the same lines again
#     when its file is taken from the result cache (in a second tree) and,
#     with --verbose, for a step that is current; a step without warnings
#     shows nothing, and the entry of the result cache keeps the lines
#     behind a `warnings` line.
#
# The rules (each new refusal is MLX-W6002, a warning, for the types that
# exist; what the compiler refused before is an error as before):
#
#   - the copy rule: tests/threads/e6002_argument.mlx, e6002_deref.mlx,
#     e6002_index.mlx, e6002_field_builtin.mlx (`@field` is a field read),
#     e6002_assign_literal.mlx, e6002_optional_payload.mlx,
#     e6002_receiver_by_value.mlx and e6002_for_by_value.mlx, each warned
#     at each copy with its message;
#   - the drop rule: e6002_explicit_deinit.mlx (every explicit `deinit`
#     that is no move of a whole local), e6002_unbound_result.mlx (a fresh
#     value with a `deinit` that is not bound), e6002_assign_over_live.mlx
#     (an assignment over a binding that still holds a value);
#     e6002_deinit_not_own.mlx (a function that is only named `deinit`, and
#     another type's `deinit`, drop no field of a value they are given);
#     e6002_field_by_path.mlx (a type's own `deinit` drops a field once on
#     each path: in every arm silent, after an arm that dropped it warned);
#     e6002_deinit_twice_in_loop.mlx (an explicit `deinit` at two places of
#     a loop: warned, none taken as a move, the program as it was);
#   - the move states: e6001_move_in_loop.mlx, e6001_conditional_reinit.mlx,
#     e6001_try_after_move.mlx and e6001_defer_uses_moved.mlx warned;
#     e6001_move_in_and.mlx refused with MLX-E6001 (the order of the text
#     had the binding moved there, which the compiler refused before), its
#     message now the path's: "moved on one path only";
#     e6001_after_loop_move.mlx and e6001_after_defer_move.mlx refused with
#     MLX-E6001 the same way (a use after a loop, and after a `defer`,
#     that moved the binding: the warned move is still a move for what
#     follows it in the text);
#   - the walk's limit: e6002_binding_limit.mlx (97 non-copyable bindings
#     at once) warned where the first binding is not followed;
#   - what stands inside unsafe: e6002_bitcast_outside_unsafe.mlx warned
#     at each `@bitCast` of a non-copyable type outside `unsafe`, and not
#     inside it;
#   - the bodies of generic functions, read once for each instance:
#     e6001_generic_double_move.mlx and e6002_generic_copy.mlx refused,
#     w6002_generic_body.mlx warned and listed by the report, and
#     w6002_generic_unread.mlx warned once a function in a compile with
#     --raw-boundary=count, which does not read them;
#   - move_branches_runtime.mlx, drop_once_runtime.mlx,
#     generic_plain_instance_runtime.mlx and
#     move_first_met_runtime.mlx compile without a word and exit 13 at -O0
#     and -O2 (one `deinit` a value; an explicit `x.deinit()` is a move,
#     and the automatic drop does not follow it; a binding first met at
#     its `@move` in a loop's body is met anew when the body is read a
#     second time);
#   - tests/219_autodrop_reinitialize_runtime.mlx and
#     tests/399_generic_noncopy_autodrop_runtime.mlx print no diagnostic
#     (the stray MLX-E6001 at a reinitialization is gone) and exit as
#     before (2 and 13); tests/03_move.mlx is refused as before (a module's
#     variable keeps the order of the text).
#
# What is returned leads into no frame (MLX-E6011, every program):
#
#   - tests/threads/e6011_frame_returned.mlx refused at each line that says
#     so with its words, and nowhere else, at -O0 and -O2 alike;
#   - an address that comes back through 300 functions, each before the one
#     it calls, through 40 locals a loop shifts it along, and out of a table
#     of 100 addresses, refused; the same with an address that was given
#     accepted;
#   - tests/985_returned_addresses_runtime.mlx, what may be returned though
#     it is an address or was read through one, compiles without a word and
#     exits 13 at -O0 and -O2.
#
# The counts: tools/check_copies.sh counts three fixtures given by their
# arguments (the places by rule, the deinit-move, every place with its
# function and program), and takes a step of build.mlx and an item of the
# identity list from their lists, a program of both once.
#
#   tests/run_ownership.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
[[ "$compiler" == /* ]] || compiler="$repo_root/$compiler"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# How many of TEXT's lines are warnings.
warnings_in() { awk '/: warning: MLX-W/ { n++ } END { print n + 0 }' <<< "$1"; }

# warned NAME PLACE MESSAGE [PLACE MESSAGE ...]: tests/threads/NAME.mlx
# compiles (exit status 0) with exactly these warnings, each
# `PATH:PLACE: warning: MLX-W6002: MESSAGE`, the line that counts them, and
# no error.
warned() {
    local name=$1 file=tests/threads/$1.mlx output status=0 count
    shift
    count=$(($# / 2))
    output=$("$compiler" --quiet "$file" -o "$work/$name" 2>&1) || status=$?
    if [[ $status -ne 0 ]]; then
        fail "$name: the compiler exited $status (warnings do not refuse a program): $output"
        return
    fi
    local good=1
    while [[ $# -gt 0 ]]; do
        if [[ "$output" != *"$file:$1: warning: MLX-W6002: $2"* ]]; then
            fail "$name: no '$1: warning: MLX-W6002: $2' in: $output"
            good=0
        fi
        shift 2
    done
    if [[ $(warnings_in "$output") -ne $count ]]; then
        fail "$name: $(warnings_in "$output") warnings, not $count: $output"
        good=0
    fi
    if [[ "$output" != *"warnings: $count (W6002: $count)"* ]]; then
        fail "$name: no line 'warnings: $count (W6002: $count)' in: $output"
        good=0
    fi
    if [[ "$output" == *": error: "* || "$output" == *": help: "* ]]; then
        fail "$name: an error, or a help line with --quiet: $output"
        good=0
    fi
    if [[ $good -eq 1 ]]; then pass "$name: $count warnings (MLX-W6002), each with its place and message, exit status 0"; fi
}

# ---------------------------------------------------------------------------
# The warning channel.
channel=tests/threads/warning_channel.mlx
status=0
output=$("$compiler" "$channel" -o "$work/channel" 2>&1) || status=$?
if [[ $status -eq 0 \
    && "$output" == *"$channel:21:18: warning: MLX-W6002: a non-copyable value is copied through a pointer"* \
    && "$output" == *"$channel:21:18: help: pass the pointer, or take the value out with a method of its owner"* \
    && "$output" == *"$channel:21:35: warning: MLX-W6002: "* \
    && "$output" == *$'\n'"warnings: 2 (W6002: 2)"$'\n'* ]]; then
    pass "warning_channel: exit status 0, two warnings with their help lines, 'warnings: 2 (W6002: 2)'"
else
    fail "warning_channel: exit $status, or a line is missing: $(grep -v '^\[mlx4' <<< "$output" || true)"
fi
status=0
"$work/channel" || status=$?
if [[ $status -eq 13 ]]; then pass "warning_channel: its program exits 13"; else fail "warning_channel: its program exited $status"; fi
status=0
quiet=$("$compiler" --quiet "$channel" -o "$work/channel" 2>&1) || status=$?
expected="$channel:21:18: warning: MLX-W6002: a non-copyable value is copied through a pointer: \`p.*\` is not moved out of what \`p\` points to
$channel:21:35: warning: MLX-W6002: a non-copyable value is copied through a pointer: \`p.*\` is not moved out of what \`p\` points to
warnings: 2 (W6002: 2)"
if [[ $status -eq 0 && "$quiet" == "$expected" ]]; then
    pass "warning_channel --quiet: the warnings' first lines and the count, nothing else"
else
    fail "warning_channel --quiet: exit $status, output: $quiet"
fi
# A program without warnings has no count.
status=0
output=$("$compiler" --quiet tests/threads/drop_once_runtime.mlx -o "$work/silent" 2>&1) || status=$?
if [[ $status -eq 0 && -z "$output" ]]; then
    pass "a program without warnings: no line at all with --quiet"
else
    fail "drop_once_runtime --quiet: exit $status, output: $output"
fi
# Each place with its rule and its function.
status=0
report=$("$compiler" --quiet --report=ownership "$channel" 2> /dev/null) || status=$?
expected="W6002 copy $channel:21:18 twice
W6002 copy $channel:21:35 twice"
if [[ $status -eq 0 && "$report" == "$expected" ]]; then
    pass "--report=ownership: each warning's rule, place and function"
else
    fail "--report=ownership of warning_channel: exit $status, output: $report"
fi
status=0
report=$("$compiler" --quiet --report=ownership tests/threads/drop_once_runtime.mlx 2> /dev/null) || status=$?
if [[ $status -eq 0 && "$report" == *"deinit-move tests/threads/drop_once_runtime.mlx:"*" early"* && "$report" != *"W6002"* ]]; then
    pass "--report=ownership: an explicit deinit on a whole local is listed as a move, with its function"
else
    fail "--report=ownership of drop_once_runtime: exit $status, output: $report"
fi
status=0
report=$("$compiler" --quiet --report=ownership tests/threads/e6002_explicit_deinit.mlx 2> /dev/null) || status=$?
if [[ $status -eq 0 && $(awk '$1 == "W6002" && $2 == "deinit" { n++ } END { print n + 0 }' <<< "$report") -ge 10 && "$report" == *"W6002 moved "* && "$report" == *"W6002 loop "* ]]; then
    pass "--report=ownership: the rules of e6002_explicit_deinit by name (deinit, moved, loop)"
else
    fail "--report=ownership of e6002_explicit_deinit: exit $status, output: $report"
fi

# `mlx build`: a step's warnings, and the same lines from the result cache.
make_tree() {
    local tree=$1
    mkdir -p "$tree/src"
    ln -s "$repo_root/std" "$tree/std"
    ln -s "$repo_root/compiler" "$tree/compiler"
    cp "$channel" "$tree/src/warned.mlx"
    echo 'fn main() -> u8 { return 13 }' > "$tree/src/plain.mlx"
    cat > "$tree/build.mlx" <<'EOF_MLX'
const Build = @import("std.build")

pub fn package() -> Build.Package {
    return Build.Package.{ .name = "warned", .version = "1.0.0", .description = "a step that warns and one that does not" }
}

pub fn build(b: *Build.Builder) -> void {
    const all = Build.group(b, "all", "both programs")
    Build.add(b, all, Build.program(b, "warned", "src/warned.mlx"))
    Build.add(b, all, Build.program(b, "plain", "src/plain.mlx"))
    Build.byDefault(b, all)
}
EOF_MLX
}
# The lines of a build's output from `warned NAME:` to the count.
shown() { awk '/^warned / { on = 1 } on { print } /^warnings: / { on = 0 }' "$1"; }
export MLX_BUILD_CACHE="$work/cache"
unset MLX_BUILD_CACHE_SIZE
make_tree "$work/a"
make_tree "$work/b"
expected="warned warned:
src/warned.mlx:21:18: warning: MLX-W6002: a non-copyable value is copied through a pointer: \`p.*\` is not moved out of what \`p\` points to
src/warned.mlx:21:35: warning: MLX-W6002: a non-copyable value is copied through a pointer: \`p.*\` is not moved out of what \`p\` points to
warnings: 2 (W6002: 2)"
status=0
(cd "$work/a" && "$compiler" build -j 2) > "$work/a.log" 2>&1 || status=$?
if [[ $status -eq 0 && "$(shown "$work/a.log")" == "$expected" ]] && grep -q '^mlx build: 2 built' "$work/a.log"; then
    pass "mlx build: the step that warns succeeds and shows its warnings under its name"
else
    fail "mlx build: exit $status, output: $(cat "$work/a.log")"
fi
status=0
"$work/a/mlx-out/bin/warned" || status=$?
if [[ $status -eq 13 ]]; then pass "mlx build: the warned step's program exits 13"; else fail "mlx build: the warned step's program exited $status"; fi
entry=$(grep -l '^warnings$' -r "$work/cache/entries" 2> /dev/null || true)
if [[ -n "$entry" && $(wc -l <<< "$entry") -eq 1 ]] && [[ "$(sed -n '/^warnings$/,$p' "$entry" | tail -n +2)" == "$(tail -n +2 <<< "$expected")" ]]; then
    pass "mlx build: the warned step's entry of the result cache keeps its warning lines, the other entries none"
else
    fail "mlx build: the result cache's entries with warnings: '$entry'"
fi
status=0
(cd "$work/b" && "$compiler" build -j 2) > "$work/b.log" 2>&1 || status=$?
if [[ $status -eq 0 && "$(shown "$work/b.log")" == "$expected" ]] && grep -q 'cached warned$' "$work/b.log" && grep -q '^mlx build: 0 built, 2 cached' "$work/b.log"; then
    pass "mlx build in a second tree: the step is taken from the cache and shows the same lines"
else
    fail "mlx build in a second tree: exit $status, output: $(cat "$work/b.log")"
fi
if [[ "$(cat "$work/b/mlx-out/build/logs/warned.log" 2> /dev/null)" == "$(tail -n +2 <<< "$expected")" && ! -e "$work/b/mlx-out/build/logs/plain.log" ]]; then
    pass "mlx build in a second tree: the cached step's log is its warnings, the other step has none"
else
    fail "mlx build in a second tree: the logs: $(ls "$work/b/mlx-out/build/logs" 2>&1)"
fi
status=0
(cd "$work/b" && "$compiler" build -j 2) > "$work/b2.log" 2>&1 || status=$?
if [[ $status -eq 0 && -z "$(shown "$work/b2.log")" ]] && grep -q 'all 2 steps current' "$work/b2.log"; then
    pass "mlx build again: the steps are current, and say nothing"
else
    fail "mlx build again: exit $status, output: $(cat "$work/b2.log")"
fi
status=0
(cd "$work/b" && "$compiler" build -j 2 --verbose) > "$work/b3.log" 2>&1 || status=$?
if [[ $status -eq 0 && "$(shown "$work/b3.log")" == "$expected" ]]; then
    pass "mlx build --verbose: a current step's warnings are shown again"
else
    fail "mlx build --verbose: exit $status, output: $(cat "$work/b3.log")"
fi
unset MLX_BUILD_CACHE

# ---------------------------------------------------------------------------
# The copy rule.
copy='non-copyable value requires @move'
warned e6002_argument 19:18 "$copy" 20:18 "$copy"
through='a non-copyable value is copied through a pointer: `p.*` is not moved out of what `p` points to'
warned e6002_deref 19:22 "$through" 20:18 "$through"
element='an element of a non-copyable type is copied: an element is not moved out of its array'
warned e6002_index 18:19 "$element" 19:19 "$element"
warned e6002_assign_literal \
    22:17 "$copy" \
    22:9 '`other` still holds a value: call `other.deinit()` or move it first' \
    23:30 "$copy" 24:32 "$copy" 24:35 "$copy" \
    26:19 'a field of a non-copyable type is copied: a field is not moved out of its owner'
member='a field of a non-copyable type is copied: a field is not moved out of its owner'
warned e6002_field_builtin 19:19 "$member" 20:30 "$member" 20:56 "$member" 23:45 "$member"
payload='the payload of an optional of a non-copyable type is copied'
warned e6002_optional_payload 21:19 "$payload" 22:19 "$payload"
receiver='`consume` takes `self` by value: the receiver is copied'
warned e6002_receiver_by_value 17:11 "$receiver" 18:11 "$receiver"
each='`for o in` binds each element of a non-copyable type by value: a copy'
warned e6002_for_by_value 21:13 "$each" 24:13 "$each"

# The drop rule.
pointer='`deinit` is called through a pointer: the owner'"'"'s binding still holds the value, and its automatic drop runs `deinit` again'
field='`deinit` is called on the field `inner` outside its owner'"'"'s `deinit`: the field is dropped again with its owner'
warned e6002_explicit_deinit \
    23:50 "$field" \
    27:22 'the field `inner` is dropped a second time in this `deinit`' \
    37:11 '`deinit` is called by its qualified name: an explicit drop is written `binding.deinit()`, which moves the binding' \
    38:21 '`deinit` is named as a function value: an explicit drop is written `binding.deinit()`, which moves the binding' \
    41:9 "$pointer" 42:7 "$pointer" 43:10 "$pointer" \
    46:16 'use of moved value' \
    48:13 '`d.deinit()` in a `defer`: the value is dropped when its scope ends anyway, and this runs its `deinit` a second time' \
    52:11 '`l` is moved inside a loop: the next iteration would move it again' \
    57:13 "$field" \
    60:12 '`deinit` is called on an element: nothing keeps the element from being used or dropped again' \
    62:12 '`shared.deinit()` on a value that is no local binding: nothing keeps it from being used or dropped again'
warned e6002_unbound_result \
    48:9 'the result of `lock` has a `deinit`: bind it' \
    49:5 'the result of `make` has a `deinit`: bind it' \
    50:9 'the result of `pair` has a `deinit`: bind it' \
    51:19 'the result of `open` has a `deinit`: bind it' \
    52:18 'an error union of a value with a `deinit` is bound: take the value with `try`'
warned e6002_assign_over_live \
    27:13 '`o` still holds a value: call `o.deinit()` or move it first' \
    31:9 '`live` still holds a value: call `live.deinit()` or move it first'
# A type's own `deinit` is the method its automatic drop runs, nothing
# else that is named `deinit`.
warned e6002_deinit_not_own 30:29 "$field" 35:20 "$field"
# The fields it drops, for each path.
warned e6002_field_by_path 56:22 'the field `inner` is dropped a second time in this `deinit`'
# An explicit `deinit` at two places of a loop: no place is a move, and
# the program runs as it did.
warned e6002_deinit_twice_in_loop 22:43 '`o` is moved inside a loop: the next iteration would move it again'
status=0
output=$("$compiler" --quiet --report=ownership tests/threads/e6002_deinit_twice_in_loop.mlx 2>/dev/null) || status=$?
if [[ $status -eq 0 && "$output" == "W6002 loop tests/threads/e6002_deinit_twice_in_loop.mlx:22:43 run" ]]; then
    pass "e6002_deinit_twice_in_loop: the report lists the warning and no deinit-move"
else
    fail "e6002_deinit_twice_in_loop: the report (exit $status): $output"
fi
status=0
"$work/e6002_deinit_twice_in_loop" || status=$?
if [[ $status -eq 3 ]]; then
    pass "e6002_deinit_twice_in_loop: its program exits 3, as before the rule"
else
    fail "e6002_deinit_twice_in_loop: its program exited $status, not 3"
fi
# The walk's limit is said, once a function.
warned e6002_binding_limit 115:9 'this function holds more than 96 non-copyable bindings at once: the ownership rules do not follow `o96` and what is declared after it'

# The move states.
warned e6001_move_in_loop 21:15 '`o` is moved inside a loop: the next iteration would move it again'
warned e6001_conditional_reinit 22:16 '`o` is moved on one path only'
warned e6001_try_after_move \
    24:20 '`o` would be lost if this `try` returns; bind the fallible value first' \
    25:19 'the value made before it would be lost if this `try` returns; bind the fallible value first'
warned e6001_defer_uses_moved \
    22:11 '`o` is used by a `defer` that runs after this move' \
    27:17 '`o` is moved in a `defer` body, which runs on several exits'
# What the order of the text refused before is refused still, with the
# path's message.
status=0
output=$("$compiler" --quiet tests/threads/e6001_move_in_and.mlx -o "$work/and" 2>&1) || status=$?
if [[ $status -ne 0 \
    && "$output" == *'e6001_move_in_and.mlx:22:18: error: MLX-E6001: `o` is moved on one path only'* \
    && "$output" == *'e6001_move_in_and.mlx:21:19: note: value moved here'* \
    && "$output" != *"warning:"* ]]; then
    pass "e6001_move_in_and: refused with MLX-E6001, 'moved on one path only', and where it was moved"
else
    fail "e6001_move_in_and: exit $status, output: $output"
fi
# refused_as CODE NAME WARNINGS PLACE MESSAGE [PLACE MESSAGE ...]:
# tests/threads/NAME.mlx is refused (exit status not 0) with exactly these
# errors of MLX-CODE, each `PATH:PLACE: error: MLX-CODE: MESSAGE`, and
# WARNINGS warnings beside them. refused: with MLX-E6001.
refused() { refused_as E6001 "$@"; }
refused_as() {
    local code=$1 name=$2 warnings=$3 file=tests/threads/$2.mlx output status=0 count errors
    shift 3
    count=$(($# / 2))
    output=$("$compiler" --quiet "$file" -o "$work/$name" 2>&1) || status=$?
    if [[ $status -eq 0 ]]; then
        fail "$name: the compiler accepted it: $output"
        return
    fi
    local good=1
    while [[ $# -gt 0 ]]; do
        if [[ "$output" != *"$file:$1: error: MLX-$code: $2"* ]]; then
            fail "$name: no '$1: error: MLX-$code: $2' in: $output"
            good=0
        fi
        shift 2
    done
    errors=$(awk -v said=": error: MLX-$code: " 'index($0, said) { n++ } END { print n + 0 }' <<< "$output")
    if [[ $errors -ne $count ]]; then
        fail "$name: $errors MLX-$code errors, not $count: $output"
        good=0
    fi
    if [[ $(warnings_in "$output") -ne $warnings ]]; then
        fail "$name: $(warnings_in "$output") warnings, not $warnings: $output"
        good=0
    fi
    if [[ $good -eq 1 ]]; then pass "$name: refused with $count MLX-$code errors, each with its place and message, beside $warnings warnings"; fi
}
# A move the rules warn of (inside a loop, in a `defer` body) is still a
# move for what follows it in the text.
once='`o` is moved on one path only'
refused e6001_after_loop_move 4 28:12 "$once" 42:12 "$once" 49:12 "$once" 59:16 "$once"
refused e6001_after_defer_move 4 26:12 'use of moved value' 33:16 'use of moved value' 39:16 'use of moved value'
# The bodies of generic functions, read once for each instance; and in a
# compile that does not read them (--raw-boundary=count) the warning that
# one with a value of one owner is not checked, listed with its function.
refused e6001_generic_double_move 0 18:16 'use of moved value' 23:17 'use of moved value' 28:26 'use of moved value' 35:24 'use of moved value'
refused_as E6002 e6002_generic_copy 0 17:19 'non-copyable value requires @move' 25:12 'a non-copyable value is copied through a pointer'
unread=' is not checked for moves and copies in this compile: with this instance'"'"'s types it handles a value of `Owner`, which has one owner'
generic=tests/threads/w6002_generic_unread.mlx
status=0
output=$("$compiler" --quiet --raw-boundary=count "$generic" -o "$work/unread" 2>&1) || status=$?
expected="$generic:13:4: warning: MLX-W6002: the body of \`pass\`$unread
$generic:14:4: warning: MLX-W6002: the body of \`numberOf\`$unread
warnings: 2 (W6002: 2)"
if [[ $status -eq 0 && "$output" == "$expected" ]]; then
    pass "w6002_generic_unread --raw-boundary=count: MLX-W6002 at each generic function whose body handles an owner and is not read"
else
    fail "w6002_generic_unread --raw-boundary=count: exit $status, output: $output"
fi
status=0
output=$("$compiler" --quiet --raw-boundary=count --report=ownership "$generic" 2> /dev/null) || status=$?
if [[ $status -eq 0 && "$output" == "W6002 generic $generic:13:4 pass
W6002 generic $generic:14:4 numberOf" ]]; then
    pass "--report=ownership --raw-boundary=count: the rule \`generic\` with its functions"
else
    fail "--report=ownership --raw-boundary=count of w6002_generic_unread: exit $status, output: $output"
fi
status=0
output=$("$compiler" --quiet --report=ownership tests/threads/w6002_generic_body.mlx 2> /dev/null) || status=$?
if [[ $status -eq 0 && "$output" == "W6002 loop tests/threads/w6002_generic_body.mlx:15:15 eat
W6002 copy tests/threads/w6002_generic_body.mlx:21:58 twice" ]]; then
    pass "--report=ownership: the places in a generic function's body and in a late instance's method, with their functions"
else
    fail "--report=ownership of w6002_generic_body: exit $status, output: $output"
fi
status=0
output=$("$compiler" --quiet tests/03_move.mlx -o "$work/move" 2>&1) || status=$?
if [[ $status -ne 0 && "$output" == *'tests/03_move.mlx:5:13: error: MLX-E6001: use of moved value'* ]]; then
    pass "tests/03_move: a module's variable used after its move is refused as before (MLX-E6001)"
else
    fail "tests/03_move: exit $status, output: $output"
fi

# Sema's "inside unsafe" bit.
bitcast='`@bitCast` from or to a non-copyable type outside unsafe: it makes a second owner of the value, or takes one apart'
warned e6002_bitcast_outside_unsafe 13:13 "$bitcast" 17:13 "$bitcast"

# ---------------------------------------------------------------------------
# What the rules accept: no diagnostic, and one deinit a value.
# silent NAME FILE EXIT [LEVEL]: FILE compiles without a word and its
# program exits EXIT.
silent() {
    local name=$1 file=$2 wanted=$3 level=${4:--O2} output status=0
    output=$("$compiler" --quiet "$level" "$file" -o "$work/$name$level" 2>&1) || status=$?
    if [[ $status -ne 0 || -n "$output" ]]; then
        fail "$name $level: the compiler exited $status and said: $output"
        return
    fi
    "$work/$name$level" || status=$?
    if [[ $status -eq $wanted ]]; then
        pass "$name $level: no diagnostic, exits $wanted"
    else
        fail "$name $level exited $status, not $wanted"
    fi
}
for level in -O0 -O2; do
    silent move_branches_runtime tests/threads/move_branches_runtime.mlx 13 "$level"
    silent drop_once_runtime tests/threads/drop_once_runtime.mlx 13 "$level"
    silent move_first_met_runtime tests/threads/move_first_met_runtime.mlx 13 "$level"
    silent generic_plain_instance_runtime tests/threads/generic_plain_instance_runtime.mlx 13 "$level"
    silent w6002_generic_unread "$generic" 13 "$level"
done
# ---------------------------------------------------------------------------
# What is returned leads into no frame.
frames=tests/threads/e6011_frame_returned.mlx
for level in -O0 -O2; do
    silent 985_returned_addresses_runtime tests/985_returned_addresses_runtime.mlx 13 "$level"
    status=0
    output=$("$compiler" --quiet "$level" "$frames" -o "$work/frames" 2>&1) || status=$?
    wanted=0
    missing=""
    while IFS=: read -r line rest; do
        wanted=$((wanted + 1))
        words=${rest#*// expect }
        said=$(grep -E "^$frames:$line:[0-9]+: error: " <<< "$output" || true)
        [[ "$said" == *"error: $words"* ]] || missing+=" $line"
    done < <(grep -n '// expect MLX-E6011' "$frames")
    said=$(grep -c ': error: ' <<< "$output" || true)
    if [[ $status -eq 10 && -z "$missing" && $wanted -gt 0 && $said -eq $wanted ]]; then
        pass "e6011_frame_returned $level: refused at its $wanted places and nowhere else"
    else
        fail "e6011_frame_returned $level: exit $status, $said errors for $wanted places, not as written at lines:$missing"
    fi
done
# (The programs are made here: their length is what they are about.)
long_returns() { # the address that is returned in the end
    local index
    echo "fn passed0(given: *const u64, n: u64) -> *const u64 { return passed1(given, n) }"
    for ((index = 1; index < 300; index++)); do echo "fn passed$index(given: *const u64, n: u64) -> *const u64 { return passed$((index + 1))(given, n) }"; done
    echo "fn passed300(given: *const u64, n: u64) -> *const u64 { return given }"
    echo "fn passed(given: *const u64, n: u64) -> *const u64 {"
    echo "    const x = n + 1"
    echo "    return if x == 0 { given } else { passed0($1, x) }"
    echo "}"
    echo "fn shifted(given: *const u64, n: u64) -> *const u64 {"
    echo "    const x = n + 1"
    for ((index = 0; index < 40; index++)); do echo "    var v$index: *const u64 = given"; done
    echo "    for i in 0..n {"
    for ((index = 0; index < 39; index++)); do echo "        v$index = v$((index + 1))"; done
    echo "        v39 = $1"
    echo "    }"
    echo "    return if x == 0 { given } else { v0 }"
    echo "}"
    echo "fn tabled(given: *const u64, n: u64) -> *const u64 {"
    echo "    const x = n + 1"
    echo "    var table: [100]*const u64 = undefined"
    for ((index = 0; index < 99; index++)); do
        echo "    var a$index: u64 = $index"
        echo "    table[$index] = &a$index"
    done
    echo "    table[99] = $1"
    echo "    return if x == 0 { given } else { table[99] }"
    echo "}"
    echo "pub fn main() -> u8 {"
    echo "    const seven: u64 = 7"
    echo "    const got = passed(&seven, 50).* + shifted(&seven, 50).* + tabled(&seven, 50).*"
    echo "    return if got == 21 { 13 } else { 1 }"
    echo "}"
}
long_returns "&x" > "$work/long_returns.mlx"
long_returns "given" > "$work/long_returns_given.mlx"
for level in -O0 -O2; do
    status=0
    output=$("$compiler" --quiet "$level" "$work/long_returns.mlx" -o "$work/frames" 2>&1) || status=$?
    said=$(grep -c ': error: MLX-E6011: what is returned leads to `x`,' <<< "$output" || true)
    if [[ $status -eq 10 && $said -eq 3 ]]; then
        pass "long_returns $level: refused at its three places"
    else
        fail "long_returns $level: exit $status, $said errors for three places: $output"
    fi
    silent long_returns_given "$work/long_returns_given.mlx" 13 "$level"
done
silent 219_autodrop_reinitialize_runtime tests/219_autodrop_reinitialize_runtime.mlx 2
silent 399_generic_noncopy_autodrop_runtime tests/399_generic_noncopy_autodrop_runtime.mlx 13

# ---------------------------------------------------------------------------
# The counts: tools/check_copies.sh over programs given by their
# arguments, and over the lists (build.mlx's steps from a dry run, the
# identity list's items by their names, a program of both once).
status=0
output=$(tools/check_copies.sh --compiler "$compiler" --sites "$work/sites" \
    --program tests/threads/warning_channel.mlx --program "-O2 tests/threads/drop_once_runtime.mlx" \
    --program tests/threads/e6002_assign_over_live.mlx 2>&1) || status=$?
if [[ $status -eq 0 \
    && "$output" == *"by program (3 programs, "* \
    && "$output" == *"Places, each counted once: 4 (the sum over the programs is 4)."* \
    && "$(grep -c '^    copy  *2$' <<< "$output")" -eq 1 \
    && "$(grep -c '^    assign  *2$' <<< "$output")" -eq 1 \
    && "$output" == *"taken as moves, where the program changes (K7 (a)): 1 places"* \
    && "$output" == *"    tests/threads/drop_once_runtime.mlx:50:7  early"* \
    && "$output" != *"For tools/check_threads_identity.sh"* \
    && "$(cat "$work/sites")" == *$'W6002 copy\ttests/threads/warning_channel.mlx:21:18\ttwice\tprogram/tests/threads/warning_channel.mlx'* \
    && "$(cat "$work/sites")" == *$'deinit-move\ttests/threads/drop_once_runtime.mlx:50:7\tearly\tprogram/tests/threads/drop_once_runtime.mlx'* ]]; then
    pass "check_copies.sh --program: 4 places by rule, the deinit-move, every place with its function and program"
else
    fail "check_copies.sh --program: exit $status, output: $output"
fi
status=0
output=$(tools/check_copies.sh --compiler "$compiler" build/tar host/mlx-ar build/mlx-ar 2>&1) || status=$?
if [[ $status -eq 0 && "$output" == *"by program (2 programs, "* && "$output" == *"2 programs with nothing to change and no deinit-move."* ]]; then
    pass "check_copies.sh: a step of build.mlx and an item of the identity list, a program of both lists once"
else
    fail "check_copies.sh over the lists: exit $status, output: $output"
fi

if [[ $failures -ne 0 ]]; then
    echo "run_ownership.sh: $failures failed"
    exit 1
fi
echo "run_ownership.sh: all passed"
