#!/usr/bin/env bash
# std.sync's typed layer on brixOS (Smart Threads step 19, S2;
# spec/04-stdlib/sync.xml): the fixtures of tools/check_std_sync.sh,
# built for x86_64-brixos and run on the kernel in QEMU (multi-threaded
# TCG) with 4 processors, or with the counts given. There the waits are
# the native ones (memory_wait and memory_wake on a word,
# std/bootstrap/os/wait.brixos.mlx), a thread is thread_create's, and the
# main thread is told by the start stack's region.
#
# Each fixture exits 13; sync_lock_order's seven mistakes and
# region_send's `foreign` each end with std.crash's report on the serial
# line and status 1. What is checked is results, never times.
#
#   tools/check_brix_sync.sh [compiler] [PROCESSORS...]
#
# BRIX_SYNC_LOG is a directory in which each count's serial log is kept
# as sync-smpN.log; without it no log is kept.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}
if [[ $# -gt 0 && ! "$1" =~ ^[0-9]+$ ]]; then
    compiler=$1
    shift
fi
counts=("$@")
[[ ${#counts[@]} -gt 0 ]] || counts=(4)
if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip: no qemu-system-x86_64"
    exit 0
fi
work=$(mktemp -d)
qemu_pid=
keep=${BRIX_SYNC_LOG:-}
current=
cleanup() {
    exec 3>&- 2> /dev/null || true
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
# The serial output with the line editor's redraws taken out.
output() { sed 's/\x1b\[K//g' "$work/serial.txt" 2> /dev/null | tr '\r' '\n'; }
kept() {
    [[ -n "$keep" ]] || return 0
    mkdir -p -- "$keep"
    output > "$keep/sync-smp$1.log"
}
fail() {
    echo "FAIL $1" >&2
    output | cat -v | tail -n 60 >&2 || true
    [[ -z "$current" ]] || kept "$current" || true
    exit 1
}

"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet --target=x86_64-brixos projects/shell/main.mlx -o "$work/flux"
programs=()
# (The name a fixture has in the image is its own without the line: the
# shell's words.)
for fixture in sync_mutex sync_rwlock sync_condition channel_mpmc channel_cancel region_send frozen_share sync_lock_order; do
    name=${fixture//_/}
    "$compiler" --quiet --target=x86_64-brixos "tests/threads/$fixture.mlx" -o "$work/$name"
    programs+=("$name=$work/$name")
done
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "${programs[@]}"
echo "ok   the kernel, the eight fixtures and the image build"

wait_for() {
    local tries=0 want=${2:-1} most=$(( ${3:-120} * 10 ))
    while (( $(output | grep -ac -- "$1" || true) < want )); do
        (( tries++ < most )) || fail "no \"$1\" (x$want) on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}

# said NAME STATUS: the shell said the program's status.
said() { grep -aq "^$1 $2\$" "$work/serial.txt" || fail "-smp $current: $1 did not exit $2 ($(grep -a "^$1 [0-9]*\$" "$work/serial.txt" | tr '\n' ' '))"; }
# report TEXT [COUNT]: std.crash's first line with TEXT, COUNT times (1).
report() { (( $(grep -acF -- "$1" "$work/serial.txt") == ${2:-1} )) || fail "-smp $current: not ${2:-1} report(s) with \"$1\""; }

for n in "${counts[@]}"; do
    limit=$(( n <= 4 ? 900 : 1800 ))
    current=$n
    mkfifo "$work/input"
    : > "$work/serial.txt"
    qemu-system-x86_64 -m 512M -smp "$n" -cpu max -accel tcg,thread=multi -display none -monitor none -no-reboot -serial stdio \
        -kernel "$work/brix.img" < "$work/input" > "$work/serial.txt" 2>&1 &
    qemu_pid=$!
    exec 3> "$work/input"
    wait_for '^root@brix:[^#]*# $' 1 600
    printf 'syncmutex; echo "syncmutex $?"; syncrwlock; echo "syncrwlock $?"; synccondition; echo "synccondition $?"; frozenshare; echo "frozenshare $?"\r' >&3
    wait_for '^frozenshare [0-9]*$' 1 "$limit"
    wait_for '^root@brix:[^#]*# $' 2 120
    printf 'channelmpmc; echo "channelmpmc $?"; channelcancel; echo "channelcancel $?"; regionsend; echo "regionsend $?"; regionsend foreign; echo "regionforeign $?"\r' >&3
    wait_for '^regionforeign [0-9]*$' 1 "$limit"
    wait_for '^root@brix:[^#]*# $' 3 120
    printf 'synclockorder; echo "allowed $?"; synclockorder order; echo "order $?"; synclockorder same; echo "same $?"; synclockorder leaf; echo "leaf $?"; synclockorder thread; echo "thread $?"; synclockorder join; echo "join $?"; synclockorder once; echo "once $?"; synclockorder try; echo "try $?"\r' >&3
    wait_for '^try [0-9]*$' 1 "$limit"
    wait_for '^root@brix:[^#]*# $' 4 120
    exec 3>&-
    kill "$qemu_pid" 2> /dev/null || true
    wait "$qemu_pid" 2> /dev/null || true
    qemu_pid=
    rm -f "$work/input"
    output > "$work/serial.text"
    mv "$work/serial.text" "$work/serial.txt"
    (( n == 1 )) || grep -aq "^brixOS: smp: $n processors listed, $n running\$" "$work/serial.txt" || fail "-smp $n: the other processors did not start"
    ! grep -aE 'the kernel stopped|the loaded set of process|every process waits for another|the first process ended' "$work/serial.txt" > /dev/null || fail "-smp $n: the kernel said something went wrong"
    for name in syncmutex syncrwlock synccondition frozenshare channelmpmc channelcancel regionsend allowed; do said "$name" 13; done
    grep -aqE '^channel_cancel: 100000 rounds on 16 threads: [0-9]+ received, [0-9]+ cancelled, none both, none neither$' "$work/serial.txt" || fail "-smp $n: channel_cancel did not say how its rounds went"
    grep -aqE '^channel_cancel: storm: 60000 numbers to 6 receivers under [0-9]+ cancels, each number once$' "$work/serial.txt" || fail "-smp $n: channel_cancel did not say how its storm went"
    grep -aqE '^channel_cancel: bursts: 1000 closes with 6 receivers waiting under [0-9]+ cancels, every receiver reached$' "$work/serial.txt" || fail "-smp $n: channel_cancel did not say how its closes went"
    for name in regionforeign order same leaf thread join once try; do said "$name" 1; done
    report "regionsend: failed: std.sync: a Ref outside the region it is used with (another region's, or none)"
    report 'synclockorder: failed: std.sync: a typed lock at level 3 taken while one at level 5 is held (a lock'"'"'s level is above every held one)' 2
    report 'synclockorder: failed: std.sync: a typed lock at level 5 taken while one at level 5 is held'
    report 'synclockorder: failed: std.sync: a typed lock at level 3 taken while one at level LEAF is held' 2
    grep -aqE '^synclockorder: failed: std\.sync: a typed lock at level 3 taken while one at level 5 is held .*, on thread [1-9][0-9]* "inverter"$' "$work/serial.txt" || fail "-smp $n: the report of the thread's mistake does not name the thread"
    report 'synclockorder: failed: std.sync: a wait for another thread while a typed lock is held (level 3)'
    report 'synclockorder: failed: std.sync: TryGuard.data() of a lock that is not held'
    grep -aq '^  from tests/threads/sync_lock_order.mlx:[0-9]*:invertedThread+0x' "$work/serial.txt" || fail "-smp $n: the thread's entry is not among the frames"
    cancel=$(grep -a '^channel_cancel: 100000 rounds' "$work/serial.txt" | sed 's/^channel_cancel: //')
    kept "$n"
    echo "ok   -smp $n: the typed layer's seven fixtures exit 13; $cancel"
    echo "ok   -smp $n: the eight mistakes (a lock out of order, a wait under a lock, a guard not held, a Ref outside its region) each end with one report and status 1"
done
