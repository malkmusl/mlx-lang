#!/usr/bin/env bash
# std.crash's reports in brixOS (std/src/crash.mlx), as good as the host's:
# tests/support/crash_report.mlx, the program tools/check_crash_report.sh
# crashes on the host, built for brixOS and run from flux in QEMU. brixOS
# has no /proc/self/maps and no /proc/self/comm and maps no files through
# its Linux layer; the report finds its way without them (the program's
# own file says where its segments are and what it is called, and is read
# into memory for its symbol and line tables):
#   - a store through address 0 three calls below main names the program,
#     the fault's address, the function, each caller and their lines, also
#     in a program that takes brixOS's events itself (std.events);
#   - a failed runtime check, an abort, a stack overflow (the recursion
#     said once) and a full value arena are said as on the host;
#   - a failure (crash.fail) is reported with its callers (fail calls the
#     handler: a signal with its reason cannot be queued there);
#   - what the program said it was doing is said after the reason, and
#     left out when its memory is gone (mincore says so);
#   - a fault in the handler itself still reports the original crash, its
#     frames as the file and the offset; one before the reason is said
#     still says the signal and the address, and a second one the frames
#     as their addresses;
#   - a program mlx-cc linked with -s (as Voyager is in brixOS's image), on
#     mlxlibc, says its build id after its frames (read from its first
#     page, which the report's own lines of its segments say where it is),
#     and mlx-name-frames names them from its twin with the symbols, also
#     when its handler failed naming them (left out without
#     mlx-out/bin/mlx-cc);
#   - a C program's thread that runs its stack out (the stack pointer is
#     in the reserved guard below it then) has a whole report, the
#     recursion said once, also behind a signal handler of the program's
#     own (left out the same way);
#   - each ends with the status it has on the host, and none made a
#     system call brixOS lacks.
#
#   tools/check_brix_crash.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
cc=${MLX_CC:-mlx-out/bin/mlx-cc}

if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip brixOS: no qemu-system-x86_64"
    exit 0
fi

work=$(mktemp -d)
qemu_pid=
cleanup() {
    exec 3>&- 2> /dev/null || true
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-$work/serial.txt}" ]] && cat -v "${2:-$work/serial.txt}" | tail -n 30 >&2; exit 1; }

brix=--target=x86_64-brixos
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix tests/support/crash_report.mlx -o "$work/crashy"
# mlx-cc's C++ probe linked with -s, and its twin with the symbols (in
# twins/, under the stripped one's name, for mlx-name-frames).
stripped=()
if [[ -x $cc ]]; then
    "$compiler" --quiet $brix --plugin --stack-arena --no-libc --soname=libmlxc.so.1 --entry=__mlx_start --init=__mlx_init \
        compiler/libc/libc.mlx -o "$work/libmlxc.so.1"
    mkdir -p "$work/twins"
    "$cc" -fno-inline -c tests/support/crash_report_cc.cpp -o "$work/crash_cpp.o" 2> "$work/cc.err" || fail "the C++ probe does not compile" "$work/cc.err"
    "$cc" "$work/crash_cpp.o" -o "$work/twins/crash_cpp_stripped" --dynamic-linker=/system/programs/libmlxc.so.1 2> "$work/cc.err" || fail "the C++ probe does not link" "$work/cc.err"
    "$cc" "$work/crash_cpp.o" -s -o "$work/crash_cpp_stripped" --dynamic-linker=/system/programs/libmlxc.so.1 2> "$work/cc.err" || fail "the C++ probe does not link with -s" "$work/cc.err"
    "$compiler" --quiet tools/name-frames/main.mlx -o "$work/mlx-name-frames"
    "$cc" -fno-inline tests/support/crash_report_worker.c -o "$work/crash_worker" --dynamic-linker=/system/programs/libmlxc.so.1 2> "$work/cc.err" || fail "the thread's probe does not build" "$work/cc.err"
    stripped=("libmlxc.so.1=$work/libmlxc.so.1" "crash_cpp_stripped=$work/crash_cpp_stripped" "crash_worker=$work/crash_worker")
fi
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "crashy=$work/crashy" ${stripped[@]+"${stripped[@]}"}
echo "ok   the kernel, flux and the crashing program for brixOS, and a boot image build"

rm -f "$work/input"
mkfifo "$work/input"
: > "$work/serial.txt"
qemu-system-x86_64 -m 256M -display none -monitor none -no-reboot -cpu max \
    -serial stdio -kernel "$work/brix.img" < "$work/input" > "$work/serial.txt" 2>&1 &
qemu_pid=$!
exec 3> "$work/input"

# The serial output with the line editor's redraws taken out: carriage
# returns as line ends, erase-to-end-of-line sequences dropped.
output() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
# Waits (up to 30 s) until the output has $2 (default 1) lines matching $1.
wait_for() {
    local tries=0 want=${2:-1}
    while (( $(output | grep -c -- "$1" || true) < want )); do
        (( tries++ < 300 )) || fail "no \"$1\" (x$want) on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}
prompts=0
# Runs `crashy $1` at the next prompt; what it wrote goes to $work/$1.out,
# and it must end with the status $2 (the host's: 128 + the signal, 1 for
# a failure).
run() {
    prompts=$((prompts + 1))
    wait_for '^root@brix:[^#]*# $' "$prompts"
    printf '%s\r' "echo @@ $1; crashy $1; echo @@ $1 ended \$?" >&3
    wait_for "^@@ $1 ended [0-9]*\$"
    output | sed -n "/^@@ $1\$/,/^@@ $1 ended /p" | sed '1d' | grep -v '^$' > "$work/$1.out"
    [[ $(tail -n 1 "$work/$1.out") == "@@ $1 ended $2" ]] || fail "crashy $1 did not end with status $2" "$work/$1.out"
}

# Runs the command line $3 at the next prompt (a program with what its
# environment has, MLX_CRASH_TEST_FAULT: where std.crash's handler is made
# to fail); what it wrote goes to $work/$1.out, and it must end with the
# status $2.
run_line() {
    prompts=$((prompts + 1))
    wait_for '^root@brix:[^#]*# $' "$prompts"
    printf '%s\r' "echo @@ $1; $3; echo @@ $1 ended \$?" >&3
    wait_for "^@@ $1 ended [0-9]*\$"
    output | sed -n "/^@@ $1\$/,/^@@ $1 ended /p" | sed '1d' | grep -v '^$' > "$work/$1.out"
    [[ $(tail -n 1 "$work/$1.out") == "@@ $1 ended $2" ]] || fail "\"$3\" did not end with status $2" "$work/$1.out"
}

wait_for '^brixOS: kernel at 0x200000'

# The program, the fault's address (a page fault, whatever si_code the
# kernel gives it), the function with its line, and every caller.
run zero 139
grep -q '^crashy: crashed: segmentation fault touching 0x0$' "$work/zero.out" || fail "the store through address 0 is not said, or not by the program's name" "$work/zero.out"
grep -q '^  registers r8=0x[0-9a-f]* .* rsp=0x[0-9a-f]*$' "$work/zero.out" || fail "no registers with the fault" "$work/zero.out"
grep -q '^  at tests/support/crash_report.mlx:21:store+0x[0-9a-f]* at tests/support/crash_report.mlx:22$' "$work/zero.out" || fail "the fault is not placed in store, line 22" "$work/zero.out"
grep -q '^  from tests/support/crash_report.mlx:87:inner+0x[0-9a-f]* at tests/support/crash_report.mlx:89$' "$work/zero.out" || fail "inner (line 89) is not among the callers" "$work/zero.out"
grep -q '^  from tests/support/crash_report.mlx:77:outer+0x[0-9a-f]* at tests/support/crash_report.mlx:81$' "$work/zero.out" || fail "outer (line 81) is not among the callers" "$work/zero.out"
grep -q '^  from tests/support/crash_report.mlx:31:main+0x[0-9a-f]* at tests/support/crash_report.mlx:35$' "$work/zero.out" || fail "main (line 35) is not among the callers" "$work/zero.out"
grep -q '^  from _start+0x[0-9a-f]*' "$work/zero.out" || fail "_start is not among the callers" "$work/zero.out"
echo "ok   a store through address 0 three calls deep names the program, the function, its callers and their lines"

# A program that takes events of brixOS's itself (std.events: the kernel
# then gives it its events, not signals) still has its report: a fault it
# did not claim goes to the handler the report installed.
run events 139
grep -q '^crashy: crashed: segmentation fault touching 0x0$' "$work/events.out" || fail "a program that claimed an event has no crash report" "$work/events.out"
grep -q '^  at tests/support/crash_report.mlx:21:store+0x[0-9a-f]* at tests/support/crash_report.mlx:22$' "$work/events.out" || fail "the fault of a program that claimed an event is not placed in store" "$work/events.out"
grep -q '^  from tests/support/crash_report.mlx:31:main+0x[0-9a-f]* at tests/support/crash_report.mlx:35$' "$work/events.out" || fail "main is not among the callers of a program that claimed an event" "$work/events.out"
echo "ok   a program that takes brixOS's events itself keeps its crash report"

run index 132
grep -q '^crashy: crashed: illegal instruction (a failed runtime check' "$work/index.out" || fail "no crash line" "$work/index.out"
grep -q '^  at tests/support/crash_report.mlx:16:middle+0x[0-9a-f]* at tests/support/crash_report.mlx:13$' "$work/index.out" || fail "the failed check is not placed in middle, line 13 (pick, inlined)" "$work/index.out"
grep -q '^  from tests/support/crash_report.mlx:31:main+0x[0-9a-f]* at tests/support/crash_report.mlx:38$' "$work/index.out" || fail "main (line 38) is not among the callers" "$work/index.out"
grep -q '^  while ' "$work/index.out" && fail "a program that said no context has a while line" "$work/index.out"
echo "ok   a failed runtime check names its function, the callers and their lines"

run abort 134
grep -q '^crashy: crashed: aborted' "$work/abort.out" || fail "an abort is not reported" "$work/abort.out"
grep -q '^  from tests/support/crash_report.mlx:[0-9]*:main+0x' "$work/abort.out" || fail "the abort does not name main" "$work/abort.out"
echo "ok   an abort is reported too"

# The reason cannot come with a queued signal here (no rt_tgsigqueueinfo):
# fail() calls the handler itself, from its own frame, and asks the kernel
# for nothing.
run fail 1
grep -q '^crashy: failed: the compositor ended the connection (a test)$' "$work/fail.out" || fail "a failure (crash.fail) is not reported" "$work/fail.out"
grep -q '^  at tests/support/crash_report.mlx:[0-9]*:main+0x' "$work/fail.out" || fail "the failure does not name main" "$work/fail.out"
grep -q ':fail+0x' "$work/fail.out" && fail "the failure's report starts in fail itself" "$work/fail.out"
echo "ok   a failure the program cannot go on after (crash.fail) is reported with its callers"

run deep 139
grep -q 'the stack ran out' "$work/deep.out" || fail "the overflow is not recognised" "$work/deep.out"
grep -q '^  from tests/support/crash_report.mlx:25:deeper+0x[0-9a-f]* at tests/support/crash_report.mlx:28 ([0-9]* more times)$' "$work/deep.out" || fail "the recursion is not said once" "$work/deep.out"
echo "ok   a stack overflow names the recursion once"

# The arena is found without /proc/self/maps (std.turns asks the kernel
# page by page), and the handler's own values have room in it: what it
# maps lies above the arena here.
run values 132
grep -q "^crashy: crashed: illegal instruction (the values' arena is full" "$work/values.out" || fail "a full value arena is not said" "$work/values.out"
grep -q '^  at tests/support/crash_report.mlx:[0-9]*:hoard+0x' "$work/values.out" || fail "the full arena does not name hoard" "$work/values.out"
grep -q '^  from tests/support/crash_report.mlx:[0-9]*:hoardAll+0x' "$work/values.out" || fail "the full arena does not name hoard's caller" "$work/values.out"
echo "ok   a full value arena is said, in the function that asked for more"

run context 132
[[ $(sed -n 2p "$work/context.out") == "  while compiling src/widget.c:12" ]] || fail "the context is not said after the reason" "$work/context.out"
grep -q '^  at tests/support/crash_report.mlx:16:middle+0x' "$work/context.out" || fail "the crash with a context does not name middle" "$work/context.out"
run where 139
grep -q '^crashy: crashed: segmentation fault touching 0x10$' "$work/where.out" || fail "the crash with a gone context has no crash line" "$work/where.out"
grep -q '^  while ' "$work/where.out" && fail "a context in unmapped memory was read" "$work/where.out"
grep -q '^  at tests/support/crash_report.mlx:21:store+0x' "$work/where.out" || fail "the crash with a gone context does not name store" "$work/where.out"
grep -q '^  from tests/support/crash_report.mlx:[0-9]*:gone+0x' "$work/where.out" || fail "the crash with a gone context does not name gone" "$work/where.out"
echo "ok   what the program was doing is said after the reason, and left out when its memory is gone"

run broken 132
grep -q '^crashy: crashed: illegal instruction (a failed runtime check' "$work/broken.out" || fail "a fault in the handler loses the original crash" "$work/broken.out"
grep -q '^  at crashy+0x[0-9a-f]*$' "$work/broken.out" || fail "a fault in the handler does not give the frames as file and offset" "$work/broken.out"
grep -q '^  from crashy+0x[0-9a-f]*$' "$work/broken.out" || fail "a fault in the handler drops the callers" "$work/broken.out"
grep -q '^  (the report failed naming the frames: signal 11 at [^ ]* in the crash handler; the frames from there are unnamed)$' "$work/broken.out" || fail "a fault in the handler is not said" "$work/broken.out"
echo "ok   a fault in the crash handler itself still reports the original crash, its frames unnamed"

# The other places the handler may fail at (MLX_CRASH_TEST_FAULT, as on
# the host): naming the second frame, the first stays named; before the
# reason is said, the signal and the address stand in for it; twice, the
# frames are their addresses.
run_line partway 139 "MLX_CRASH_TEST_FAULT=2 crashy zero"
grep -q '^crashy: crashed: segmentation fault touching 0x0$' "$work/partway.out" || fail "a report that failed part-way loses the original crash" "$work/partway.out"
grep -q '^  at tests/support/crash_report.mlx:21:store+0x[0-9a-f]* at tests/support/crash_report.mlx:22$' "$work/partway.out" || fail "a report that failed part-way loses the frame it had named" "$work/partway.out"
grep -q '^  from crashy+0x[0-9a-f]*$' "$work/partway.out" || fail "a report that failed part-way does not give the rest of the frames as file and offset" "$work/partway.out"
grep -q '^  (the report failed naming the frames: signal 11 at [^ ]* in the crash handler; the frames from there are unnamed)$' "$work/partway.out" || fail "a report that failed part-way does not say so" "$work/partway.out"
run_line early 139 "MLX_CRASH_TEST_FAULT=3 crashy zero"
[[ $(sed -n 1p "$work/early.out") == "crashy: crashed: signal 11 touching 0x0" ]] || fail "a report that failed before its reason does not say the signal and the address" "$work/early.out"
[[ $(sed -n 2p "$work/early.out") =~ ^"  at crashy+0x"[0-9a-f]+$ ]] || fail "a report that failed before its reason does not say where the program stopped" "$work/early.out"
grep -q '^  (the report failed before it had the callers: signal 11 at [^ ]* in the crash handler)$' "$work/early.out" || fail "a report that failed before its reason does not say so" "$work/early.out"
run_line twice 139 "MLX_CRASH_TEST_FAULT=5 crashy zero"
grep -q '^crashy: crashed: segmentation fault touching 0x0$' "$work/twice.out" || fail "a report that failed twice loses the original crash" "$work/twice.out"
grep -q '^  at 0x[0-9a-f]*$' "$work/twice.out" && grep -q '^  from 0x[0-9a-f]*$' "$work/twice.out" || fail "a report that failed twice does not give the frames as addresses" "$work/twice.out"
grep -q '^  (the report failed twice, the second time of signal 11 in the crash handler; the frames from there are their addresses)$' "$work/twice.out" || fail "a report that failed twice does not say so" "$work/twice.out"
echo "ok   a report that fails part-way, before its reason or twice still says the signal, the address and the frames it has"

# A stripped program's frames are the file and the offset, and its build
# id after them (no /proc here: the report's lines of the program's
# segments, from its file, say where its first page is) names the twin
# with the symbols, which names them as on the host.
if [[ -x $cc ]]; then
    prompts=$((prompts + 1))
    wait_for '^root@brix:[^#]*# $' "$prompts"
    printf '%s\r' "echo @@ stripped; crash_cpp_stripped; echo @@ stripped ended \$?" >&3
    wait_for '^@@ stripped ended [0-9]*$'
    output | sed -n '/^@@ stripped$/,/^@@ stripped ended /p' | sed '1d' | grep -v '^$' > "$work/stripped.out"
    [[ $(tail -n 1 "$work/stripped.out") == "@@ stripped ended 139" ]] || fail "the stripped program did not end with status 139" "$work/stripped.out"
    grep -q '^  at crash_cpp_stripped+0x[0-9a-f]*$' "$work/stripped.out" || fail "the stripped program's frames are not the file and the offset" "$work/stripped.out"
    id_line=$(grep -E '^  crash_cpp_stripped build-id [0-9a-f]{32} ' "$work/stripped.out") || fail "the stripped program's report does not say its build id in brixOS" "$work/stripped.out"
    if command -v readelf > /dev/null; then
        id=$(readelf -n "$work/crash_cpp_stripped" | awk '/Build ID:/ { print $3 }')
        [[ -n $id && $id_line == *" $id "* ]] || fail "the report's build id is not the program's ($id): $id_line" "$work/stripped.out"
    fi
    "$work/mlx-name-frames" "$work/stripped.out" --symbols="$work/twins" > "$work/stripped.named" 2> "$work/stripped.err" || fail "mlx-name-frames left the frames of brixOS's report unnamed" "$work/stripped.err"
    grep -q '^  at crash_cpp_stripped+0x[0-9a-f]*: _ZN8geometry9Holder<i>4pokeEPN8geometry5ShapeEi+0x[0-9a-f]* (geometry::Holder<int>::poke(geometry::Shape\*, int)) defined at tests/support/crash_report_cc.cpp:12$' "$work/stripped.named" || fail "mlx-name-frames does not name brixOS's report in Holder<int>::poke" "$work/stripped.named"
    grep -q '^  from crash_cpp_stripped+0x[0-9a-f]*: _Z5outeri+0x[0-9a-f]* (outer(int)) defined at tests/support/crash_report_cc.cpp:21$' "$work/stripped.named" || fail "mlx-name-frames does not name outer(int) among the callers" "$work/stripped.named"
    echo "ok   a program linked with -s says its build id after its frames, and mlx-name-frames names them from its twin"
    # Its handler made to fail naming the frames (mlxlibc's copy of
    # std.crash reads MLX_CRASH_TEST_FAULT at the program's start): the id
    # is said all the same, after the line that says so, and the report is
    # named as the whole one.
    run_line unnamed 139 "MLX_CRASH_TEST_FAULT=1 crash_cpp_stripped"
    grep -q '^  (the report failed naming the frames: signal 11 at [^ ]* in the crash handler; the frames from there are unnamed)$' "$work/unnamed.out" || fail "the stripped program's handler did not fail naming the frames" "$work/unnamed.out"
    [[ $(sed -n '/^  (the report failed naming the frames: /{n;p;}' "$work/unnamed.out") == "$id_line" ]] || fail "a report that failed naming the frames does not say the build id line of the whole one after it ($id_line)" "$work/unnamed.out"
    "$work/mlx-name-frames" "$work/unnamed.out" --symbols="$work/twins" > "$work/unnamed.named" 2> "$work/unnamed.err" || fail "mlx-name-frames left frames of brixOS's report that failed naming them unnamed" "$work/unnamed.err"
    grep -q '^  at crash_cpp_stripped+0x[0-9a-f]*: _ZN8geometry9Holder<i>4pokeEPN8geometry5ShapeEi+0x[0-9a-f]* (geometry::Holder<int>::poke(geometry::Shape\*, int)) defined at tests/support/crash_report_cc.cpp:12$' "$work/unnamed.named" || fail "mlx-name-frames does not name brixOS's report that failed naming its frames in Holder<int>::poke" "$work/unnamed.named"
    grep -q '^  from crash_cpp_stripped+0x[0-9a-f]*: _Z5outeri+0x[0-9a-f]* (outer(int)) defined at tests/support/crash_report_cc.cpp:21$' "$work/unnamed.named" || fail "mlx-name-frames does not name outer(int) in brixOS's report that failed naming its frames" "$work/unnamed.named"
    echo "ok   a report that failed naming its frames says the build id all the same, and mlx-name-frames names it from the twin"
    # A thread's stack that ran out: the kernel's memory_region says yes
    # to the guard rsp is in, and a read there faults (std.crash asks
    # whether it may read). Behind the program's own handler a second
    # fault would end the program without a report.
    for how in worker chained; do
        if [[ $how == worker ]]; then run_line worker 139 crash_worker; else run_line chained 139 "crash_worker chain"; fi
        grep -q '^crash_worker: crashed: segmentation fault touching 0x[0-9a-f]* .*the stack ran out' "$work/$how.out" || fail "a thread's stack overflow is not reported ($how)" "$work/$how.out"
        grep -q 'the report failed' "$work/$how.out" && fail "the report of a thread's stack overflow failed ($how)" "$work/$how.out"
        grep -q '^  from deeper+0x[0-9a-f]* .*([0-9]* more times)$' "$work/$how.out" || fail "the report of a thread's stack overflow does not say the recursion once ($how)" "$work/$how.out"
        grep -qE '^  crash_worker build-id [0-9a-f]{32}$' "$work/$how.out" || fail "the report of a thread's stack overflow does not say the build id ($how)" "$work/$how.out"
    done
    echo "ok   a thread's stack overflow has a whole report, also behind the program's own signal handler"
else
    echo "skip a stripped program's build id: no mlx-cc ($cc; ./mlx build cc)"
fi

# The shell is still there after its programs crashed under it.
prompts=$((prompts + 1))
wait_for '^root@brix:[^#]*# $' "$prompts"
printf '%s\r' 'echo still $((6 * 7))' >&3
wait_for '^still 42$'
echo "ok   flux goes on after its programs' crashes"

output > "$work/now"
if grep -q '^\[brixOS: system call' "$work/now"; then
    fail "system calls the reports made are missing: $(grep '^\[brixOS: system call' "$work/now" | tr '\n' ' ')"
fi
echo "ok   no system call the reports made was missing"
