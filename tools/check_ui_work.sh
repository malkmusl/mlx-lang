#!/usr/bin/env bash
# Work beside a window's loop (std.ui.work, std.task's Works and Work(T))
# in a real window of std.ui, with examples/work/main.mlx under
# tools/wayland-test-host:
#   - a directory of some nine hundred names (tests/) is read by a task
#     while the window is open: every name reaches the loop as
#     EVENT_WORK, in parts of 64, and the program ends itself when the
#     last has come;
#   - works closed with their own close and spawned on again are
#     attended still (the loop asks for their wake each turn);
#   - clicks while it reads ask again each time: the newest reading alone
#     is shown, with every name of it;
#   - a window closed while its work waits in the kernel for a minute
#     ends within a moment, the work cancelled and joined.
# The program is built for brixOS too (not run here).
#
#   tools/check_ui_work.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
[[ -x "$compiler" ]] || { echo "check_ui_work.sh: no compiler at $compiler" >&2; exit 2; }

work=$(mktemp -d)
trap '[[ -n "${KEEP_WORK:-}" ]] || rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && cat "$2" >&2; exit 1; }

"$compiler" --quiet tools/wayland-test-host/main.mlx -o "$work/test-host" || fail "the test host does not build"
"$compiler" --quiet projects/brix/tools/keymap/main.mlx -o "$work/brix-keymap" || fail "the keymap tool does not build"
"$work/brix-keymap" us "$work/us.xkb" || fail "no keymap (the host's XKB data)"
"$compiler" --quiet examples/work/main.mlx -o "$work/work" || fail "examples/work/main.mlx does not build"
"$compiler" --quiet --target=x86_64-brixos examples/work/main.mlx -o "$work/work.brixos" || fail "examples/work/main.mlx does not build for brixOS"
echo "ok   examples/work builds for Linux and for brixOS"

# The program with ARGUMENTS in a window under the host, which plays the
# script on standard input; the program's output in NAME.log.
window() {
    local name=$1 runtime host_pid status=0
    shift
    cat > "$work/$name.script"
    runtime=$(mktemp -d)
    XDG_RUNTIME_DIR=$runtime "$work/test-host" host-work "$work/us.xkb" "$work/$name.script" > "$work/$name.host" 2>&1 &
    host_pid=$!
    for _ in $(seq 1 50); do [[ -S "$runtime/host-work" ]] && break; sleep 0.1; done
    env -i PATH="$PATH" HOME="$work" XDG_RUNTIME_DIR="$runtime" WAYLAND_DISPLAY=host-work LANG=en_US.UTF-8 \
        timeout 30 "$work/work" "$@" > "$work/$name.log" 2>&1 || status=$?
    wait "$host_pid" || true
    rm -rf -- "$runtime"
    [[ $status -eq 0 ]] || fail "the window exited with status $status ($name)" "$work/$name.log"
}

names=$(find tests -mindepth 1 -maxdepth 1 | wc -l)
parts=$(( (names + 63) / 64 ))

window once --once tests <<'SCRIPT'
wait 5000
close
SCRIPT
line=$(grep '^work: read ' "$work/once.log" | tail -1)
[[ "$line" == "work: read $names names in $parts parts, "* ]] || fail "the directory read beside the window: \"$line\", not $names names in $parts parts" "$work/once.log"
events=$(sed 's/.* parts, \([0-9]*\) events/\1/' <<< "$line")
[[ $events -ge 1 && $events -le $((parts + 1)) ]] || fail "$events events for $parts parts" "$work/once.log"
echo "ok   $names names read by a task reach the window's loop in $parts parts ($events EVENT_WORK), and it ends"

window twice --twice tests <<'SCRIPT'
wait 5000
close
SCRIPT
[[ $(grep -c "^work: read $names names in " "$work/twice.log") -eq 2 ]] || fail "works closed by their own close and spawned on again: the second reading did not reach the loop" "$work/twice.log"
echo "ok   works closed by their own close and spawned on again are attended still: both readings whole"

window again tests <<'SCRIPT'
wait 500
pointer 100 60
press 272
release 272
press 272
release 272
press 272
release 272
wait 800
close
SCRIPT
[[ $(grep -c '^work: read ' "$work/again.log") -ge 1 ]] || fail "nothing read" "$work/again.log"
grep '^work: read ' "$work/again.log" > "$work/again.read"
if grep -qv "^work: read $names names in $parts parts, " "$work/again.read"; then
    fail "a reading that was asked for again showed something of the one before" "$work/again.log"
fi
grep -q '^work: closed, ' "$work/again.log" || fail "the window did not say that it closed" "$work/again.log"
echo "ok   asked again by clicks while it reads: each reading shown is whole and of the newest ($(grep -c '^work: read ' "$work/again.log") shown)"

window waits --wait <<'SCRIPT'
wait 800
close
SCRIPT
grep -q '^work: waiting$' "$work/waits.log" || fail "the waiting work did not begin" "$work/waits.log"
line=$(grep '^work: closed with work under way, ' "$work/waits.log" || true)
[[ -n "$line" ]] || fail "the window did not close with its work under way" "$work/waits.log"
took=$(sed 's/.*under way, \([0-9]*\) ms/\1/' <<< "$line")
[[ $took -le 500 ]] || fail "closing with a work in a kernel wait took $took ms" "$work/waits.log"
echo "ok   a window closed while its work waits in the kernel for a minute: cancelled and joined in $took ms"

echo "PASS check_ui_work"
