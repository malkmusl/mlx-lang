#!/usr/bin/env bash
# Smart Threads step L4 (docs/internals/threads/SMART-THREADS.md, step 17;
# spec/00-language/ownership.xml, "Borrows"; spec/04-stdlib/owned.xml):
# borrows, and the owners std.owned.Box and std.owned.List.
#
# What a borrow may not do, each refused with its code, at its line, with
# its message, and nothing else of the two codes in the file (the
# functions of each fixture that keep to the rules are accepted):
#
#   - MLX-E6008, what a borrow came from stands still and is used only as
#     `const`: tests/threads/e6008_move_while_borrowed.mlx (a move, and an
#     explicit `deinit`, of an owner a view of which is in scope),
#     e6008_mutate_while_borrowed.mlx (a list grown or cleared under a
#     view; a change of a borrow under a borrow made from it),
#     e6008_through_other_borrow.mlx (a change through one borrow under
#     another borrow of the same owner), e6008_reading_call.mlx (a change
#     of what a call made: of a guard under its data's view, and of a value
#     the call made from an owner given to be changed), e6008_same_call.mlx (two borrows
#     of one owner in one argument list or one literal, one of them
#     mutable; a borrow beside a move), e6008_two_mutable.mlx (a second
#     mutable view), e6008_change_by_value.mlx (an owner changed through a
#     value that holds its mutable address), e6008_given_back.mlx (a
#     borrow given back over a `defer` or a drop that changes its owner),
#     e6008_owned_elements.mlx (an `@owned` address that is an element, a
#     tuple's part or a field `@field` names)
#     and e6008_block_same_call.mlx and e6008_block_same_call_ancestors.mlx
#     (a sequential block that changes an owner another argument of its
#     call borrows, by its name and through borrows of it);
#   - MLX-E6007, a borrow is bound where it is declared:
#     e6007_assign_borrow.mlx (assigned to a local, an element, a field, a
#     module's variable), e6007_owner_from_borrow.mlx (a member of an
#     owner's literal), e6007_launder_array.mlx (through a local array and
#     a slice of it into a module's variable),
#     e6007_owner_wraps_borrow.mlx (an owner made by a call that was given
#     a borrow, then moved or returned), e6007_dropped_at_end.mlx (a view
#     returned, or given out of a loop, past the drop of the guard or the
#     parameter it was made through);
#   - MLX-E6007 at a call, decided on the lowered program
#     (ir/thread_check.mlx on ir/escape.mlx's facts):
#     e6007_borrow_escapes_call.mlx (the callee stores its parameter in a
#     module's variable, hands it to a function that does, stores it
#     through another parameter), e6007_generic_instance.mlx (one
#     instance of a generic function keeps a borrow, another keeps a
#     number), e6007_borrow_as_number.mlx (an address the callee makes
#     a number and then stores) and e6007_inlined_call.mlx (a callee that
#     would be expanded in place of its call);
#   - both, in the bodies only the lowering types: e6008_generic_body.mlx,
#     e6008_generic_taken.mlx, e6007_generic_body.mlx and e6007_generic_body_call.mlx (the
#     instances of generic functions, the methods of generic types only
#     they name);
#   - MLX-E6007 for a function with more borrows and owners than the walk
#     follows, written here.
#
# What it may do: tests/threads/owned_box_runtime.mlx,
# borrow_binding_runtime.mlx, borrow_numbers_runtime.mlx (a callee that
# keeps numbers it read through a borrow), borrow_plain_copies_runtime.mlx
# (one that keeps structs of numbers and bytes it copied out of one; what
# is an address after all is in e6007_plain_copies.mlx),
# borrow_generic_runtime.mlx
# (the instances of generic functions), borrow_pruned_runtime.mlx (what
# an instance does not take of its function), borrow_members_runtime.mlx
# (the ways a generic function's body names a field, which the lowering
# alone read before), borrow_reading_call_runtime.mlx (the guards of one
# struct's mutexes, changed beside each other), borrow_guard_runtime.mlx
# (a borrow that is not copied, passed and returned with `@move`) and
# optional_payload_address_runtime.mlx (a view of an owner in an
# optional: `next.?.get()`), borrow_return_through_byvalue_param_runtime.mlx
# (a result reached through an address in a parameter given by value),
# statement_head_view_runtime.mlx and index_view_const_runtime.mlx (the
# view a statement's head or an index holds, beside what may stand beside
# it), union_from_borrow_scoped_runtime.mlx,
# move_container_of_owners_runtime.mlx (an array, an optional or an error
# union of owners, moved) and borrow_plain_context_runtime.mlx (an owner
# changed through a plain struct that holds its address) compile without a
# word and exit 13 at -O0 and -O2.
#
# Fixtures that say themselves what they expect: at the end of a line of
# tests/threads/NAME.mlx,
#
#     // expect MLX-E6008: words
#
# is the one error of the codes MLX-E6001, E6002, E6007 and E6008 the
# compiler says at that line, whose message contains `words`; at every
# other line it says none:
#
#   - e6007_return_byvalue_param.mlx: a view given back of what a parameter
#     given by value holds, in every shape that holds it;
#   - e6008_for_operand_changed.mlx: a list changed in the body of the
#     `for` that goes over its view;
#   - e6008_operand_changed.mlx: an owner changed or moved by one operand
#     of an expression in which another borrows it (an index, a slice, an
#     assignment, an operator, arguments, literals, an atomic);
#   - e6008_owner_array_element_viewed.mlx, e6008_union_from_borrow.mlx,
#     e6007_part_of_borrow.mlx: views through elements, payloads and parts;
#   - e6002_container_of_owners.mlx: an array, an optional, an error union
#     or a tuple of owners copied;
#   - e6008_plain_context.mlx, e6008_plain_context_generic.mlx: an owner
#     changed through a plain struct that holds its address, however many
#     `const` steps lie between, in plain bodies and in instances.
#
# And tests/threads/borrow_probes.txt: small programs that try to get past
# the rules, one shape each, every one refused with the codes written for
# it, or run with its owners' drops counted. In the same form
# tests/threads/view_probes.txt: what a task reads of its parent's owned
# data (Smart Threads step 28).
#
# The call rule by itself, on a program made by hand, instruction by
# instruction (tests/threads/borrow_arguments_lir.mlx, exits 13): what a
# function keeps of a parameter, what it only hands back, and what the
# thread check says of a marked argument given to each. It needs no class
# qualifier and runs with every compiler that has the check.
#
# The rules of a function's body by themselves, told by hand what the walk
# over a typed body will tell them (tests/threads/borrow_rules_model.mlx
# on compiler/selfhost/sema/borrows.mlx, exits 13): each scene is a
# function of the fixtures above with the words expected for it, and the
# table of marked arguments the lowering reads.
#
# A fixture that needs what the compiler does not have yet is not run
# until it does, and is listed as waiting, with what it waits for: the
# class qualifiers and std.shared (step 16, L3); step 16's coercions into
# a class (a string literal and a module constant's address as
# `@immutable`, the address of a `@shared` place as a `@shared` address);
# the walk over a function's typed body that tells sema/borrows.mlx what
# it meets (this step's own, sema/borrow_walk.mlx); the block literal
# (step 20, L5). A refused fixture that waits for the walk alone is compiled all the
# same and must be a valid program apart from the rule it breaks. The
# script's last line counts what waits.
#
#   tests/run_borrows.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q), and after it
# the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
[[ "$compiler" == /* ]] || compiler="$repo_root/$compiler"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0
waiting=0
t=tests/threads

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }
waits() { echo "WAIT $1"; waiting=$((waiting + 1)); }

# What the compiler has of the steps this one stands on.
cat > "$work/classes.mlx" <<'EOF_MLX'
const shared = @import("std.shared")
const Probe = @sealed(@noncopy(struct) {
    word: @shared(u64)
    view: @immutable([]const u8)
})
pub fn main() -> u8 { return 0 }
EOF_MLX
has_classes=0
if "$compiler" --quiet "$work/classes.mlx" -o "$work/classes" > /dev/null 2>&1 && [[ -f std/src/owned.mlx ]]; then has_classes=1; fi
cat > "$work/blocks.mlx" <<'EOF_MLX'
fn twice(body: @Block(fn(u64) -> void)) -> void {
    body(1)
    body(2)
}
var total: u64 = 0
pub fn main() -> u8 {
    twice(|n| { total += n })
    return 0
}
EOF_MLX
has_blocks=0
if "$compiler" --quiet "$work/blocks.mlx" -o "$work/blocks" > /dev/null 2>&1; then has_blocks=1; fi
cat > "$work/coercions.mlx" <<'EOF_MLX'
const LIMIT: u64 = 40
fn text(view: @immutable([]const u8)) -> usize { return view.length }
fn word(limit: @immutable(*const u64)) -> u64 { return limit.* }
fn bump(counter: @shared(*u64)) -> void {}
pub fn main() -> u8 {
    var hits: @shared(u64) = 0
    bump(&hits)
    return @intCast(u8, text("abc") + word(&LIMIT) - 43)
}
EOF_MLX
has_coercions=0
if "$compiler" --quiet "$work/coercions.mlx" -o "$work/coercions" > /dev/null 2>&1; then has_coercions=1; fi
cat > "$work/walk.mlx" <<'EOF_MLX'
const shared = @import("std.shared")
const owned = @import("std.owned")
fn run() -> !void {
    var list = owned.List(u64).init(shared.heap)
    try list.append(1)
    const v = list.items()
    try list.append(2)
    if v.length == 0 { return }
}
pub fn main() -> u8 {
    @discardError(run())
    return 0
}
EOF_MLX
has_walk=0
if [[ $has_classes -eq 1 ]]; then
    # (Refused, so its status says nothing.)
    walked=$("$compiler" --quiet "$work/walk.mlx" -o "$work/walk" 2>&1) || true
    if grep -q 'MLX-E6008' <<< "$walked"; then has_walk=1; fi
fi
needs_classes='step 16 (L3): the class qualifiers, std.shared; then std.owned'
needs_coercions="step 16 (L3): the coercions into a class (LANG 3.6: a string literal and a module constant's address as @immutable; the address of a @shared place as a @shared address)"
needs_walk='step 17 (L4): the walk over a typed body that calls sema/borrows.mlx'
needs_blocks='step 20 (L5): the block literal'

# What of NEEDS (a list with commas: classes, coercions, walk, blocks,
# nothing) the compiler lacks, as the reasons to wait; empty when nothing.
missing() {
    local need joined="" reason
    local -a reasons=()
    for need in ${1//,/ }; do
        case $need in
            nothing) ;;
            classes) [[ $has_classes -eq 1 ]] || reasons+=("$needs_classes") ;;
            coercions) [[ $has_coercions -eq 1 ]] || reasons+=("$needs_coercions") ;;
            walk) [[ $has_walk -eq 1 ]] || reasons+=("$needs_walk") ;;
            blocks) [[ $has_blocks -eq 1 ]] || reasons+=("$needs_blocks") ;;
            *) echo "run_borrows.sh: unknown need '$need'" >&2; exit 2 ;;
        esac
    done
    for reason in "${reasons[@]+"${reasons[@]}"}"; do joined+="${joined:+; and }$reason"; done
    echo "$joined"
}

# The number of the one line of FILE that is TEXT.
line_of() {
    local file=$1 text=$2 found
    found=$(grep -nxF -- "$text" "$file" | cut -d: -f1)
    if [[ -z "$found" || "$found" == *$'\n'* ]]; then
        echo "run_borrows.sh: '$text' is not exactly one line of $file" >&2
        exit 2
    fi
    echo "$found"
}

# refused NEEDS NAME CODE TEXT MESSAGE [TEXT MESSAGE ...]:
# tests/threads/NAME.mlx is refused, with `PATH:LINE:COLUMN: error:
# MLX-CODE: MESSAGE` at the line that is TEXT for each pair, and with no
# other error of MLX-E6007 or MLX-E6008; and the compiler says the same at
# -O0 and at -O3. NEEDS is what the fixture needs of
# the compiler (missing): without it the fixture waits (its lines are
# looked up all the same, so that the table stays true to the files), and
# when the walk is all it waits for, it must compile without a word.
refused() {
    local needs=$1 name=$2 code=$3 file=$t/$2.mlx output status=0 count good=1 line found
    shift 3
    count=$(($# / 2))
    local -a lines=() messages=()
    while [[ $# -gt 0 ]]; do
        lines+=("$(line_of "$file" "$1")")
        messages+=("$2")
        shift 2
    done
    local lacking
    lacking=$(missing "$needs")
    if [[ "$lacking" == "$needs_walk" ]]; then
        output=$("$compiler" --quiet "$file" -o "$work/$name" 2>&1) || status=$?
        if [[ $status -ne 0 || -n "$output" ]]; then
            fail "$name is no valid program apart from the rule it breaks: the compiler exited $status and said: $output"
        else
            waits "$name ($count places, MLX-$code): $lacking (it compiles apart from that)"
        fi
        return
    fi
    if [[ -n "$lacking" ]]; then
        waits "$name ($count places, MLX-$code): $lacking"
        return
    fi
    output=$("$compiler" --quiet "$file" -o /dev/null 2>&1) || status=$?
    if [[ $status -eq 0 ]]; then
        fail "$name compiled; expected MLX-$code"
        return
    fi
    local index=0
    while [[ $index -lt $count ]]; do
        line=${lines[$index]}
        if ! grep -E "^$file:$line:[0-9]+: error: MLX-$code: " <<< "$output" | to_end grep -qF -- "error: MLX-$code: ${messages[$index]}"; then
            fail "$name: no '$file:$line: error: MLX-$code: ${messages[$index]}' in: $output"
            good=0
        fi
        index=$((index + 1))
    done
    found=$(grep -cE ': error: MLX-E600[78]: ' <<< "$output" || true)
    if [[ $found -ne $count ]]; then
        fail "$name: $found errors of MLX-E6007 and MLX-E6008, not $count: $output"
        good=0
    fi
    local level
    for level in -O0 -O3; do
        if [[ "$("$compiler" --quiet "$level" "$file" -o /dev/null 2>&1 || true)" != "$output" ]]; then
            fail "$name: the compiler says something else at $level"
            good=0
        fi
    done
    if [[ $good -eq 1 ]]; then pass "$name: refused with MLX-$code at each of its $count places, and nowhere else"; fi
}

# runs NEEDS NAME: tests/threads/NAME.mlx compiles without a word and exits
# 13, at -O0 and at -O2. NEEDS as for `refused`.
runs() {
    local needs=$1 name=$2 file=$t/$2.mlx level output status lacking
    lacking=$(missing "$needs")
    if [[ -n "$lacking" ]]; then
        waits "$name (exits 13): $lacking"
        return
    fi
    for level in -O0 -O2; do
        status=0
        output=$("$compiler" --quiet "$level" "$file" -o "$work/$name$level" 2>&1) || status=$?
        if [[ $status -ne 0 || -n "$output" ]]; then
            fail "$name $level: the compiler exited $status and said: $output"
            continue
        fi
        status=0
        "$work/$name$level" || status=$?
        if [[ $status -eq 13 ]]; then pass "$name $level: no diagnostic, exits 13"; else fail "$name $level exited $status"; fi
    done
}

# marked NEEDS NAME: tests/threads/NAME.mlx is refused as its own
# `// expect MLX-CODE: words` lines say, and the compiler says the same at
# -O0 and at -O3. NEEDS as for `refused`.
marked() {
    local needs=$1 name=$2 file=$t/$2.mlx output status=0 lacking good=1 number rest code words found count=0 level
    lacking=$(missing "$needs")
    if [[ -n "$lacking" ]]; then
        waits "$name: $lacking"
        return
    fi
    output=$("$compiler" --quiet "$file" -o /dev/null 2>&1) || status=$?
    if [[ $status -eq 0 ]]; then
        fail "$name compiled"
        return
    fi
    while IFS=: read -r number rest; do
        rest=${rest#*// expect MLX-}
        code=${rest%%:*}
        words=${rest#*: }
        count=$((count + 1))
        if ! grep -E "^$file:$number:[0-9]+: error: MLX-$code: " <<< "$output" | to_end grep -qF -- "$words"; then
            fail "$name: no '$file:$number: error: MLX-$code: $words' in: $output"
            good=0
        fi
    done < <(grep -n '// expect MLX-' "$file")
    found=$(grep -cE ': error: MLX-E(600[1278]): ' <<< "$output" || true)
    if [[ $count -eq 0 || $found -ne $count ]]; then
        fail "$name: $found errors of MLX-E6001, E6002, E6007 and E6008, not $count: $output"
        good=0
    fi
    for level in -O0 -O3; do
        if [[ "$("$compiler" --quiet "$level" "$file" -o /dev/null 2>&1 || true)" != "$output" ]]; then
            fail "$name: the compiler says something else at $level"
            good=0
        fi
    done
    if [[ $good -eq 1 ]]; then pass "$name: refused at each of its $count places, and nowhere else"; fi
}

# probes NEEDS FILE: every program of tests/threads/FILE has the verdict
# its head line has, at -O0 and at -O2.
probes() {
    local needs=$1 file=$t/$2 lacking level name wanted got output status good=0 bad=0 program
    lacking=$(missing "$needs")
    if [[ -n "$lacking" ]]; then
        waits "$2: $lacking"
        return
    fi
    mkdir -p "$work/probes"
    awk -v dir="$work/probes" '
        /^=== / {
            if (out != "") close(out)
            split(substr($0, 5), head, " [|] ")
            out = dir "/" head[1] ".mlx"
            if (head[1] in known) { print "twice " head[1]; exit 1 }
            known[head[1]] = 1
            print head[1] "\t" head[2] > (dir "/list")
            next
        }
        out == "" { next }
        $0 == "%owned" { print "const shared = @import(\"std.shared\")\nconst owned = @import(\"std.owned\")" > out; next }
        $0 == "%main" { print "pub fn main() -> u8 { return 0 }" > out; next }
        $0 == "%run" { print "pub fn main() -> u8 {\n    @discardError(run())\n    return @intCast(u8, r)\n}" > out; next }
        $0 == "%counted" {
            print "var drops: u64 = 0\nvar made: u64 = 0\nvar w: @shared(u64) = 0" > out
            print "const Owner = @sealed(@noncopy(struct) {\n    word: @shared(*const u64)" > out
            print "    pub fn init(word: @shared(*const u64)) -> Self {\n        made += 1\n        return Self.{ .word = word }\n    }" > out
            print "    fn deinit(self: *Self) -> void { drops += 1 }\n})" > out
            next
        }
        { print > out }
    ' "$file"
    program="$work/probe"
    while IFS=$'\t' read -r name wanted; do
        for level in -O0 -O2; do
            status=0
            output=$("$compiler" --quiet "$level" "$work/probes/$name.mlx" -o "$program" 2>&1) || status=$?
            if [[ $status -eq 0 && -z "$output" ]]; then
                "$program" > /dev/null 2>&1 || status=$?
                got="runs $status"
            else
                got=$(grep -oE 'MLX-[EW][0-9]+' <<< "$output" | cut -c5- | sort -u | paste -sd,)
                if [[ "$got" != E4001 ]]; then got=$(tr ',' '\n' <<< "$got" | sed '/^E4001$/d' | paste -sd,); fi
                got="refuse $got"
            fi
            if [[ "$got" == "$wanted" ]]; then
                good=$((good + 1))
            else
                fail "$2: $name $level: $got, not $wanted: $output"
                bad=$((bad + 1))
            fi
        done
    done < "$work/probes/list"
    if [[ $bad -eq 0 && $good -ne 0 ]]; then pass "$2: $((good / 2)) programs, each refused or run as written, at -O0 and -O2"; fi
}

# ---------------------------------------------------------------------------
# The call rule on a program made by hand, and the rules of a body told by
# hand.
runs nothing borrow_arguments_lir
runs nothing borrow_rules_model

# ---------------------------------------------------------------------------
# What a borrow came from stands still, and is used only as `const`.
view='a view into it, is in use'
refused classes,walk e6008_move_while_borrowed E6008 \
    '    const got = take(@move(box))' '`box` is moved while `p`, '"$view" \
    '    const taken = take(@move(box))' '`box` is moved while `q`, '"$view" \
    '    box.deinit()' '`box` is dropped while `view`, '"$view"
refused classes,walk e6008_mutate_while_borrowed E6008 \
    '    try list.append(20)' '`list` is changed while `v`, '"$view" \
    '    list.clear()' '`list` is changed while `m`, '"$view" \
    '    q.*.names.clear()' '`q` is changed while `n`, '"$view"
refused classes,walk e6008_through_other_borrow E6008 \
    '    try p.*.append(7)' '`list` is changed through `p` while `v`, '"$view" \
    '    r.*.clear()' '`list` is changed through `r` while `w`, '"$view"
# (A call given what it borrows as `const` alone makes a value that is
# changed without a change of that: borrow_reading_call_runtime.)
refused classes,walk e6008_reading_call E6008 \
    '    const again = guard.data()' '`guard` is changed while `data`, '"$view" \
    '    const value = @move(counter).into()' '`counter` is moved while `guard`, '"$view" \
    '    editor.back()' '`list` is changed through `editor` while `view`, '"$view"
twice='`list` is borrowed twice in one argument list, once to be changed'
refused classes,walk e6008_same_call E6008 \
    '    try fill(&list, list.items())' "$twice" \
    '    return last(list.items(), @move(list))' '`list` is moved in the argument list that borrows it' \
    '    const pair = Pair.{ .list = &list, .view = list.items() }' '`list` is borrowed twice in one literal, once to be changed'
refused classes,walk e6008_two_mutable E6008 \
    '    const b = list.itemsMut()' '`list` is changed while `a`, '"$view" \
    '    const m = list.itemsMut()' '`list` is changed while `view`, '"$view" \
    '    swapFirst(&list, &list)' "$twice"
refused classes,walk e6008_change_by_value E6008 \
    '    byValue(Writer.{ .list = &list })' '`list` is changed while `view`, '"$view" \
    '    byValue(writer)' '`list` is changed through `writer` while `view`, '"$view" \
    '    byAddress(&writer)' '`list` is changed through `writer` while `view`, '"$view" \
    '    byBinding(&direct)' '`list` is changed through `direct` while `view`, '"$view" \
    '    writer.end()' '`list` is changed through `writer` while `view`, '"$view" \
    '    byOptional(writer)' '`list` is changed through `writer` while `view`, '"$view" \
    '    return both(Writer.{ .list = &list }, list.items())' "$twice"
refused classes,walk e6008_given_back E6008 \
    '    return all' '`list` is changed by a `defer` that runs after this borrow of it is returned' \
    '        return view[1..]' '`list` is changed by a `defer` that runs after this borrow of it is returned' \
    '    return list.*.items()[0..1]' '`list` is changed by the drop of `clearing`, which runs after this borrow of `list` is returned' \
    '        break :found list.items()' '`list` is changed by a `defer` that runs after this borrow of it has left the loop' \
    '        break :found &list.items()[0]' '`list` is changed by the drop of `clearing`, which runs after this borrow of `list` has left the loop' \
    '    clearing.deinit()' '`list` is changed by the drop of `clearing` while `view`, '"$view" \
    '        var ending = Clearing.{ .list = &list }' '`list` is changed by the drop of `ending` while `view`, '"$view"
# (The critic's K4: a block's use of what it captures is a borrow in the
# argument list of the call that receives the block.)
refused classes,walk,blocks e6008_block_same_call E6008 \
    '    each(&list, |x| { @discardError(list.append(x.* + 1)) })' "$twice"
refused classes,walk,blocks e6008_block_same_call_ancestors E6008 \
    '    each(list.items(), |x| { @discardError(p.*.append(x.* + 1)) })' '`list` is borrowed twice in one argument list, once to be changed' \
    '    each(q.*.names.items(), |x| { q.*.names.clear() })' '`box` is borrowed twice in one argument list, once to be changed'
runs classes,walk,blocks block_const_use_beside_view_runtime

# A borrow is bound where it is declared.
bound='a borrow is bound where it is declared'
refused classes,walk e6007_assign_borrow E6007 \
    '    keep = list.items()' 'a borrow of `list` cannot be assigned: '"$bound" \
    '    a[0] = box.get()' 'a borrow of `box` cannot be assigned: '"$bound" \
    '    holder.view = list.items()' 'a borrow of `list` cannot be assigned: '"$bound" \
    '    saved = list.*.items()' 'a borrow of `list` cannot be stored in `saved`: '"$bound"
never='an owner is never built from a borrow'
refused classes,coercions,walk e6007_owner_from_borrow E6007 \
    '    const c = Counter.{ .word = &hits }' 'a borrow of `hits` cannot be a member of an owner'"'"'s literal: '"$never" \
    '    const label = Label.{ .name = text.get() }' 'a borrow of `text` cannot be a member of an owner'"'"'s literal: '"$never"
refused classes,coercions,walk e6007_launder_array E6007 \
    '    two[0] = Named.{ .name = text.*.get() }' 'a borrow of `text` cannot be assigned: '"$bound" \
    '    kept = h.name' 'a borrow of `text` cannot be stored in `kept`: '"$bound"
stays='an owner built around a borrow stays in the function that built it'
refused classes,coercions,walk e6007_owner_wraps_borrow E6007 \
    '    return TestMutex(@shared(*u64)).init(&hits)' 'this owner holds a borrow of `hits`: '"$stays" \
    '    return consume(@move(m))' '`m` holds a borrow of `data`: '"$stays" \
    '    return @move(m)' '`m` holds a borrow of `data`: '"$stays" \
    '    return @move(h)' '`h` holds a borrow of `data`: '"$stays" \
    '    return wrapFirst(data.get())' 'this owner holds a borrow of `data`: '"$stays" \
    '    return TestMutex(@immutable([]const u8)).init(text.*.get())' 'this owner holds a borrow of `text`: '"$stays" \
    '    return TestMutex(@immutable([]const u8)).init(context.text.*.get())' 'this owner holds a borrow of `context`: '"$stays"
ends='is dropped when this function ends'
refused classes,walk e6007_dropped_at_end E6007 \
    '    return guard.data()' 'a borrow of `guard` cannot be returned: `guard` '"$ends" \
    '    return Pair.{ .first = view, .second = view.* }' 'a borrow of `guard` cannot be returned: `guard` '"$ends" \
    '    if wanted { return guard.read() }' 'a borrow of `guard` cannot be returned: `guard` '"$ends" \
    'fn ofAGivenGuard(given: sync.Guard(u64, 1)) -> *const u64 { return given.read() }' 'a borrow of `given` cannot be returned: `given` '"$ends" \
    'fn ofAGivenList(list: owned.List(u64)) -> []const u64 { return list.items() }' 'a borrow of `list` cannot be returned: `list` '"$ends" \
    '        break inner.read()' 'a borrow of `inner` cannot leave the loop: `inner` is dropped when its block ends'

# A borrow passed to a parameter that keeps it (decided on the lowered
# program, so only where sema refused nothing).
refused classes,walk e6007_borrow_escapes_call E6007 \
    '    stash(list.items())' 'a borrow of `list` cannot be kept by `stash` (it stores it in `saved`)' \
    '    relay(list.items())' 'a borrow of `list` cannot be kept by `relay` (it stores it in `saved`)' \
    '    pocket(&kept, list.items())' 'a borrow of `list` cannot be kept by `pocket` (it stores it at '"$t/e6007_borrow_escapes_call.mlx:$(line_of $t/e6007_borrow_escapes_call.mlx 'fn pocket(into: *Pocket, v: []const u64) -> void { into.*.view = v }'))"
refused classes,walk e6007_generic_instance E6007 \
    '    keep([]const u64, &view, list.items())' 'a borrow of `list` cannot be kept by `keep` (it stores it at '"$t/e6007_generic_instance.mlx:$(line_of $t/e6007_generic_instance.mlx 'fn keep(comptime T: type, into: *T, v: T) -> void { into.* = v }'))"
refused classes,walk e6007_borrow_as_number E6007 \
    '    hide(list.items())' 'a borrow of `list` cannot be kept by `hide` (it stores it in `hidden`)' \
    '    box(one.get())' 'a borrow of `one` cannot be kept by `box` (it stores it in `holder`)'
refused classes,walk e6007_inlined_call E6007 \
    '    return measured(list.*.items())' 'a borrow of `list` cannot be kept by `measured` (it stores it in `saved`)' \
    '    const second = measured(list.items())' 'a borrow of `list` cannot be kept by `measured` (it stores it in `saved`)'

# The bodies only the lowering types: read by semantic analysis for the
# instances that meet a class-qualified type.
refused classes,walk e6008_generic_body E6008 \
    '    try list.append(value + value)' '`list` is changed while `v`, '"$view" \
    '    try list.*.append(value + 1)' '`list` is changed while `old`, '"$view" \
    '            list.clear()' '`list` is changed while `first`, '"$view" \
    '    list.clear()' '`list` is changed while `v`, '"$view"
refused classes,walk e6008_generic_taken E6008 \
    '        1 => { try list.*.append(1) }' '`list` is changed while `v`, '"$view" \
    '    try list.*.append(2)' '`list` is changed while `v`, '"$view" \
    '    for index in 0..N { try list.*.append(3) }' '`list` is changed while `v`, '"$view"
if [[ $has_classes -eq 1 && $has_walk -eq 1 ]]; then
    count=$("$compiler" --quiet $t/e6008_generic_taken.mlx -o /dev/null 2>&1 | grep -c 'MLX-E6008' || true)
    if [[ $count -eq 3 ]]; then pass "e6008_generic_taken: each once, whatever the number of instances"; else fail "e6008_generic_taken: MLX-E6008 is said $count times, not once at each of 3 places"; fi
fi
refused classes,walk e6008_owned_elements E6008 \
    '    eat(@move(a))' '`a` is moved while `v`, '"$view" \
    '    eat(@move(b))' '`b` is moved while `v`, '"$view" \
    '    eat(@move(c))' '`c` is moved while `v`, '"$view" \
    '    eat(@move(d))' '`d` is moved while `v`, '"$view"
refused classes,walk e6007_generic_body E6007 \
    '    into.* = list.*.items()' 'a borrow of `list` cannot be assigned: '"$bound" \
    '            saved = self.*.list.items()' 'a borrow of `self` cannot be stored in `saved`: '"$bound" \
    '    return &list.items()[0]' 'a borrow of `list` cannot be returned: `list` is dropped when this function ends'
refused classes,walk e6007_generic_body_call E6007 \
    '    stash(list.*.items())' 'a borrow of `list` cannot be kept by `stash` (it stores it in `saved`)' \
    '    stash(mine.items())' 'a borrow of `mine` cannot be kept by `stash` (it stores it in `saved`)'

# ---------------------------------------------------------------------------
# More than the walk follows is refused as a whole, never read in part: 129
# owners in scope, and loops nested 33 deep. (128 owners, and any number of
# locals no borrow can come from, are followed.)
crowded() { # OWNERS NUMBERS LOOPS
    local index
    echo 'const shared = @import("std.shared")'
    echo 'const owned = @import("std.owned")'
    echo 'fn run() -> void {'
    for ((index = 0; index < $1; index++)); do echo "    const box$index = shared.heap"; done
    for ((index = 0; index < $2; index++)); do echo "    var n$index: usize = $index"; echo "    n$index += 1"; done
    echo '    var list = owned.List(u64).init(shared.heap)'
    for ((index = 0; index < $3; index++)); do echo '    while list.items().length != 0 {'; done
    for ((index = 0; index < $3; index++)); do echo '    }'; done
    echo '}'
    echo 'pub fn main() -> u8 {'
    echo '    run()'
    echo '    return 0'
    echo '}'
}
if [[ $has_walk -eq 1 ]]; then
    too_many='this function has more borrows and owners in scope at once than the compiler follows: split it'
    for shape in '127 0 0 accepted' '128 0 0 refused' '0 300 0 accepted' '0 0 32 accepted' '0 0 33 refused'; do
        read -r owners numbers loops expected <<< "$shape"
        crowded "$owners" "$numbers" "$loops" > "$work/crowded.mlx"
        status=0
        output=$("$compiler" --quiet "$work/crowded.mlx" -o "$work/crowded" 2>&1) || status=$?
        what="$((owners + 1)) owners, $numbers numbers and loops $loops deep"
        if [[ $expected == accepted ]]; then
            if [[ $status -eq 0 && -z "$output" ]]; then pass "$what: followed"; else fail "$what: the compiler exited $status and said: $output"; fi
        elif [[ $status -ne 0 ]] && grep -qF "crowded.mlx:3:4: error: MLX-E6007: $too_many" <<< "$output"; then
            pass "$what: refused as a whole"
        else
            fail "$what: expected MLX-E6007 at the function; the compiler exited $status and said: $output"
        fi
    done
else
    waits "a function with more borrows than the walk follows: $needs_walk"
fi

# ---------------------------------------------------------------------------
# What a borrow may do; the owners.
runs classes owned_box_runtime
runs classes borrow_numbers_runtime
runs classes borrow_plain_copies_runtime
marked classes,walk e6007_plain_copies
runs classes borrow_generic_runtime
runs classes borrow_reading_call_runtime
runs classes borrow_pruned_runtime
runs classes borrow_members_runtime
runs classes borrow_guard_runtime
runs classes optional_payload_address_runtime
runs classes,coercions borrow_binding_runtime

# ---------------------------------------------------------------------------
# What a parameter given by value holds, the operands of one expression, a
# `for`'s view, parts of a borrow, containers of owners, and an owner
# reached through a plain value.
marked classes,walk e6007_return_byvalue_param
marked classes,walk e6008_for_operand_changed
marked classes,walk e6008_operand_changed
marked classes,walk e6008_owner_array_element_viewed
marked classes,walk e6008_union_from_borrow
marked classes,walk e6007_part_of_borrow
marked classes,walk e6002_container_of_owners
marked classes,walk e6008_plain_context
marked classes,walk e6008_plain_context_generic
runs classes borrow_return_through_byvalue_param_runtime
runs classes statement_head_view_runtime
runs classes index_view_const_runtime
runs classes union_from_borrow_scoped_runtime
runs classes move_container_of_owners_runtime
runs classes borrow_plain_context_runtime
probes classes,walk borrow_probes.txt
# What a task reads of its parent's owned data.
probes classes,walk view_probes.txt

if [[ $failures -ne 0 ]]; then
    echo "run_borrows.sh: $failures failure(s), $waiting waiting for another step"
    exit 1
fi
if [[ $waiting -ne 0 ]]; then
    echo "run_borrows.sh: all checks that can run passed; $waiting wait for another step (listed above)"
else
    echo "run_borrows.sh: all checks passed"
fi
