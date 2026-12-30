#!/usr/bin/env bash
# `mlx-codemap tasks` (tools/codemap/tasks.mlx, cmd_tasks.mlx) on programs
# that stand still while it looks at them:
#   - test 990's program under MLX_TASKS=1, whose tree of tasks, waits and
#     locks is known: every thread and what it does, every task under its
#     scope with the line it was spawned on, the locks with who holds them;
#     after its end what it left, what it lost and how long it waited;
#   - the hooks of a program that is not watched are no calls;
#   - the same program without the variable: its threads, as the system
#     has them;
#   - a thread that waits for a task that waits for it: said to;
#   - a crew's owner, which waits for a piece and not for the kernel;
#   - Safe Threads that stand still (test 993's program): each under its
#     scope with its name, how it goes and what it waits for, and what
#     its block captures;
#   - a program that was killed in the middle, and one whose number another
#     process has;
#   - its threads called what a terminal would obey;
#   - its picture written over with numbers that name nothing and sums that
#     no word holds: whatever is said of it, the tool ends well;
#   - a program that does not run: its block literals, from its file, a
#     broken program beside it.
#
#   tools/check_codemap_tasks.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early, and after it the pipe
# read to its end: the writer is not killed by SIGPIPE, which pipefail would
# take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}

work=$(mktemp -d)
running=
finish() {
  [[ -z "$running" ]] || kill "$running" 2>/dev/null || true
  [[ -n "${KEEP_WORK:-}" ]] || rm -rf -- "$work"
}
trap finish EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && cat "$2" >&2; exit 1; }

"$compiler" --quiet tools/codemap/main.mlx -o "$work/codemap"
"$compiler" --quiet tests/990_task_watch_runtime.mlx -o "$work/kitchen"
"$compiler" --quiet tests/support/task_watch_ring.mlx -o "$work/ring"
"$compiler" --quiet tests/support/task_watch_crew.mlx -o "$work/crew"
"$compiler" --quiet tests/993_task_watch_threads_runtime.mlx -o "$work/safe"

# Without MLX_TASKS a hook is a load and a branch where it stands, and no
# call: the program has no function that is asked.
if grep -a -q -E 'std/src/(task/watch|sync/watched)\.mlx:[0-9]+:(on|locks)' "$work/kitchen"; then fail "a lock or a task calls a function to ask whether it is watched"; fi
echo "ok   an unwatched program asks at the place"

mkdir -m 700 "$work/runtime"
export XDG_RUNTIME_DIR="$work/runtime"
unset MLX_TASKS
mkfifo "$work/go" "$work/said"

# Starts a program whose descriptors 40 and 41 are the two pipes and waits
# until it says that everything stands: start VALUE_OF_MLX_TASKS PROGRAM ...
start() {
  local watched=$1
  shift
  exec 6<>"$work/go" 7<>"$work/said"
  if [[ -n "$watched" ]]; then
    MLX_TASKS=$watched "$@" 40<&6 41>&7 6<&- 7<&- &
  else
    "$@" 40<&6 41>&7 6<&- 7<&- &
  fi
  running=$!
  read -r -N 1 -t 20 _ <&7 || fail "$1 did not get as far as its picture"
}
goOn() {
  printf A >&6
  wait "$running" || fail "the program ended with $?"
  running=
  exec 6<&- 7<&-
}

look() { "$work/codemap" -C "$repo_root" tasks "$@" >"$work/said.txt" || fail "mlx-codemap tasks $*" "$work/said.txt"; }
# Every pattern stands in what was said last, in this order.
says() {
  local at=0 found
  for pattern in "$@"; do
    found=$(tail -n +$((at + 1)) "$work/said.txt" | to_end grep -n -m 1 -E -- "$pattern" | cut -d: -f1) || true
    [[ -n "$found" ]] || fail "not said (in its place): $pattern" "$work/said.txt"
    at=$((at + found))
  done
}
silent() { ! grep -q -E -- "$1" "$work/said.txt" || fail "said and should not be: $1" "$work/said.txt"; }
# The line of the test `text` stands on.
lineOf() { grep -n -m 1 -F -- "$1" "${2:-tests/990_task_watch_runtime.mlx}" | cut -d: -f1; }

look
says 'no program is watched \(run one with MLX_TASKS=1\)'

start 1 "$work/kitchen" program
look
says "^kitchen \(pid $running, runs for .*: [0-9]+ workers for 3 places on .* 6 tasks spawned: 5 run, 1 wait for a worker, 0 ended and not joined"
look kitchen
test990=tests/990_task_watch_runtime.mlx
says '^threads' \
  '^  courier: waits .* for another thread \(Channel.receive\); .* in 1 wait$' \
  "^    at $test990:$(lineOf 'fn takes('):takes \(Channel.receive\)" \
  "^  main: runs its scope's own code" \
  '^scopes and tasks' \
  "^  scope: 5 tasks, .*, opened by main  at $test990:[0-9]+:program \(raw.open\)" \
  "^    task [0-9]+: runs on worker [0-9], .* waits .* for task [0-9]+, which worker [0-9] runs  at $test990:$(lineOf 'spawns(scope, holder)'):builds" \
  "^      scope: 1 task, .*, opened by worker [0-9]  at $test990:[0-9]+:holder \(raw.open\)" \
  "^        task [0-9]+: runs on worker [0-9], .* for the kernel \(raw.onWord\)  at $test990:$(lineOf 'spawns(&scope, leaf)'):holder" \
  "^    task [0-9]+: runs on worker [0-9], .* for the lock 0x[0-9a-f]+, which main has  at $test990:$(lineOf 'spawns(scope, wanter)'):builds" \
  "^    task [0-9]+: runs on worker [0-9], .*  at $test990:$(lineOf 'spawns(scope, turner)'):builds" \
  "^    task [0-9]+: runs on worker [0-9], .*  at $test990:$(lineOf 'spawns(scope, turner)'):builds" \
  "^    task [0-9]+: waits for a worker, .*  at $test990:$(lineOf 'spawns(scope, queued)'):builds" \
  '^locks' \
  "^  0x[0-9a-f]+ of level 2: read by main for .*  at $test990:$(lineOf 'rules.read()'):holdsAndWaits \(RwLock.read\)" \
  "^  0x[0-9a-f]+ of level 3: held by main for .*, 1 waits for it  at $test990:[0-9]+:holdsAndWaits \(Mutex.lock\)" \
  '^where the time of the tasks went' \
  "^  $test990:$(lineOf 'spawns(scope, turner)'):builds: 2 tasks, " \
  '^where it waited' \
  "^  $test990:[0-9]+:wanter \(Mutex.lock\): taken 0 times, 1 wait for it: " \
  '^shared values' \
  "^  $test990:[0-9]+:program \(Shared.init\): 1 shared value made, 1 still there, 8 B"
silent 'waiting for each other|half written|^lost'
echo "ok   a watched program's threads, tree, waits and locks, with their places"

pid=$running
goOn
look "$pid"
says "^kitchen \(pid $pid, ended after .* 0 run, 0 wait for a worker, 0 ended and not joined" \
  '^lost: owned, and dropped before anybody took it' \
  "^  2 left in a channel at its end  at $test990:[0-9]+:program \(Channel.deinit\)" \
  "^  $test990:[0-9]+:wanter \(Mutex.lock\): taken 1 time, 1 wait for it: .*, held "
silent '^scopes and tasks|^locks'
echo "ok   what a program that is over left"

start "" "$work/kitchen" program
look "$running"
says "^process $running is not watched \(MLX_TASKS=1 shows a program's tasks\): its threads" "^  courier \(thread [0-9]+\): sleeps"
[[ $(grep -c '^  .* (thread ' "$work/said.txt") == $(ls "/proc/$running/task" | wc -l) ]] || fail "not every thread is there" "$work/said.txt"
silent '^scopes and tasks'
goOn
echo "ok   the threads of a program nobody watches"

start 1 "$work/safe" program
# (It says so before the last of its threads is in its wait.)
for _ in $(seq 100); do
  look safe
  [[ $(grep -c 'waits .* for \(the end of thread host\|another thread (Channel.receive)\|task\)' "$work/said.txt") -lt 5 ]] || break
  sleep 0.05
done
test993=tests/993_task_watch_threads_runtime.mlx
line993() { lineOf "$1" "$test993"; }
says '^  main: waits .* for the end of thread host; ' \
  "^    at $test993:$(line993 'try host.join()'):scope \(Thread.join\)" \
  "^  scope: 0 tasks, .*, opened by main  at $test993:[0-9]+:stands \(task.scope\)" \
  "^    thread host: runs, .*, waits .* for task [0-9]+, which worker [0-9] runs  at $test993:$(line993 'named("host")'):scope$" \
  "^      scope: 1 task, .*, opened by host  at $test993:[0-9]+:thread \(task.scope\)" \
  "^        task [0-9]+: runs on worker [0-9], .* for the kernel \(task.sleep\)  at $test993:$(line993 'inner.spawn(void)'):scope" \
  "^    thread waits: runs, .*, waits .* for another thread \(Channel.receive\)  at $test993:$(line993 'named("waits")'):scope$" \
  "^    thread over: done, .*  at $test993:$(line993 'named("over")'):scope$" \
  '^where the time of the tasks went' \
  "^  $test993:$(line993 'named("one")'):scope: 1125 threads, .* in all, the longest .*, 1 failed$" \
  '^    captures fails: bool by copy$'
silent 'waiting for each other|half written|without a record'
# (A thread may be called anything. The picture's copy takes its place.)
sed -i 's/host/\x1b[2J/g' "$XDG_RUNTIME_DIR/mlx/tasks/"*"-$running.tasks"
look "$running"
says '^    thread \?\[2J: runs, '
silent $'\x1b'
kill -9 "$running"
wait "$running" 2>/dev/null || true
running=
exec 6<&- 7<&-
echo "ok   Safe Threads under their scopes, and none that was joined"

start 1 "$work/crew"
# (The owner goes to sleep after the piece has begun.)
for _ in $(seq 100); do
  look crew
  ! grep -q '^  main: waits' "$work/said.txt" || break
  sleep 0.05
done
says '^  main: waits .* for another thread \(crew.until\)' \
  '^  worker 0 \(thread [0-9]+\): runs task 1, ' \
  '^    task 1: runs on worker 0, .*  at tests/support/task_watch_crew.mlx:[0-9]+:draws$'
goOn
echo "ok   a crew's owner that waits for a piece"

start 1 "$work/ring"
# (It says so before it joins.)
for _ in $(seq 100); do
  look ring
  ! grep -q '^waiting for each other' "$work/said.txt" || break
  sleep 0.05
done
says '^waiting for each other: none of these goes on by itself' \
  '^  main waits .* for task [0-9]+, which worker [0-9] runs  at tests/support/task_raw.mlx:[0-9]+:take \(raw.join\)' \
  '^  worker [0-9] waits .* for the lock 0x[0-9a-f]+, which main has  at tests/support/task_watch_ring.mlx:[0-9]+:payee \(Mutex.lock\)'
echo "ok   a thread that waits for a task that waits for it"

pid=$running
kill -9 "$running"
wait "$running" 2>/dev/null || true
running=
exec 6<&- 7<&-
look "$pid"
says "^ring \(pid $pid, was ended after "
echo "ok   a program that was killed"

# (The system gives its number to another process: here the picture gets
# the number of one that began after it.)
picture=$(find "$XDG_RUNTIME_DIR/mlx/tasks" -name "ring-$pid.tasks")
chmod 600 "$picture"
sleep 300 &
running=$!
printf "$(printf '\\%03o\\%03o\\%03o\\%03o' $((running & 255)) $((running >> 8 & 255)) $((running >> 16 & 255)) $((running >> 24 & 255)))" |
  dd of="$picture" bs=1 seek=16 conv=notrunc status=none
mv "$picture" "${picture%/*}/ring-$running.tasks"
picture=${picture%/*}/ring-$running.tasks
pid=$running
look ring
says "^ring \(pid $pid, was ended after "
look
says "^ring \(pid $pid, was ended after "
kill "$running"
wait "$running" 2>/dev/null || true
running=
echo "ok   a program whose number another process has"

# (The header's page stays: a picture of another version is not read.)
size=$(($(stat -c %s "$picture") - 4096))
for byte in 376 377 002 200 020; do
  head -c "$size" /dev/zero | tr '\0' "\\$byte" | dd of="$picture" bs=4096 seek=1 conv=notrunc status=none
  look "$pid"
  says "^ring \(pid $pid, was ended after "
done
echo "ok   a picture written over"

"$compiler" --quiet tests/threads/task_scope_sum_runtime.mlx -o "$work/sums"
look "$work/sums"
says "^$work/sums does not run; its block literals: [0-9]+$" \
  '^  tests/threads/task_scope_sum_runtime.mlx:[0-9]+:[0-9]+  scope -> !u64, captures middle: u64 by reference \([0-9]+ B\), over when the call returns$' \
  '^  tests/threads/task_scope_sum_runtime.mlx:[0-9]+:[0-9]+  task -> !void, captures cells: Cells by reference, mine: usize by copy \([0-9]+ B\), over with the scope of line [0-9]+$'
echo "ok   the block literals of a program that does not run"

# (For a name codemap reads every program that lies beside it: one that is
# still being written says any number. The offset of its sections:)
cp "$work/sums" "$work/broken"
head -c 7 /dev/zero | tr '\0' '\377' | dd of="$work/broken" bs=1 seek=41 conv=notrunc status=none
look "$work/broken"
look broken
echo "ok   a broken program beside it"
echo "check_codemap_tasks.sh: all checks passed"
