#!/usr/bin/env bash
# mlx-profile (tools/profile) end to end, on tests/support/profile_busy.mlx
# (main calls work, work calls spin, where the time goes):
#   - the samples name the functions path:line:name, spin the hottest by
#     itself and work and main through it;
#   - the profile file has the header and the functions;
#   - mlx-codemap hot reads it.
#   - a two-thread fixture has both worker functions sampled.
#
#   tools/check_profile.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && cat "$2" >&2; exit 1; }

"$compiler" --quiet tools/profile/main.mlx -o "$work/mlx-profile"
"$compiler" --quiet tests/support/profile_busy.mlx -o "$work/busy"
"$compiler" --quiet tests/support/profile_two_threads.mlx -o "$work/two-threads"
"$compiler" --quiet tools/codemap/main.mlx -o "$work/mlx-codemap"

"$work/mlx-profile" -o "$work/state/mlx/profiles" --every 2 "$work/busy" > "$work/profile.txt" 2>&1 || fail "mlx-profile failed" "$work/profile.txt"
grep -q "^mlx-profile: [0-9]* samples" "$work/profile.txt" || fail "no samples" "$work/profile.txt"
first=$(grep -m1 "% itself: " "$work/profile.txt" || true)
grep -q "% itself: tests/support/profile_busy.mlx:4:spin$" <<< "$(grep -v ' 0% itself' "$work/profile.txt")" || fail "spin is not where the time went" "$work/profile.txt"
grep -q "% with calls, 0% itself: tests/support/profile_busy.mlx:14:work$" "$work/profile.txt" || fail "work is not seen through spin" "$work/profile.txt"
echo "ok   mlx-profile names spin, and work and main through it"

"$work/mlx-profile" --wall --every 2 "$work/two-threads" > "$work/threads.txt" 2>&1 || fail "mlx-profile failed on threads" "$work/threads.txt"
grep -q "tests/support/profile_two_threads.mlx:.*:workerA$" "$work/threads.txt" || fail "workerA was not sampled" "$work/threads.txt"
grep -q "tests/support/profile_two_threads.mlx:.*:workerB$" "$work/threads.txt" || fail "workerB was not sampled" "$work/threads.txt"
echo "ok   mlx-profile samples both worker threads"

profile=$(ls "$work"/state/mlx/profiles/busy-*.profile)
head -1 "$profile" | to_end grep -q "^profile	busy	[0-9]*	[0-9]*	2000	processor$" || fail "the profile's header is wrong" "$profile"
grep -q "^[0-9]*	[0-9]*	tests/support/profile_busy.mlx:4:spin$" "$profile" || fail "the profile does not list spin" "$profile"
echo "ok   the profile is written"

XDG_STATE_HOME="$work/state" "$work/mlx-codemap" hot tests/support > "$work/hot.txt"
head -3 "$work/hot.txt" | to_end grep -q "^tests/support/profile_busy.mlx:[0-9]*:[0-9]*: function \(spin\|work\|main\)" || fail "mlx-codemap hot does not read the profile" "$work/hot.txt"
echo "ok   mlx-codemap hot reads it"
