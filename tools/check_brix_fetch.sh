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
#      at a place the audit lists as "kernel"; @ptrFromInt only at a place
#      the audit lists as "kernel" (a builtin, which the graph does not
#      index: these are found in the files' text);
#  (c) no function there reads one place twice: two reads of the same
#      address text in one function (the function the outline gives for
#      the line) fail, unless the audit lists them as "twice", with how
#      many there are and why. A
#      read is a User.read8/16/32/64 or a User.once of an address, a
#      User.fetch of one (its second argument; mlx-codemap refs of each),
#      or a call of a read helper: a function of the call layers that
#      reads so itself, called with the same argument text twice (its
#      name and arguments the text; mlx-codemap refs of the helper). And
#      no Bytes.read8/16/32/64 there reads a User.payload or a User.room
#      (payload is moved, room written: neither is a value to act on).
#
# What (c) does not see, held by the audit and by review: another text
# for the same address (`given` and `given + 0`, or a local holding it);
# one read in a loop that runs twice over the same place; a helper more
# than one call deep; a User.once pointer kept in a local and read twice
# through Bytes (the kernel's own copies are read so too); and a function
# outside the call layers handed such a pointer, which reads the program's
# memory where the graph does not look (tools/brix_fetch.audit lists each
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

# (c) One read of a place in a function.
# The Nth argument (1 on) of a call's text, its spaces gone.
nth() {
    awk -v n="$2" -v text="$1" 'BEGIN {
        k = index(text, "("); depth = 0; at = 1; piece = ""
        for (k = k + 1; k <= length(text); k++) {
            c = substr(text, k, 1)
            if (c == "(" || c == "[" || c == "{") depth++
            if (c == ")" || c == "]" || c == "}") { if (depth == 0) break; depth-- }
            if (c == "," && depth == 0) { if (at == n) break; at++; piece = ""; continue }
            if (at == n && c != " ") piece = piece c
        }
        print piece
    }'
}
: > "$work/reads"
for symbol in User.read8 User.read16 User.read32 User.read64 User.once User.fetch; do
    codemap refs "$kernel/bytes.mlx:$symbol" > "$work/refs"
    to_layers < "$work/refs" > "$work/refs.layers" || true
    calls "$work/refs.layers" | while IFS=$'\t' read -r file holder text; do
        in_layers "$file" || continue
        if [[ $symbol == User.fetch ]]; then argument=$(nth "$text" 2); else argument=$(nth "$text" 1); fi
        echo "$file"$'\t'"$holder"$'\t'"$argument"
    done >> "$work/reads"
done
[[ -s "$work/reads" ]] || fail "mlx-codemap found no User.read8/16/32/64, once or fetch in the call layers"
direct=$(wc -l < "$work/reads")
# The read helpers: the functions those reads are in (each once), and
# their calls in the call layers, as reads of "name(arguments)" (the
# graph's calls of them, from its dump: one look for all, not one each).
cut -f 1,2 "$work/reads" | sort -u > "$work/helpers"
codemap json > "$work/graph.json"
python3 - "$work/graph.json" "$work/helpers" > "$work/refs" <<'EOF'
import json, sys
graph = json.load(open(sys.argv[1]))
files = graph["files"]
wanted = set(tuple(line.rstrip("\n").split("\t")) for line in open(sys.argv[2]) if line.strip())
helpers = {}
for k, symbol in enumerate(graph["symbols"]):
    if symbol[0] == "function" and (files[symbol[2]], symbol[1]) in wanted:
        helpers[k] = symbol[1]
for use in graph["uses"]:
    if use[4] == "call" and use[0] in helpers:
        print("%s:%d:%d: call: %s" % (files[use[1]], use[2], use[3], helpers[use[0]]))
EOF
to_layers < "$work/refs" > "$work/refs.layers" || true
: > "$work/helper.calls"
calls "$work/refs.layers" | while IFS=$'\t' read -r caller holder text; do
    in_layers "$caller" || continue
    echo "$caller"$'\t'"$holder"$'\t'"${text// /}"
done >> "$work/helper.calls"
cat "$work/helper.calls" >> "$work/reads"
# (As many reads of one address in a function as the audit's "twice"
# says, each judged there: one more fails too.)
sort "$work/reads" | uniq -c | awk '$1 > 1 { count = $1; sub(/^ *[0-9]+ /, ""); print $0 "\t" count }' > "$work/twice"
: > "$work/twice.left"
while IFS=$'\t' read -r file holder argument count; do
    awk -F '\t' -v f="$file" -v h="$holder" -v a="$argument" -v n="$count" '$1 == "twice" && $2 == f && $3 == h && $4 == a && $5 == n { found = 1 } END { exit found ? 0 : 1 }' "$audit" \
        || echo "$file ($holder): $argument, $count reads" >> "$work/twice.left"
done < "$work/twice"
[[ ! -s "$work/twice.left" ]] || fail "a function of the call layers reads one place of the program's memory twice (User.read, once or fetch of the same address, or a read helper called with the same arguments; read it once into a local): $(head -n 20 "$work/twice.left" | paste -sd ";" -)"
: > "$work/viewed"
for width in 8 16 32 64; do
    codemap refs "$kernel/bytes.mlx:Bytes.read$width" > "$work/refs"
    to_layers < "$work/refs" > "$work/refs.layers" || true
    calls "$work/refs.layers" | while IFS=$'\t' read -r file holder text; do
        in_layers "$file" || continue
        case "${text// /}" in
            "read$width(User.payload("*|"read$width(User.room("*) echo "$file ($holder): Bytes.$text" ;;
        esac
    done >> "$work/viewed"
done
[[ ! -s "$work/viewed" ]] || fail "the call layers read a value out of a User.payload or User.room (payload is moved and room written, not read as a value; read it once with User.read or User.once): $(head -n 1 "$work/viewed")"
ok "no function of the call layers reads one place of the program's memory twice ($direct reads through User, $(wc -l < "$work/helper.calls") calls of $(wc -l < "$work/helpers") functions that read, $(grep -c '^twice' "$audit") addresses read more than once listed with why), and none reads a value out of a payload or a room"
echo PASS
