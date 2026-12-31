#!/usr/bin/env bash
# The crash reports of every program (std/src/crash.mlx) end to end, on
# tests/support/crash_report.mlx and on mlx-cc:
#   - the compiler names every function path:line:name in the symbol table,
#     and its line table says the line of each address;
#   - a failed runtime check, a bad store, a stack overflow, an abort, a
#     failure (crash.fail) and a full value arena each say the
#     function they happened in and the functions that called it;
#   - what the program said it was doing (crash.context, contextAt) is
#     said after the reason, and left out when its memory is gone;
#   - a trap in a task names the literal, `path:line:task`, the worker of
#     the pool that ran it and where it was spawned, and `mlx-codemap
#     crashes` counts such crashes by the task;
#   - each crash is kept as a line in $XDG_STATE_HOME/mlx/crashes.log,
#     the context with the reason;
#   - a report whose handler fails (made to, at each place: naming a
#     frame, before the reason, after the report is out, twice, without
#     memory) still says the signal, the address and the frames it has;
#   - every report of a program with a build id (mlx-cc's) says it after
#     its frames, also one that failed naming them, which
#     mlx-name-frames then names from the program's twin;
#   - every program build.mlx declares installs the report (crash.install
#     first thing in main), every Wayland client watches its connection
#     (std.wayland.crash.watch);
#   - a crash of mlx-cc (a C program it still cannot compile: a 64 KiB
#     array member initialised with { 0 }) names the compiler, the function
#     and the file:line being compiled, and `mlx-codemap crashes` lists it
#     on that function, as it lists the probe's.
#
#   tools/check_crash_report.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && cat "$2" >&2; exit 1; }

"$compiler" --quiet tests/support/crash_report.mlx -o "$work/crashy"
if command -v nm > /dev/null; then
    nm "$work/crashy" > "$work/symbols"
    grep -q ' tests/support/crash_report.mlx:16:middle$' "$work/symbols" || fail "no symbol for middle" "$work/symbols"
    grep -q ' _start$' "$work/symbols" || fail "no symbol for _start" "$work/symbols"
    echo "ok   the symbol table names functions path:line:name"
fi

run() {
    set +e
    XDG_STATE_HOME="$work/state" "$work/crashy" "$1" > "$work/$1.out" 2>&1
    status=$?
    set -e
    [[ $status -eq $2 ]] || fail "crashy $1 exited $status, not $2" "$work/$1.out"
}

run index 132
grep -q '^crashy: crashed: illegal instruction' "$work/index.out" || fail "no crash line" "$work/index.out"
grep -q '^  at tests/support/crash_report.mlx:16:middle+0x[0-9a-f]* at tests/support/crash_report.mlx:13$' "$work/index.out" || fail "the failed check is not placed in middle, line 13 (pick, inlined)" "$work/index.out"
grep -q '^  from tests/support/crash_report.mlx:31:main+0x[0-9a-f]* at tests/support/crash_report.mlx:38$' "$work/index.out" || fail "main (line 38) is not among the callers" "$work/index.out"
grep -q '^  while ' "$work/index.out" && fail "a program that said no context has a while line" "$work/index.out"
echo "ok   a failed runtime check names its function, the callers and their lines"

run null 139
grep -q 'segmentation fault touching 0x8$' "$work/null.out" || fail "no fault address" "$work/null.out"
grep -q '^  at tests/support/crash_report.mlx:21:store+0x[0-9a-f]* at tests/support/crash_report.mlx:22$' "$work/null.out" || fail "the fault is not placed in store, line 22" "$work/null.out"
echo "ok   a bad store names its function"

run deep 139
grep -q 'the stack ran out' "$work/deep.out" || fail "the overflow is not recognised" "$work/deep.out"
grep -q '^  from tests/support/crash_report.mlx:25:deeper+0x[0-9a-f]* at tests/support/crash_report.mlx:28 ([0-9]* more times)$' "$work/deep.out" || fail "the recursion is not said once" "$work/deep.out"
echo "ok   a stack overflow names the recursion once"

run abort 134
grep -q '^crashy: crashed: aborted' "$work/abort.out" || fail "an abort is not reported" "$work/abort.out"
grep -q '^  from tests/support/crash_report.mlx:[0-9]*:main+0x' "$work/abort.out" || fail "the abort does not name main" "$work/abort.out"
echo "ok   an abort (a C library giving up) is reported too"

run fail 1
grep -q '^crashy: failed: the compositor ended the connection (a test)$' "$work/fail.out" || fail "a failure (crash.fail) is not reported" "$work/fail.out"
grep -q '^  at tests/support/crash_report.mlx:[0-9]*:main+0x' "$work/fail.out" || fail "the failure does not name main" "$work/fail.out"
echo "ok   a failure the program cannot go on after (crash.fail) is reported with its callers"

# The handler's own values come from the value arena too: when the program
# filled it, the handler takes room of its own and says so.
# The handler itself faulting while it names the frames (made to): it
# runs again, says the original crash, the frames as files and offsets,
# and what failed, and ends as the original crash would have.
run broken 132
grep -q '^crashy: crashed: illegal instruction (a failed runtime check' "$work/broken.out" || fail "a fault in the handler loses the original crash" "$work/broken.out"
grep -q '^  at crashy+0x[0-9a-f]*$' "$work/broken.out" || fail "a fault in the handler does not give the frames as file and offset" "$work/broken.out"
grep -q '^  from crashy+0x[0-9a-f]*$' "$work/broken.out" || fail "a fault in the handler drops the callers" "$work/broken.out"
grep -q '^  (the report failed naming the frames: signal 11 at [^ ]* in the crash handler; the frames from there are unnamed)$' "$work/broken.out" || fail "a fault in the handler is not said" "$work/broken.out"
echo "ok   a fault in the crash handler itself still reports the original crash, its frames unnamed"

# The other places the handler may fail at (made to: MLX_CRASH_TEST_FAULT,
# std.crash's testFault, read at the program's start), each still saying
# the signal, the address and the frames it has. Their records are kept
# apart from the nine counted below.
run_fault() { # FAULT HOW STATUS
    set +e
    MLX_CRASH_TEST_FAULT=$1 XDG_STATE_HOME="$work/state_fault" "$work/crashy" "$2" > "$work/fault$1.out" 2>&1
    status=$?
    set -e
    [[ $status -eq $3 ]] || fail "crashy $2 with the handler failing at $1 exited $status, not $3" "$work/fault$1.out"
}
# Part-way (naming the second frame): the first stays named, the rest are
# the file and the offset.
run_fault 2 index 132
grep -q '^crashy: crashed: illegal instruction (a failed runtime check' "$work/fault2.out" || fail "a report that failed part-way loses the original crash" "$work/fault2.out"
grep -q '^  at tests/support/crash_report.mlx:16:middle+0x[0-9a-f]* at tests/support/crash_report.mlx:13$' "$work/fault2.out" || fail "a report that failed part-way loses the frame it had named" "$work/fault2.out"
[[ $(grep -c '^  from crashy+0x[0-9a-f]*$' "$work/fault2.out") -eq 2 ]] || fail "a report that failed part-way does not give the rest of the frames as file and offset" "$work/fault2.out"
grep -q '^  (the report failed naming the frames: signal 11 at [^ ]* in the crash handler; the frames from there are unnamed)$' "$work/fault2.out" || fail "a report that failed part-way does not say so" "$work/fault2.out"
grep -q "	crashy	illegal instruction ([^	]*)	tests/support/crash_report.mlx:16:middle+0x[0-9a-f]* at tests/support/crash_report.mlx:13	crashy+0x[0-9a-f]*	crashy+0x[0-9a-f]*\$" "$work/state_fault/mlx/crashes.log" || fail "a report that failed part-way is not kept with the frames it has" "$work/state_fault/mlx/crashes.log"
# Before the reason is said: the signal and the address stand in for it,
# the place it stopped at is the one frame.
run_fault 3 null 139
[[ $(sed -n 1p "$work/fault3.out") == "crashy: crashed: signal 11 touching 0x8" ]] || fail "a report that failed before its reason does not say the signal and the address" "$work/fault3.out"
[[ $(sed -n 2p "$work/fault3.out") =~ ^"  at crashy+0x"[0-9a-f]+$ ]] || fail "a report that failed before its reason does not say where the program stopped" "$work/fault3.out"
grep -q '^  (the report failed before it had the callers: signal 11 at [^ ]* in the crash handler)$' "$work/fault3.out" || fail "a report that failed before its reason does not say so" "$work/fault3.out"
# After the report is out (keeping the record): said once, nothing again.
run_fault 4 index 132
[[ $(grep -c '^crashy: crashed: ' "$work/fault4.out") -eq 1 && $(grep -c '^  at ' "$work/fault4.out") -eq 1 ]] || fail "a fault after the report is out says it again" "$work/fault4.out"
grep -q '^  from tests/support/crash_report.mlx:31:main+0x[0-9a-f]* at tests/support/crash_report.mlx:38$' "$work/fault4.out" || fail "a fault after the report is out loses the report" "$work/fault4.out"
grep -q 'the report failed' "$work/fault4.out" && fail "a fault after the report is out is said as a failure naming the frames" "$work/fault4.out"
# Twice (the run that says a failed report fails too): the reason the
# first run said, the frames as their addresses.
run_fault 5 null 139
grep -q '^crashy: crashed: segmentation fault touching 0x8$' "$work/fault5.out" || fail "a report that failed twice loses the original crash" "$work/fault5.out"
grep -q '^  at 0x[0-9a-f]*$' "$work/fault5.out" && [[ $(grep -c '^  from 0x[0-9a-f]*$' "$work/fault5.out") -eq 2 ]] || fail "a report that failed twice does not give the frames as addresses" "$work/fault5.out"
grep -q '^  (the report failed twice, the second time of signal 11 in the crash handler; the frames from there are their addresses)$' "$work/fault5.out" || fail "a report that failed twice does not say so" "$work/fault5.out"
# Without memory for the report (every byte the process may have is
# mapped): one line, the signal, the address and where it stopped.
set +e
(ulimit -v 4194304 && XDG_STATE_HOME="$work/state_fault" exec "$work/crashy" starved) > "$work/starved.out" 2>&1
status=$?
set -e
[[ $status -eq 139 ]] || fail "crashy starved exited $status, not 139" "$work/starved.out"
grep -q '^crashy: crashed: signal 11 touching 0x8 at 0x[0-9a-f]* (no memory to say more)$' "$work/starved.out" || fail "a crash without memory for its report does not say the signal, the address and the place" "$work/starved.out"
# A failure then: its reason, which it brought along.
set +e
(ulimit -v 4194304 && XDG_STATE_HOME="$work/state_fault" exec "$work/crashy" memory) > "$work/memory.out" 2>&1
status=$?
set -e
[[ $status -eq 1 ]] || fail "crashy memory exited $status, not 1" "$work/memory.out"
grep -q '^crashy: failed: no memory for a drawer (no memory to say more)$' "$work/memory.out" || fail "a failure without memory for its report does not say its reason" "$work/memory.out"
echo "ok   a report that fails part-way, before its reason, after it is out, twice or for want of memory still says the signal, the address and the frames it has"

run values 132
grep -q "^crashy: crashed: illegal instruction (the values' arena is full" "$work/values.out" || fail "a full value arena is not said" "$work/values.out"
grep -q '^  at tests/support/crash_report.mlx:[0-9]*:hoard+0x' "$work/values.out" || fail "the full arena does not name hoard" "$work/values.out"
echo "ok   a full value arena is said, in the function that asked for more"

# What the program said it was doing (crash.contextAt, as the compilers
# say the file and line they read): a line of its own after the reason,
# before the frames.
run context 132
grep -q '^crashy: crashed: illegal instruction' "$work/context.out" || fail "no crash line with a context" "$work/context.out"
[[ $(sed -n 2p "$work/context.out") == "  while compiling src/widget.c:12" ]] || fail "the context is not said after the reason" "$work/context.out"
grep -q '^  at tests/support/crash_report.mlx:16:middle+0x' "$work/context.out" || fail "the crash with a context does not name middle" "$work/context.out"
echo "ok   what the program was doing (crash.contextAt) is said after the reason"

# A context pointing at memory the program gave back is left out, not
# read: the report still names the function.
run where 139
grep -q '^crashy: crashed: segmentation fault touching 0x10$' "$work/where.out" || fail "the crash with a gone context has no crash line" "$work/where.out"
grep -q '^  while ' "$work/where.out" && fail "a context in unmapped memory was read" "$work/where.out"
grep -q '^  at tests/support/crash_report.mlx:21:store+0x' "$work/where.out" || fail "the crash with a gone context does not name store" "$work/where.out"
echo "ok   a context whose memory is gone is left out of the report"

# A task that fails: the literal's function is named after its place, and
# of one a worker of the pool ran the worker and the place it came from are
# said; `mlx-codemap crashes` puts the crashes of one task together.
"$compiler" --quiet tests/support/crash_report_task.mlx -o "$work/crashy_task" || fail "the task probe does not build"
run_task() {
    set +e
    XDG_STATE_HOME="$work/state_task" timeout 60 "$work/crashy_task" "$1" > "$work/task.$1.out" 2>&1
    status=$?
    set -e
    [[ $status -eq 132 ]] || fail "crashy_task $1 exited $status, not 132" "$work/task.$1.out"
}
run_task typed
grep -q '^  at tests/support/crash_report_task.mlx:19:task+0x[0-9a-f]* at tests/support/crash_report_task.mlx:20$' "$work/task.typed.out" || fail "a failed check in a task literal is not placed in path:line:task" "$work/task.typed.out"
run_task worker
run_task worker
grep -q '^  on thread [0-9]* "task [0-9]*"$' "$work/task.worker.out" || fail "the report does not name the worker's thread" "$work/task.worker.out"
grep -q '^  in a task, on a worker of the pool$' "$work/task.worker.out" || fail "the report does not say that a worker ran the task" "$work/task.worker.out"
grep -q '^  at tests/support/crash_report_task.mlx:26:reads+0x[0-9a-f]* at tests/support/crash_report_task.mlx:27$' "$work/task.worker.out" || fail "the task's failure is not placed in reads, line 27" "$work/task.worker.out"
grep -q '^  spawned at tests/support/crash_report_task.mlx:38:worker+0x[0-9a-f]* at tests/support/crash_report_task.mlx:41$' "$work/task.worker.out" || fail "the report does not say where the task was spawned" "$work/task.worker.out"
run_task crew
grep -q '^  spawned at tests/support/crash_report_task.mlx:46:piece+0x1 at tests/support/crash_report_task.mlx:46$' "$work/task.crew.out" || fail "the report does not name the crew's piece" "$work/task.crew.out"
"$compiler" --quiet tools/codemap/main.mlx -o "$work/codemap" || fail "mlx-codemap does not build"
XDG_STATE_HOME="$work/state_task" "$work/codemap" -C "$repo_root" crashes tests/support/crash_report_task.mlx > "$work/task.crashes" || fail "mlx-codemap crashes failed"
grep -q '^task spawned at tests/support/crash_report_task.mlx:38:13: function worker .* (crashy_task crashed in it 2x)$' "$work/task.crashes" || fail "mlx-codemap crashes does not put the crashes of a task together" "$work/task.crashes"
echo "ok   a task's failure names path:line:task, the worker and where the task was spawned; mlx-codemap crashes counts them by task"

log="$work/state/mlx/crashes.log"
[[ -f "$log" ]] || fail "no crashes.log"
[[ $(wc -l < "$log") -eq 9 ]] || fail "crashes.log does not hold nine crashes" "$log"
awk -F'\t' '$1 != "crash" || $2 !~ /^[0-9]+$/ || $3 != "crashy" || NF < 5 { bad = 1 } END { exit bad }' "$log" || fail "crashes.log lines are not crash/time/program/reason/frames" "$log"
grep -q "	tests/support/crash_report.mlx:16:middle+0x[0-9a-f]* at tests/support/crash_report.mlx:13	" "$log" || fail "the kept crash has no frames" "$log"
grep -q "	illegal instruction ([^	]*), while compiling src/widget.c:12	tests/support/crash_report.mlx:16:middle" "$log" || fail "the kept crash does not have the context with its reason" "$log"
echo "ok   every crash is kept in \$XDG_STATE_HOME/mlx/crashes.log, the context with the reason"

# The rule: every program build.mlx declares (its root module) installs the
# crash report first thing in main, so a crash anywhere on the system is
# said and kept for MLX Observatory. The Android packages are left out:
# their entry is the activity's, and std.crash's handler is x86-64's; so is
# brixOS's kernel, which is no process (it reports its own faults), and so
# are priv and its service: the report writes the registers, and a password
# may be in theirs (projects/brix/priv/service.mlx).
# The coreutils install it through projects/coreutils' shared modules
# (digest_cli.mlx for the sums) or their own main.
missing=$(grep -oE '(Build\.)?program\(b, ([a-z_]+, )?"[^"]+", "[^"]+"' build.mlx | sed 's/.*", "//; s/"$//' | sort -u | while read -r root; do
    [[ "$root" == *coreutils* || "$root" == *android* || "$root" == projects/brix/kernel/main.mlx || "$root" == projects/brix/priv/@(main|service).mlx ]] && continue
    grep -qE 'crash[a-z_]*\.install\(' "$root" || echo "$root"
done)
[[ -z "$missing" ]] || fail "these programs do not install the crash report (std.crash install() first in main): $missing"
for utility in projects/coreutils/*/main.mlx; do
    grep -qE 'crash[a-z_]*\.install\(|digest_cli\.' "$utility" || fail "$utility does not install the crash report"
done
echo "ok   every program build.mlx declares installs the crash report"

# mlx-cc: a crash of the C compiler names it, the function it was in and
# the file:line it was compiling (crash.contextAt in compiler/cc). The
# input is one it still crashes on (a stack overflow in the types of a
# 64 KiB array member initialised with { 0 }); the day it compiles, the
# report of a compiler crash is what the probe above checked.
mkdir -p "$work/cc"
"$compiler" --quiet compiler/cc/main.mlx -o "$work/cc/mlx-cc" || fail "mlx-cc does not build"
"$compiler" --quiet compiler/ld/main.mlx -o "$work/cc/mlx-ld" || fail "mlx-ld does not build"
ln -s "$repo_root/compiler/cc/include" "$work/cc/include"
printf 'typedef struct { char buffer[65536]; int n; } Async;\nint main(void) { Async a = { 0 }; return a.n; }\n' > "$work/async.c"
set +e
# (-c: the crash is the compiler's; a link would need mlxlibc beside it.)
(cd "$work" && XDG_STATE_HOME="$work/state" "$work/cc/mlx-cc" -c async.c -o "$work/async.o" > "$work/cc.out" 2>&1)
cc_status=$?
set -e
if [[ $cc_status -eq 0 ]]; then
    echo "ok   mlx-cc compiles the 64 KiB array member now (the crash it was checked on is gone)"
    cc_crashed=0
else
    [[ $cc_status -ge 128 ]] || fail "mlx-cc exited $cc_status on async.c, neither compiling nor crashing" "$work/cc.out"
    grep -q '^mlx-cc: crashed: ' "$work/cc.out" || fail "the crash of mlx-cc is not reported as mlx-cc's" "$work/cc.out"
    grep -q '^  while compiling async.c:2$' "$work/cc.out" || fail "the crash of mlx-cc does not say the file and line being compiled" "$work/cc.out"
    grep -q '^  at compiler/cc/[a-z0-9_]*\.mlx:[0-9]*:[A-Za-z0-9_]*+0x[0-9a-f]* at compiler/cc/' "$work/cc.out" || fail "the crash of mlx-cc does not name its function" "$work/cc.out"
    grep -q "	mlx-cc	[^	]*, while compiling async.c:2	compiler/cc/" "$log" || fail "the crash of mlx-cc is not kept with its context" "$log"
    echo "ok   a crash of mlx-cc names it, its function and the file:line it was compiling"
    cc_crashed=1
fi

# mlx-cc's programs: the linker writes their symbol table (link.mlx), the
# locals first, every function and variable with its type, binding and
# size, and the line table of where each function was defined; on
# mlxlibc a crash names each frame's function, a C++ one mangled and as
# it is written (std.demangle), and where it was defined. -s leaves the
# tables out. The probes, here and below, are compiled without inlining
# (-fno-inline): the report names the functions called, not code inlined
# into another; the leaves (inner, poke, twice) still run without a frame
# of their own, and std.crash finds their callers at rsp.
tools/build_mlxlibc.sh --compiler "$compiler" --out "$work/libc" > "$work/libc.log" 2>&1 || fail "mlxlibc does not build" "$work/libc.log"
loader="$work/libc/libmlxc.so.1"
# and its headers made by mlx-cheaders (include/mlxlibc beside libc/,
# which mlx-cc wants with the loader).
"$compiler" --quiet compiler/cc/cheaders.mlx -o "$work/mlx-cheaders" || fail "mlx-cheaders does not build"
"$work/mlx-cheaders" "$work/include/mlxlibc" compiler/libc/api/*.mlx > /dev/null || fail "mlx-cheaders does not make mlxlibc's headers"
"$work/cc/mlx-cc" -fno-inline tests/support/crash_report_cc.c -o "$work/cc/crash_c" --dynamic-linker="$loader" 2> "$work/cc_c.err" || fail "the C probe does not build" "$work/cc_c.err"
"$work/cc/mlx-cc" -fno-inline -c tests/support/crash_report_cc.cpp -o "$work/cc/crash_cpp.o" 2> "$work/cc_cpp.err" || fail "the C++ probe does not compile" "$work/cc_cpp.err"
"$work/cc/mlx-cc" "$work/cc/crash_cpp.o" -o "$work/cc/crash_cpp" --dynamic-linker="$loader" 2>> "$work/cc_cpp.err" || fail "the C++ probe does not link" "$work/cc_cpp.err"
"$work/cc/mlx-cc" "$work/cc/crash_cpp.o" -o "$work/cc/crash_cpp_stripped" -s --dynamic-linker="$loader" 2>> "$work/cc_cpp.err" || fail "the C++ probe does not link with -s" "$work/cc_cpp.err"
if command -v readelf > /dev/null; then
    readelf -SW "$work/cc/crash_cpp" > "$work/sections"
    readelf -sW "$work/cc/crash_cpp" > "$work/symtab"
    grep -q ' \.symtab ' "$work/sections" && grep -q ' \.strtab ' "$work/sections" && grep -q ' \.mlx_lines ' "$work/sections" || fail "mlx-cc's program has no .symtab, .strtab and .mlx_lines" "$work/sections"
    # sh_info: the first global, after every local.
    first_global=$(awk '$2 == ".symtab" { print $(NF - 1) }' "$work/sections")
    awk -v first="$first_global" '/^Symbol table .\.symtab/ { on = 1; next } on && $1 ~ /^[0-9]+:$/ { n = $1 + 0; if (($5 == "LOCAL") != (n < first)) bad = 1 } END { exit bad }' "$work/symtab" || fail "the symbol table's locals do not all come before its globals (sh_info $first_global)" "$work/symtab"
    for symbol in 'FUNC +WEAK .* _ZN8geometry9Holder<i>4pokeEPN8geometry5ShapeEi$' 'FUNC +GLOBAL .* _ZN8geometry7measureEPN8geometry5ShapeE$' 'FUNC +GLOBAL .* _start$' 'FUNC +LOCAL .* __mlxcc_init$' 'FUNC +LOCAL .* printf@plt$' 'OBJECT +LOCAL .* _ZN8geometry5depthE$' 'SECTION +LOCAL +DEFAULT +6 '; do
        grep -qE "$symbol" "$work/symtab" || fail "no symbol like '$symbol' in mlx-cc's program" "$work/symtab"
    done
    awk '/^Symbol table .\.symtab/ { on = 1; next } on && $4 == "FUNC" && $3 == 0 { bad = 1 } END { exit bad }' "$work/symtab" || fail "a function of mlx-cc's program has no size" "$work/symtab"
    readelf -SW "$work/cc/crash_cpp_stripped" > "$work/cc/crash_cpp_stripped.sections"
    grep -q ' \.symtab ' "$work/cc/crash_cpp_stripped.sections" && fail "-s left the symbol table in"
    echo "ok   mlx-cc's linker writes the symbol table (locals first, types, bindings, sizes) and the line table; -s leaves them out"
fi
run_cc() { # PROGRAM OUTPUT
    set +e
    XDG_STATE_HOME="$work/state" "$work/cc/$1" > "$work/$1.out" 2>&1
    status=$?
    set -e
    [[ $status -eq 139 ]] || fail "$1 exited $status, not 139" "$work/$1.out"
}
run_cc crash_c
grep -q '^crash_c: crashed: segmentation fault touching 0x0$' "$work/crash_c.out" || fail "no crash line for the C probe" "$work/crash_c.out"
grep -q '^  at inner+0x[0-9a-f]* defined at tests/support/crash_report_cc.c:8$' "$work/crash_c.out" || fail "the C crash is not placed in inner (line 8)" "$work/crash_c.out"
grep -q '^  from middle+0x[0-9a-f]* defined at tests/support/crash_report_cc.c:10$' "$work/crash_c.out" || fail "middle (line 10) is not among the C probe's callers" "$work/crash_c.out"
grep -q '^  from main+0x[0-9a-f]* defined at tests/support/crash_report_cc.c:12$' "$work/crash_c.out" || fail "main (line 12) is not among the C probe's callers" "$work/crash_c.out"
grep -q '^  from _start+0x' "$work/crash_c.out" || fail "_start is not named" "$work/crash_c.out"
# Its build id (the note mlx-ld writes) after the frames, in every
# report: which build it was.
[[ $(tail -n 1 "$work/crash_c.out") =~ ^"  crash_c build-id "[0-9a-f]{32}$ ]] || fail "the C probe's report does not end with its build id" "$work/crash_c.out"
echo "ok   a crash of mlx-cc's C program names its functions and where they were defined, and says its build id"
# A frameless leaf whose caller is reached from code without a frame
# pointer: the leaf's caller from rsp, then the words on the stack that
# point into code, as for any chain that ends at once.
"$work/cc/mlx-cc" -fno-inline tests/support/crash_report_chain.c -o "$work/cc/crash_chain" --dynamic-linker="$loader" 2> "$work/cc_chain.err" || fail "the chain probe does not build" "$work/cc_chain.err"
run_cc crash_chain
grep -q '^  at leaf+0x[0-9a-f]* defined at tests/support/crash_report_chain.c:9$' "$work/crash_chain.out" || fail "the chain probe's crash is not placed in leaf (line 9)" "$work/crash_chain.out"
grep -q '^  from trampoline+0x[0-9a-f]* defined at tests/support/crash_report_chain.c:11$' "$work/crash_chain.out" || fail "trampoline (line 11), the leaf's caller, is not named" "$work/crash_chain.out"
grep -q '^  from outer+0x[0-9a-f]* defined at tests/support/crash_report_chain.c:17$' "$work/crash_chain.out" || fail "outer (line 17) is not found on the stack past a caller without a frame pointer" "$work/crash_chain.out"
grep -q '^  from main+0x[0-9a-f]* defined at tests/support/crash_report_chain.c:19$' "$work/crash_chain.out" || fail "main (line 19) is not found on the stack past a caller without a frame pointer" "$work/crash_chain.out"
[[ $(grep -c '^  from trampoline+' "$work/crash_chain.out") -eq 1 ]] || fail "the leaf's caller is said twice" "$work/crash_chain.out"
echo "ok   past a leaf's caller reached without a frame pointer, the words on the stack still name the callers"
run_cc crash_cpp
grep -q '^  at _ZN8geometry9Holder<i>4pokeEPN8geometry5ShapeEi+0x[0-9a-f]* (geometry::Holder<int>::poke(geometry::Shape\*, int)) defined at tests/support/crash_report_cc.cpp:12$' "$work/crash_cpp.out" || fail "the C++ crash is not placed in Holder<int>::poke (line 12), mangled and demangled" "$work/crash_cpp.out"
grep -q '^  from _ZN8geometry7measureEPN8geometry5ShapeE+0x[0-9a-f]* (geometry::measure(geometry::Shape\*)) defined at tests/support/crash_report_cc.cpp:14$' "$work/crash_cpp.out" || fail "geometry::measure (line 14) is not among the callers" "$work/crash_cpp.out"
grep -q '^  from _Z5outeri+0x[0-9a-f]* (outer(int)) defined at tests/support/crash_report_cc.cpp:21$' "$work/crash_cpp.out" || fail "outer(int) (line 21) is not among the callers" "$work/crash_cpp.out"
grep -q "	_ZN8geometry7measureEPN8geometry5ShapeE+0x[0-9a-f]* (geometry::measure(geometry::Shape\*)) defined at tests/support/crash_report_cc.cpp:14	" "$log" || fail "crashes.log does not keep the C++ frames with their names" "$log"
echo "ok   a crash of mlx-cc's C++ program names its functions mangled and as written, and where they were defined"
run_cc crash_cpp_stripped
grep -q '^  at crash_cpp_stripped+0x[0-9a-f]*$' "$work/crash_cpp_stripped.out" || fail "the stripped program's frames are not named by the file and offset" "$work/crash_cpp_stripped.out"
echo "ok   a stripped program's frames are the file and the offset"
# The build id mlx-ld writes (a GNU build-id note, the same with -s and
# without): the stripped program's report says it after the frames, and
# mlx-name-frames names its frames from the twin with the symbols that
# says the same id, as the twin's own report names them.
id_line=$(grep -E '^  crash_cpp_stripped build-id [0-9a-f]{32} ' "$work/crash_cpp_stripped.out") || fail "the stripped program's report does not say its build id" "$work/crash_cpp_stripped.out"
if command -v readelf > /dev/null; then
    stripped_id=$(readelf -n "$work/cc/crash_cpp_stripped" | awk '/Build ID:/ { print $3 }')
    twin_id=$(readelf -n "$work/cc/crash_cpp" | awk '/Build ID:/ { print $3 }')
    [[ -n $stripped_id && $stripped_id == "$twin_id" ]] || fail "the stripped program's build id ($stripped_id) is not its twin's ($twin_id)"
    [[ $id_line == *" $stripped_id "* ]] || fail "the report's build id is not the program's ($stripped_id): $id_line"
fi
"$compiler" --quiet tools/name-frames/main.mlx -o "$work/mlx-name-frames" || fail "mlx-name-frames does not build"
mkdir -p "$work/twins"
cp "$work/cc/crash_cpp" "$work/twins/crash_cpp_stripped"
"$work/mlx-name-frames" "$work/crash_cpp_stripped.out" --symbols="$work/twins" > "$work/named.out" 2> "$work/named.err" || fail "mlx-name-frames left frames unnamed" "$work/named.err"
grep -q '^  at crash_cpp_stripped+0x[0-9a-f]*: _ZN8geometry9Holder<i>4pokeEPN8geometry5ShapeEi+0x[0-9a-f]* (geometry::Holder<int>::poke(geometry::Shape\*, int)) defined at tests/support/crash_report_cc.cpp:12$' "$work/named.out" || fail "mlx-name-frames does not name the stripped program's crash in Holder<int>::poke" "$work/named.out"
grep -q '^  from crash_cpp_stripped+0x[0-9a-f]*: _Z5outeri+0x[0-9a-f]* (outer(int)) defined at tests/support/crash_report_cc.cpp:21$' "$work/named.out" || fail "mlx-name-frames does not name outer(int) among the callers" "$work/named.out"
# A twin of another build names nothing.
mkdir -p "$work/twins/other"
"$work/cc/mlx-cc" -fno-inline tests/support/crash_report_cc.c -o "$work/twins/other/crash_cpp_stripped" --dynamic-linker="$loader" 2> "$work/other.err" || fail "the C probe does not build as another program" "$work/other.err"
if "$work/mlx-name-frames" "$work/crash_cpp_stripped.out" --symbols="$work/twins/other" > "$work/other.out" 2> "$work/other.err"; then fail "mlx-name-frames named frames from a twin of another build" "$work/other.out"; fi
grep -q 'is of another build' "$work/other.err" || fail "mlx-name-frames does not say the twin is of another build" "$work/other.err"
# A report without the id (of a program linked before mlx-ld wrote them,
# or its frames copied alone from a photo) is named from the first copy
# whose code agrees with it, a call before each of its return addresses:
# the copy of another build is passed over, and alone names nothing.
grep -v ' build-id ' "$work/crash_cpp_stripped.out" > "$work/noid.out"
"$work/mlx-name-frames" "$work/noid.out" --symbols="$work/twins/other" --symbols="$work/twins" > "$work/noid.named" 2> "$work/noid.err" || fail "mlx-name-frames left the frames of a report without a build id unnamed" "$work/noid.err"
grep -q 'twins/other/crash_cpp_stripped is of another build: [0-9]* of the report.s [0-9]* return addresses follow a call there' "$work/noid.err" || fail "mlx-name-frames does not pass over the copy of another build for a report without an id" "$work/noid.err"
grep -q '^  from crash_cpp_stripped+0x[0-9a-f]*: _Z5outeri+0x[0-9a-f]* (outer(int)) defined at tests/support/crash_report_cc.cpp:21$' "$work/noid.named" || fail "mlx-name-frames does not name a report without an id from the twin whose code agrees" "$work/noid.named"
if "$work/mlx-name-frames" "$work/noid.out" --symbols="$work/twins/other" > "$work/noid.other" 2>&1; then fail "mlx-name-frames named a report without an id from a copy of another build" "$work/noid.other"; fi
echo "ok   a stripped program's report says its build id, and mlx-name-frames names its frames from the twin that says the same (without an id: whose code agrees)"

# The id is in every report of such a program, whatever became of its
# frames. The handler made to fail (MLX_CRASH_TEST_FAULT, in mlxlibc's
# copy of std.crash) while it names them: the report says the id after
# the line that says so, and mlx-name-frames names it as the whole one.
run_cc_fault() { # PROGRAM FAULT
    set +e
    MLX_CRASH_TEST_FAULT=$2 XDG_STATE_HOME="$work/state_fault" "$work/cc/$1" > "$work/$1.fault$2.out" 2>&1
    status=$?
    set -e
    [[ $status -eq 139 ]] || fail "$1 with the handler failing at $2 exited $status, not 139" "$work/$1.fault$2.out"
}
run_cc_fault crash_cpp_stripped 1
grep -q '^  (the report failed naming the frames: signal 11 at [^ ]* in the crash handler; the frames from there are unnamed)$' "$work/crash_cpp_stripped.fault1.out" || fail "the stripped program's handler did not fail naming the frames" "$work/crash_cpp_stripped.fault1.out"
[[ $(tail -n 1 "$work/crash_cpp_stripped.fault1.out") == "$id_line" ]] || fail "a report that failed naming the frames does not end with the build id line of the whole one ($id_line)" "$work/crash_cpp_stripped.fault1.out"
"$work/mlx-name-frames" "$work/crash_cpp_stripped.fault1.out" --symbols="$work/twins" > "$work/fault1.named" 2> "$work/fault1.err" || fail "mlx-name-frames left frames of a report that failed naming them unnamed" "$work/fault1.err"
grep -q '^  at crash_cpp_stripped+0x[0-9a-f]*: _ZN8geometry9Holder<i>4pokeEPN8geometry5ShapeEi+0x[0-9a-f]* (geometry::Holder<int>::poke(geometry::Shape\*, int)) defined at tests/support/crash_report_cc.cpp:12$' "$work/fault1.named" || fail "mlx-name-frames does not name a report that failed naming its frames in Holder<int>::poke" "$work/fault1.named"
grep -q '^  from crash_cpp_stripped+0x[0-9a-f]*: _Z5outeri+0x[0-9a-f]* (outer(int)) defined at tests/support/crash_report_cc.cpp:21$' "$work/fault1.named" || fail "mlx-name-frames does not name outer(int) in a report that failed naming its frames" "$work/fault1.named"
# The program with its symbols, failing part-way: the frame it named
# stays, the rest are its file and the offset, which its own id names
# (the program is its own twin).
run_cc_fault crash_cpp 2
grep -q '^  at _ZN8geometry9Holder<i>4pokeEPN8geometry5ShapeEi+0x[0-9a-f]* (geometry::Holder<int>::poke(geometry::Shape\*, int)) defined at tests/support/crash_report_cc.cpp:12$' "$work/crash_cpp.fault2.out" || fail "a report that failed part-way loses the frame it had named" "$work/crash_cpp.fault2.out"
grep -q '^  from crash_cpp+0x[0-9a-f]*$' "$work/crash_cpp.fault2.out" || fail "a report that failed part-way does not give the rest as file and offset" "$work/crash_cpp.fault2.out"
[[ $(tail -n 1 "$work/crash_cpp.fault2.out") =~ ^"  crash_cpp build-id "[0-9a-f]{32}" (its frames named from the twin with symbols: mlx-name-frames REPORT)"$ ]] || fail "a report that failed part-way does not end with its build id and what names its frames" "$work/crash_cpp.fault2.out"
"$work/mlx-name-frames" "$work/crash_cpp.fault2.out" --symbols="$work/cc" > "$work/fault2.named" 2> "$work/fault2.err" || fail "mlx-name-frames left frames of a report that failed part-way unnamed" "$work/fault2.err"
grep -q '^  from crash_cpp+0x[0-9a-f]*: _ZN8geometry7measureEPN8geometry5ShapeE+0x[0-9a-f]* (geometry::measure(geometry::Shape\*)) defined at tests/support/crash_report_cc.cpp:14$' "$work/fault2.named" || fail "mlx-name-frames does not name the frames a report left when it failed part-way" "$work/fault2.named"
grep -q '^  at _ZN8geometry9Holder<i>4pokeEPN8geometry5ShapeEi+0x[0-9a-f]* (geometry::Holder<int>::poke(geometry::Shape\*, int)) defined at tests/support/crash_report_cc.cpp:12$' "$work/fault2.named" || fail "mlx-name-frames changed the frame the report had named" "$work/fault2.named"
# Before the reason: the signal, the address, the place it stopped at,
# and the id that names it.
run_cc_fault crash_cpp_stripped 3
grep -q '^crash_cpp_strip[a-z]*: crashed: signal 11 touching 0x0$' "$work/crash_cpp_stripped.fault3.out" || fail "the stripped program's report that failed before its reason does not say the signal and the address" "$work/crash_cpp_stripped.fault3.out"
[[ $(tail -n 1 "$work/crash_cpp_stripped.fault3.out") == "$id_line" ]] || fail "a report that failed before its reason does not end with the build id" "$work/crash_cpp_stripped.fault3.out"
"$work/mlx-name-frames" "$work/crash_cpp_stripped.fault3.out" --symbols="$work/twins" > "$work/fault3.named" 2> "$work/fault3.err" || fail "mlx-name-frames left the frame of a report that failed before its reason unnamed" "$work/fault3.err"
grep -q '^  at crash_cpp_stripped+0x[0-9a-f]*: _ZN8geometry9Holder<i>4pokeEPN8geometry5ShapeEi+0x' "$work/fault3.named" || fail "mlx-name-frames does not name where a report that failed before its reason stopped" "$work/fault3.named"
# Twice: the frames are addresses, and the id still says which build.
run_cc_fault crash_cpp_stripped 5
grep -q '^  (the report failed twice, ' "$work/crash_cpp_stripped.fault5.out" || fail "the stripped program's handler did not fail twice" "$work/crash_cpp_stripped.fault5.out"
[[ $(tail -n 1 "$work/crash_cpp_stripped.fault5.out") == "${id_line%% (*}" ]] || fail "a report that failed twice does not end with the build id" "$work/crash_cpp_stripped.fault5.out"
# A report whose frames are all named says the id alone, and
# mlx-name-frames leaves it as it is, also where a function is called as
# its program (the C probe as "middle": the report gives that name an id).
[[ $(tail -n 1 "$work/crash_cpp.out") =~ ^"  crash_cpp build-id "[0-9a-f]{32}$ ]] || fail "the C++ probe's report does not end with its build id" "$work/crash_cpp.out"
cp "$work/cc/crash_c" "$work/cc/middle"
set +e
XDG_STATE_HOME="$work/state_fault" "$work/cc/middle" > "$work/middle.out" 2>&1
set -e
grep -q '^  from middle+0x[0-9a-f]* defined at tests/support/crash_report_cc.c:10$' "$work/middle.out" && grep -qE '^  middle build-id [0-9a-f]{32}$' "$work/middle.out" || fail "the C probe as middle does not name middle and say its build id" "$work/middle.out"
"$work/mlx-name-frames" "$work/middle.out" --symbols="$work/cc" > "$work/middle.named" 2> "$work/middle.err" || fail "mlx-name-frames failed on a report whose frames are all named" "$work/middle.err"
cmp -s "$work/middle.out" "$work/middle.named" || fail "mlx-name-frames changed a report whose frames are all named" "$work/middle.named"
echo "ok   every report of a program with a build id says it, also one that failed naming its frames, which mlx-name-frames names as the whole one"

# An inline function two objects define: the program has one definition of
# it, the first object's, and a call from the other object that crashes in
# it is named as that one, with its file.
"$work/cc/mlx-cc" -fno-inline -c tests/support/crash_report_inline_a.cpp -o "$work/cc/inline_a.o" 2> "$work/inline.err" || fail "the inline probe does not compile" "$work/inline.err"
"$work/cc/mlx-cc" -fno-inline -c tests/support/crash_report_inline_b.cpp -o "$work/cc/inline_b.o" 2>> "$work/inline.err" || fail "the inline probe does not compile" "$work/inline.err"
"$work/cc/mlx-cc" "$work/cc/inline_a.o" "$work/cc/inline_b.o" -o "$work/cc/crash_inline" --dynamic-linker="$loader" 2>> "$work/inline.err" || fail "the inline probe does not link" "$work/inline.err"
run_cc crash_inline
grep -q '^  at _Z5twicePi+0x[0-9a-f]* (twice(int\*)) defined at tests/support/crash_report_inline_a.cpp:4$' "$work/crash_inline.out" || fail "the crash in the program's definition of an inline function, called from another object, is not named" "$work/crash_inline.out"
grep -q '^  from _Z5fromBPi+0x[0-9a-f]* (fromB(int\*)) defined at tests/support/crash_report_inline_b.cpp:7$' "$work/crash_inline.out" || fail "the caller in the other object is not named" "$work/crash_inline.out"
echo "ok   the program's one definition of an inline function two objects have is named, called from either"

# At scale: a C++ program of a million and more functions (a generated
# object of 1,000,000 beside tests/support/crash_report_scale.cpp) that
# crashes 21 calls deep in functions with long template names, as
# webcore-dump did. mlxlibc's handler has the 64 KiB value arena of a
# --stack-arena export for its whole run: naming every frame (C++ names
# demangled) must not run it out, and the handler died of exactly that
# before (a failed check in nameInImage). Nothing calls the million: the
# linker is told to keep what nobody refers to.
awk -v n=1000000 'BEGIN { for (i = 0; i < n; i++) printf "int many_%d(int x) { return x + %d; }\n", i, i; printf "int many_functions(int x) { return many_%d(x) - %d; }\n", n - 1, n - 1 }' > "$work/many.c"
"$work/cc/mlx-cc" -c "$work/many.c" -o "$work/many.o" 2> "$work/many.err" || fail "the million functions do not compile" "$work/many.err"
rm -f "$work/many.c"
"$work/cc/mlx-cc" -fno-inline -c tests/support/crash_report_scale.cpp -o "$work/cc/scale.o" 2> "$work/scale.err" || fail "the scale probe does not compile" "$work/scale.err"
"$work/cc/mlx-cc" -Wl,--no-gc-sections "$work/cc/scale.o" "$work/many.o" -o "$work/cc/crash_scale" --dynamic-linker="$loader" 2>> "$work/scale.err" || fail "the scale probe does not link" "$work/scale.err"
rm -f "$work/many.o"
if command -v readelf > /dev/null; then
    symbols=$(readelf -SW "$work/cc/crash_scale" | awk '$2 == ".symtab" { print $6 }')
    (( 16#$symbols / 24 > 1000000 )) || fail "the scale probe's symbol table has fewer than a million symbols"
fi
run_cc crash_scale
[[ $(grep -c '^  from _ZN5scale[0-9]*Level<[0-9]*>4downE.*+0x[0-9a-f]* (scale::Level<[0-9]*>::down(_IO_FILE\*, scale::Nest<scale::Box<scale::Nest<scale::Box<scale::Nest<scale::Box<int>, 1> >, 2> >, [0-9]*>\*, long))' "$work/crash_scale.out") -eq 20 ]] || fail "the deep C++ frames of the scale probe are not all named and demangled" "$work/crash_scale.out"
grep -q '^  at _ZN5scale8Level<0>4downE.*(scale::Level<0>::down(' "$work/crash_scale.out" || fail "the scale probe's crash is not placed in Level<0>::down" "$work/crash_scale.out"
grep -q '^  from main+0x[0-9a-f]* defined at tests/support/crash_report_scale.cpp:[0-9]*$' "$work/crash_scale.out" || fail "main is not among the scale probe's callers" "$work/crash_scale.out"
grep -q 'the report failed' "$work/crash_scale.out" && fail "the handler failed naming the scale probe's frames" "$work/crash_scale.out"
echo "ok   a crash among a million functions, 21 frames of long C++ names deep, is named in full"

# mlx-codemap crashes (tools/codemap, installed also as mlx-codemap) lists
# the kept crashes on the functions of this tree.
"$compiler" --quiet tools/codemap/main.mlx -o "$work/codemap" || fail "codemap does not build"
XDG_STATE_HOME="$work/state" "$work/codemap" -C "$repo_root" crashes > "$work/crashes.txt" 2>&1 || fail "codemap crashes failed" "$work/crashes.txt"
grep -q '^tests/support/crash_report.mlx:16:13: function middle (crashed here 2x)$' "$work/crashes.txt" || fail "codemap crashes does not list middle with its two crashes" "$work/crashes.txt"
grep -q '^== crashy: illegal instruction ([^)]*), while compiling src/widget.c:12$' "$work/crashes.txt" || fail "codemap crashes does not show the context with the reason" "$work/crashes.txt"
if [[ $cc_crashed -eq 1 ]]; then
    grep -q '^compiler/cc/[a-z0-9_]*\.mlx:[0-9]*:[0-9]*: function [A-Za-z0-9_]* (crashed here 1x)$' "$work/crashes.txt" || fail "codemap crashes does not list the function mlx-cc crashed in" "$work/crashes.txt"
    grep -q '^== mlx-cc: .*, while compiling async.c:2$' "$work/crashes.txt" || fail "codemap crashes does not show the crash of mlx-cc with its context" "$work/crashes.txt"
fi
grep -q '^   from _ZN8geometry7measureEPN8geometry5ShapeE+0x[0-9a-f]* (geometry::measure(geometry::Shape\*)) defined at tests/support/crash_report_cc.cpp:14$' "$work/crashes.txt" || fail "codemap crashes does not show the C++ frames with their names" "$work/crashes.txt"
# A frame an older handler kept mangled is shown with its C++ name too.
printf 'crash\t1\told\tsegmentation fault touching 0x0\tsrc/old.cpp:3:_Z5outeri+0x1f\n' >> "$log"
XDG_STATE_HOME="$work/state" "$work/codemap" -C "$repo_root" crashes > "$work/crashes.txt" 2>&1 || fail "codemap crashes failed" "$work/crashes.txt"
grep -q '^   at src/old.cpp:3:_Z5outeri+0x1f (outer(int))$' "$work/crashes.txt" || fail "codemap crashes does not demangle a mangled frame kept without its name" "$work/crashes.txt"
echo "ok   mlx-codemap crashes lists the kept crashes on their functions"

# The rule: every Wayland client in projects/, examples/ and tools/ watches
# its connection (std.wayland.crash.watch, right after it connects), so a protocol error
# or a request on an object that is gone is reported and kept like a
# crash instead of the program just ending. (tests/ exercise the library's
# own failure handling.)
missing=$(grep -rlE 'Display\.(connect|connectTo|connectToHandle)\(' --include=*.mlx projects examples tools | while read -r file; do grep -q 'wayland_crash\.watch(' "$file" || echo "$file"; done)
[[ -z "$missing" ]] || fail "these Wayland clients do not watch their connection (std.wayland.crash.watch after connecting): $missing"
echo "ok   every Wayland client watches its connection (std.wayland.crash.watch)"
