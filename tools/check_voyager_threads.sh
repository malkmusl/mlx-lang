#!/usr/bin/env bash
# Voyager's threads, as the compiler sees them (projects/voyager/README.md
# "Threads"): the window runs on a Safe Thread (voyager.mlx), the pilot and
# WebCore on the process's first (pilot.mlx), and what passes between them
# passes through link.mlx's channels and atomic words.
#
#   1. mlx4's thread report of libvoyager.so's module (library.mlx) names
#      no place of a thread that reaches a variable somebody writes, for
#      Linux and for brixOS.
#   2. The report is not blind: a copy in which the window's thread writes
#      a word of the pilot's is refused (MLX-E7008).
#   3. The window's module calls nothing of the engine's: no function's
#      type and no address made into one, no extern, no import of the
#      pilot (the two addresses it makes pointers of are main's arguments); and nothing of Voyager's starts a thread by hand
#      (pthread, clone).
#   4. The engine's two threads beside WebCore wait in libvoyager.so's
#      exports and nowhere else of Mlx's: engine.cpp declares exactly the
#      link's exports library.mlx has.
#
# No build and no window: a few seconds.
set -euo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}
fail() { echo "FAIL $1" >&2; exit 1; }
[[ -x "$compiler" ]] || fail "$compiler is missing (./mlx build compiler)"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

report_of() { # DIRECTORY TARGET...: the report's lines (the object is not linked: a library's module has no main)
    local directory=$1
    shift
    "$compiler" "$@" "$directory/library.mlx" --report=threads -o "$work/object" 2>&1 | grep -v "^\[mlx4" || true
}
for target in "" "--target=x86_64-brixos"; do
    report=$(report_of projects/voyager $target)
    grep -q "^tasks: 0 places reach a variable that is written$" <<< "$report" || { echo "$report" >&2; fail "a thread of Voyager's reaches a variable that is written (${target:-linux})"; }
    ! grep -q "error: MLX-E[0-9]*" <<< "$(grep -v "MLX-E3004: unresolved backend symbol" <<< "$report")" || { echo "$report" >&2; fail "libvoyager.so's module does not compile (${target:-linux})"; }
done
echo "ok   the compiler finds no variable that Voyager's threads share unguarded (Linux and brixOS)"

mkdir "$work/copy"
cp projects/voyager/*.mlx "$work/copy/"
grep -q "^            return try window_module.run(&theirs, count, arguments)$" "$work/copy/pilot.mlx" || fail "pilot.mlx no longer starts the window as this check expects"
sed -i 's/^            return try window_module.run(&theirs, count, arguments)$/            settingsOfRun = 1\n&/' "$work/copy/pilot.mlx"
report=$(report_of "$work/copy")
grep -q "E7008 .*reaches global .settingsOfRun." <<< "$report" || { echo "$report" >&2; fail "a window thread that writes the pilot's word was not refused (MLX-E7008)"; }
echo "ok   a window thread that writes a word of the pilot's is refused (MLX-E7008)"

window=projects/voyager/voyager.mlx
# (A function's type, or an address made into one: how the pilot calls the
# engine's table. main's arguments are the only addresses the window
# makes pointers of.)
for word in '= fn(' ': fn(' 'Fn, ' 'extern' 'pilot.mlx' 'library.mlx'; do
    code=$(grep -v '^ *//' "$window" | grep -n -F -- "$word" || true)
    [[ -z "$code" ]] || { echo "$code" >&2; fail "the window's module has \`$word\` in its code: it calls nothing of the engine's"; }
done
made=$(grep -v '^ *//' "$window" | grep -c -F '@ptrFromInt(' || true)
[[ "$made" -eq 2 ]] || fail "the window's module makes $made addresses into pointers (2: main's arguments and the environment)"
by_hand=$(grep -n -E 'pthread|linux\.clone|thread_create|rawThread|std\.os\.linux' projects/voyager/*.mlx | grep -v '^\S*: *//' || true)
[[ -z "$by_hand" ]] || { echo "$by_hand" >&2; fail "a thread started by hand in Voyager's Mlx"; }
echo "ok   the window's module calls nothing of the engine's, and no thread of Voyager's Mlx is started by hand"

declared=$(grep -o '^extern "C" [a-z0-9_ ]*voyager_[a-z_]*(uintptr_t link' projects/voyager/engine.cpp | grep -o 'voyager_[a-z_]*' | sort | tr '\n' ' ')
exported=$(grep -o '^export fn voyager_[a-z_]*(link: usize' projects/voyager/library.mlx | grep -o 'voyager_[a-z_]*' | sort | tr '\n' ' ')
[[ -n "$declared" && "$declared" == "$exported" ]] || fail "engine.cpp declares \"$declared\" of the link, library.mlx exports \"$exported\""
echo "ok   the engine's threads enter Mlx through the link's exports alone: $declared"
