#!/usr/bin/env bash
# No fault ends a program without std.crash's report: the ways one once
# did (tests/threads/crash_silent_ways.mlx, decoder_pool_ends.mlx), on
# Linux:
#   - the stack of a std.thread thread, and of one of std.task's pool in a
#     piece of a crew (a decoder's picture is one), runs out: the report
#     is written on a stack of the thread's own;
#   - the same for a pool's thread whose starter had every signal blocked;
#   - a handler of another part stands before std.crash's and blocks every
#     signal (JavaScriptCore's in Voyager): the report's own fault, at
#     each place it is made to fail, is still told;
#   - the main thread has ended before the thread that faults: the frames
#     have their names all the same;
#   - the report's reader has gone (a closed pipe): the crash is kept in
#     crashes.log; standard error takes no more bytes for a while (a full
#     pipe that does not block): the report comes whole;
#   - a decoder's pool made and ended at once, and a crew ended right after
#     its last piece was given: nothing of them runs after their end, whose
#     memory is gone then.
#
#   tools/check_crash_silent.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && cat "$2" >&2; exit 1; }

"$compiler" --quiet tests/threads/crash_silent_ways.mlx -o "$work/ways"
"$compiler" --quiet tests/threads/decoder_pool_ends.mlx -o "$work/pools"
export XDG_STATE_HOME="$work/state"

# MODE [VAR=VALUE]: the program's report in MODE.out, its status 139.
ways() {
    local mode=$1 status=0
    shift
    env "$@" timeout 30 "$work/ways" "$mode" > "$work/$mode.out" 2>&1 || status=$?
    [[ $status -eq 139 ]] || fail "$mode $* ended with $status, not 139" "$work/$mode.out"
    # (A report that failed before it had the reason says the number.)
    grep -Eq '^ways: crashed: (segmentation fault|signal 11) touching 0x' "$work/$mode.out" || fail "$mode $*: no report" "$work/$mode.out"
    [[ $# -gt 0 ]] || grep -q '^  registers r8=.* rip=0x[0-9a-f]* rsp=0x[0-9a-f]*$' "$work/$mode.out" || fail "$mode $*: no registers" "$work/$mode.out"
}

for mode in raw piece blocked; do
    ways "$mode"
    grep -q '^ways: .*the stack ran out' "$work/$mode.out" || fail "$mode: the report does not say that the stack ran out" "$work/$mode.out"
    grep -q '^  at tests/threads/crash_silent_ways.mlx:[0-9]*:deeper+0x' "$work/$mode.out" || fail "$mode: the function is not named" "$work/$mode.out"
done
echo "ok   a thread's stack that ran out is reported, and a pool's thread's in a crew's piece, with every signal blocked by the starter too"

ways leader
grep -q '^  at tests/threads/crash_silent_ways.mlx:[0-9]*:store+0x' "$work/leader.out" || fail "leader: the function is not named" "$work/leader.out"
echo "ok   a fault after the main thread ended has its frames named"

ways wrapped
grep -q '^  at tests/threads/crash_silent_ways.mlx:[0-9]*:store+0x' "$work/wrapped.out" || fail "wrapped: the function is not named" "$work/wrapped.out"
for place in 1 2 3 4 5; do ways wrapped "MLX_CRASH_TEST_FAULT=$place"; done
echo "ok   behind a handler that blocks every signal: the report, and the report of one that fails, at each of 5 places"

rm -rf "$work/state"
status=0
"$work/ways" wrapped 2> >(exec true) > /dev/null || status=$?
[[ $status -eq 139 ]] || fail "a report nobody reads ended with $status, not 139"
grep -q "crash_silent_ways.mlx:[0-9]*:store" "$work/state/mlx/crashes.log" || fail "a report nobody reads is not kept" "$work/state/mlx/crashes.log"
python3 - "$work/ways" > "$work/full.out" << 'PY' || fail "the report over a full pipe" "$work/full.out"
import fcntl, os, subprocess, sys, time
reader, writer = os.pipe()
fcntl.fcntl(writer, fcntl.F_SETFL, os.O_NONBLOCK)
filler = 0
try:
    while True:
        filler += os.write(writer, b"." * 4096)
except BlockingIOError:
    pass
program = subprocess.Popen([sys.argv[1], "wrapped"], stderr=writer)
os.close(writer)
time.sleep(0.5)
got = b""
while True:
    piece = os.read(reader, 65536)
    if not piece:
        break
    got += piece
text = got[filler:].decode()
print(text)
sys.exit(0 if program.wait() == 139 and text.startswith("ways: crashed: ") and "main+0x" in text else 1)
PY
echo "ok   a report whose reader has gone is kept, one to a pipe that was full for half a second is whole"

for run in 1 2 3; do
    status=0
    timeout 60 "$work/pools" 60 > "$work/pools.out" 2>&1 || status=$?
    [[ $status -eq 13 ]] || fail "decoder_pool_ends run $run ended with $status, not 13" "$work/pools.out"
done
status=0
timeout 60 taskset -c "$(taskset -pc $$ | sed 's/.*: //; s/[,-].*//')" "$work/pools" 60 > "$work/pools.out" 2>&1 || status=$?
[[ $status -eq 13 ]] || fail "decoder_pool_ends on one processor ended with $status, not 13" "$work/pools.out"
echo "ok   the pools of std.h264.decode and std.h265.decode, and crews with pieces given, made and ended at once, 60 times a run, on every processor and on one"
