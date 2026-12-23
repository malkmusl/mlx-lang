#!/usr/bin/env bash
# std.sync's typed layer on the host (Smart Threads step 19, S2;
# docs/internals/threads/SMART-INTERFACE.md 5.3 and 7,
# spec/04-stdlib/sync.xml): the fixtures of tests/threads that use it,
# built with the canonical compiler and run --runs times each (5 unless
# said). tools/check_brix_sync.sh runs the same fixtures on brixOS.
#
#   - sync_mutex: 8 threads add to one counter under a Mutex(u64, 3),
#     800,000 in all; the held count around a guard, a try on a held and
#     on a free mutex, nested levels with a leaf last, `into`;
#   - sync_held: the record of the held levels, which names 16: 18
#     mutexes nested, some let go and taken again, and 400,000 random
#     steps beside a list of every level held;
#   - sync_rwlock: RwLock (2 writers, 6 readers: no pair half written),
#     Atomic (800,000 additions), Lazy (one maker of eight askers; a
#     maker that fails twice), AtomicOwner (40,000 boxes, each dropped
#     once);
#   - sync_condition: a queue of 8 places under a Mutex and two
#     Conditions (4 producers, 4 consumers, 80,000 numbers), an Event as
#     the start, a Latch as the end, a Semaphore of 3 permits, a wait
#     cancelled through its park record (WaitError.Cancelled), and 200
#     broadcasts to 16 threads that wait again at once: 3,200 wakes, no
#     more;
#   - channel_mpmc: Channel(u64) of 16 places, 8 senders and 8
#     receivers, 200,000 numbers, each received exactly once and each
#     sender's in its order; the try forms, the close, a channel of
#     owners dropped with what was left in it; capacities whose bytes no
#     usize counts (OutOfMemory), items of no bytes, and an item of each
#     shape (a float, a bool, an enum, a function, an optional, an
#     `@immutable` address, a struct with one);
#   - channel_cancel: a receive cancelled while a sender races, 100,000
#     rounds on 16 threads: the number is received or the receive
#     answers Cancelled and the number is still in the channel, never
#     both, never neither; then 6 receivers on one channel under two
#     threads cancelling them, 60,000 numbers, each received once; then
#     1,000 closes in the middle of such cancels, each reaching every
#     receiver that waits;
#   - region_send: 100 regions, each a list of 6,000 to 8,400 nodes
#     linked by Refs, built by 4 threads and sent through a Channel to 4
#     that own them from then on (no node copied: the same addresses);
#     with `foreign`, a Ref used with a region it is not of: the report
#     and status 1;
#   - region_process: 200 regions of memory objects (memfds here) of 500
#     to 150,000 nodes sent to another process and back, no node copied;
#     the sender's addresses are not mapped after sendTo, also when the
#     other end is gone; 6,000 messages that are none of a region's are
#     refused, and nothing they brought stays open (the fixtures run
#     with 1,024 descriptors); with `private`, a region of the process's
#     own memory given to sendTo: the report and status 1;
#   - frozen_share: Frozen, FrozenSlice, FrozenRegion and Shared, cloned
#     and ended 80,000 times each by 8 threads that read through their
#     handles; one handle left at the end, the frozen value ended once;
#     Frozen.fromBox with no copy, `forever`;
#   - sync_lock_order: the lock-order trap and the wait-under-a-lock
#     trap. With no argument what is allowed (13); with one, a mistake:
#     std.crash's report names it ("failed: std.sync: ..."), has the
#     frames of the lock that was refused, and the status is 1;
#   - sync_pi: PiMutex and PiCondition, the raw layer's lock whose word
#     names its holder: 8 threads, 160,000 additions; 1,000 unlocks with
#     a waiter, each handing the lock over (the thread that unlocked
#     cannot take it back); 20,000 numbers through one place under two
#     conditions; std.sync.move from one word to another; four
#     mistakes, each with its report and status 1;
#   - unicode_tables_threads (20 times a run): std.unicode's collation
#     tables, made on first use, asked for by 8 threads while they are
#     made: every primary is the one a thread alone gets;
#   - what does not compile: a Channel and a Lazy of an address of one
#     thread's, and a Ref of what is not plain (an address of any class,
#     a function, a sealed type, however deep in it; what is not
#     copyable), each with the words that say why.
#
# What of the step has no test here yet is said at the end of every run,
# one WAITING line each with what it waits for (a step that is not
# merged, or a part that is not built): nothing is skipped in silence.
#
#   tools/check_std_sync.sh [--runs N] [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
runs=5
compiler=
while [[ $# -gt 0 ]]; do
    case $1 in
        --runs) runs=$2; shift 2 ;;
        *) compiler=$1; shift ;;
    esac
done
ulimit -n 1024
compiler=${compiler:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && cat "$2" >&2; exit 1; }

fixtures="sync_mutex sync_held sync_rwlock sync_condition channel_mpmc channel_cancel region_send region_process frozen_share sync_lock_order sync_pi unicode_tables_threads"
for fixture in $fixtures; do
    "$compiler" --quiet "tests/threads/$fixture.mlx" -o "$work/$fixture" > "$work/$fixture.build" 2>&1 || fail "$fixture does not build" "$work/$fixture.build"
done

# run NAME STATUS [VARIABLE=VALUE...] PROGRAM ARGUMENT...: the program run
# in an environment of these alone, its state directory in the work
# directory; its output in $work/NAME.out.
run() {
    local name=$1 expected=$2
    shift 2
    local status=0
    timeout 300 env -i PATH="$PATH" XDG_STATE_HOME="$work/state" XDG_RUNTIME_DIR="$work/runtime" "$@" > "$work/$name.out" 2>&1 < /dev/null || status=$?
    [[ $status -eq $expected ]] || fail "$name exited $status, not $expected" "$work/$name.out"
}

# How many lines of FILE match PATTERN (0 when none).
count() { grep -c -e "$1" "$2" || true; }

# trap_of NAME ARGUMENT TEXT FRAME [FIXTURE]: FIXTURE (sync_lock_order)
# with ARGUMENT ends with status 1, one report whose first line is the
# failure TEXT, and FRAME among its frames.
trap_of() {
    local name=$1 argument=$2 text=$3 frame=$4 fixture=${5:-sync_lock_order}
    run "$name" 1 "$work/$fixture" "$argument"
    [[ $(sed -n 1p "$work/$name.out") == "$fixture: failed: std.sync: $text" ]] || fail "run $run_index: $argument: the report's first line is not the failure" "$work/$name.out"
    [[ $(count "$frame" "$work/$name.out") -ge 1 ]] || fail "run $run_index: $argument: the report does not have the frame $frame" "$work/$name.out"
}

# refuses WHAT MESSAGE T USE: a program that uses std.sync with the type T
# (written as its text) in the statement USE is refused with MESSAGE.
refuses() {
    local what=$1 message=$2 type=$3 use=$4
    printf '%s\n' 'const sync = @import("std.sync")' 'const shared = @import("std.shared")' 'const owned = @import("std.owned")' \
        'const Sealed = @sealed(struct { number: u64 })' "const T = $type" 'fn make() -> T { return undefined }' \
        "fn uses(region: *const sync.Region) -> shared.AllocError!void { $use }" \
        'pub fn main() -> u8 { return 13 }' > "$work/refused.mlx"
    ! "$compiler" --quiet "$work/refused.mlx" -o "$work/refused" > "$work/refused.out" 2>&1 || fail "$what compiles; it is to be refused" "$work/refused.mlx"
    grep -qF -- "$message" "$work/refused.out" || fail "$what is refused with other words than \"$message\"" "$work/refused.out"
}
one_threads="holds an address of one thread's"
through_ref='const p = sync.Ref(T).{ .offset = 4096 }.get(region)'
no_address='T is not plain, it holds an address or a function'
no_copy='T is not plain, it is not copyable or has a `deinit`'
no_union='cannot be a union member: a union overlays its members'
refuses "a Channel of a LOCAL address" "std.sync.Channel(T): T $one_threads" '*u64' 'const c = try sync.Channel(T).init(shared.heap, 1)'
refuses "a Channel of a struct with a LOCAL slice" "std.sync.Channel(T): T $one_threads" 'struct { text: ?[]const u8 }' 'const c = try sync.Channel(T).init(shared.heap, 1)'
refuses "a freezeCopy of LOCAL addresses" "MLX-E7011" '*u64' 'const c = try sync.freezeCopy(T, shared.heap, unsafe { @ptrFromInt([*]T, 4096)[0..1] })'
refuses "a Ref of an @immutable address" "$no_union" '@immutable(*const u64)' "$through_ref"
refuses "a Ref of an @immutable slice in a struct" "$no_union" 'struct { number: u8, text: [2]@immutable([]const u8) }' "$through_ref"
refuses "a Ref of a function" "$no_address" 'fn() -> u8' "$through_ref"
refuses "a Ref of a struct with functions" "$no_address" 'struct { number: u8, inner: (u8, [2]fn() -> u8) }' "$through_ref"
refuses "a Ref of a LOCAL address" "MLX-E" '*u64' "$through_ref"
refuses "a Ref of a sealed type" "$no_union" 'Sealed' "$through_ref"
refuses "a Ref of a struct with a sealed type" "$no_union" 'struct { number: u8, inner: ?Sealed }' "$through_ref"
refuses "a Ref of a Mutex" "$no_copy" 'sync.Mutex(u64, 1)' "$through_ref"
refuses "a Ref of a Box" "$no_copy" 'owned.Box(u64)' "$through_ref"

run_index=0
while [[ $run_index -lt $runs ]]; do
    run_index=$((run_index + 1))
    run mutex 13 "$work/sync_mutex"
    run held 13 "$work/sync_held"
    run rwlock 13 "$work/sync_rwlock"
    run condition 13 "$work/sync_condition"
    run mpmc 13 "$work/channel_mpmc"
    run cancel 13 "$work/channel_cancel"
    grep -qE '^channel_cancel: 100000 rounds on 16 threads: [0-9]+ received, [0-9]+ cancelled, none both, none neither$' "$work/cancel.out" || fail "run $run_index: channel_cancel does not say how its rounds went" "$work/cancel.out"
    grep -qE '^channel_cancel: storm: 60000 numbers to 6 receivers under [0-9]+ cancels, each number once$' "$work/cancel.out" || fail "run $run_index: channel_cancel does not say how its storm went" "$work/cancel.out"
    cancel_line=$(grep '^channel_cancel: 100000 rounds' "$work/cancel.out")
    storm_line=$(grep '^channel_cancel: storm: ' "$work/cancel.out")
    grep -qE '^channel_cancel: bursts: 1000 closes with 6 receivers waiting under [0-9]+ cancels, every receiver reached$' "$work/cancel.out" || fail "run $run_index: channel_cancel does not say how its closes went" "$work/cancel.out"
    bursts_line=$(grep '^channel_cancel: bursts: ' "$work/cancel.out")
    run region 13 "$work/region_send"
    run region-foreign 1 "$work/region_send" foreign
    [[ $(sed -n 1p "$work/region-foreign.out") == "region_send: failed: std.sync: a Ref outside the region it is used with (another region's, or none)" ]] || fail "run $run_index: region_send foreign: the report's first line is not the failure" "$work/region-foreign.out"
    [[ $(count '^  from tests/threads/region_send.mlx:[0-9]*:foreign+0x' "$work/region-foreign.out") -eq 1 ]] || fail "run $run_index: region_send foreign: the use is not among the frames" "$work/region-foreign.out"
    run region-process 13 "$work/region_process"
    trap_of region-private private "sendTo() of a region that was not made by initShared()" ':sendTo+0x' region_process
    run frozen 13 "$work/frozen_share"

    run order-allowed 13 "$work/sync_lock_order"
    trap_of order order "a typed lock at level 3 taken while one at level 5 is held (a lock's level is above every held one)" '^  from tests/threads/sync_lock_order.mlx:[0-9]*:inverted+0x'
    trap_of same same "a typed lock at level 5 taken while one at level 5 is held (a lock's level is above every held one)" ':Mutex(u32, 5).lock+0x'
    trap_of leaf leaf "a typed lock at level 3 taken while one at level LEAF is held (a lock's level is above every held one)" ':Mutex(u32, 3).lock+0x'
    run thread 1 "$work/sync_lock_order" thread
    [[ $(sed -n 1p "$work/thread.out") =~ ^sync_lock_order:\ failed:\ std\.sync:\ a\ typed\ lock\ at\ level\ 3\ taken\ while\ one\ at\ level\ 5\ is\ held\ .*,\ on\ thread\ [1-9][0-9]*\ \"inverter\"$ ]] || fail "run $run_index: thread: the report's first line does not name the failure and the thread" "$work/thread.out"
    [[ $(count '^  from tests/threads/sync_lock_order.mlx:[0-9]*:invertedThread+0x' "$work/thread.out") -eq 1 ]] || fail "run $run_index: thread: the thread's entry is not among the frames" "$work/thread.out"
    trap_of join join "a wait for another thread while a typed lock is held (level 3)" ':join+0x'
    trap_of once once "a typed lock at level 3 taken while one at level LEAF is held (a lock's level is above every held one)" ':onceSlow+0x'
    trap_of try try "TryGuard.data() of a lock that is not held" ':TryGuard(u32, 3).data+0x'

    run pi 13 "$work/sync_pi"
    trap_of pi-again again "PiMutex.lock() by the thread that holds it" ':lock+0x' sync_pi
    trap_of pi-foreign foreign "PiMutex.unlock() by a thread that does not hold it" ':unlock+0x' sync_pi
    trap_of pi-ended ended "the thread that held a PiMutex has ended" ':lock+0x' sync_pi
    trap_of pi-cycle cycle "PiMutex.lock() while its holder waits for a lock of this thread (a cycle)" ':lock+0x' sync_pi
    for _ in $(seq 20); do run unicode 13 "$work/unicode_tables_threads"; done
done
echo "ok   Mutex, Guard and TryGuard: 8 threads, 800,000 additions under one mutex; held counts ($runs runs)"
echo "ok   the record of the held levels: 18 locks nested, 400,000 random steps ($runs runs)"
echo "ok   RwLock, Atomic, Lazy and AtomicOwner under 8 threads: exact counts, every box dropped once ($runs runs)"
echo "ok   Condition, Latch, Event and Semaphore: 80,000 numbers through a queue of 8; a cancelled wait answers Cancelled; 200 broadcasts to 16 threads, 3,200 wakes ($runs runs)"
echo "ok   Channel: 200,000 numbers from 8 senders to 8 receivers, each once; the try forms, close, owners dropped, sizes that wrap refused, an item of each shape ($runs runs)"
echo "ok   ${cancel_line#channel_cancel: }; ${storm_line#channel_cancel: storm: }; ${bursts_line#channel_cancel: bursts: } ($runs runs; the last one's numbers)"
echo "ok   Region: 100 regions of 6,000 to 8,400 linked nodes sent between threads, no copy; a Ref outside its region ends the program ($runs runs)"
echo "ok   a region between processes: 200 of up to 150,000 nodes sent and sent back, the sender's view gone each time; 6,000 strange messages refused, nothing left open ($runs runs)"
echo "ok   Frozen, FrozenSlice, FrozenRegion and Shared: 80,000 handles each made and ended by 8 threads; the value ended once ($runs runs)"
echo "ok   the lock-order trap and the wait-under-a-lock trap: 7 mistakes, each one report and status 1 ($runs runs)"
echo "ok   PiMutex and PiCondition: 160,000 additions, 1,000 hand-overs, 20,000 numbers under two conditions; sleepers moved from word to word; 4 mistakes, each one report and status 1 ($runs runs)"
echo "ok   std.unicode's collation tables on first use by 8 threads: every primary right ($((runs * 20)) runs)"
echo "ok   what does not compile: 12 programs, a Channel, a freezeCopy or a Ref of what they do not take"
echo "WAITING the compile-time forms of the two traps (MLX-E7016, MLX-E7017): the deadlock rules (step 25, L8), not this step's"
