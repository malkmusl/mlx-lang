#!/usr/bin/env bash
# brixOS's threads (docs/internals/threads/SMART-THREADS.md, steps 7, 11,
# 18 and 27): the kernel runs several threads of one process on several
# processors, with waits on words of memory (calls 88 to 95), flushes of
# a space that is changed while other processors have it loaded, a
# thread's control (calls 96, 97 and 99) and the rest of the word calls
# (a word handed over, a wait for its holder, thread_alert, call 101).
# QEMU boots with 1, 4,
# 16 and 64 processors (multi-threaded TCG), and threadtest
# (projects/brix/tools/threadtest: raw calls only) runs at each: threads
# until the kernel's bound, joins, a word handed back and forth, a
# deadline; a page unmapped under a reader (it faults and never reads a
# frame handed out again), a page dropped in place under a writer (no
# write lost), a copy-on-write page written by two threads beside a
# reader, an exit word on a shared page, two threads on the same fresh
# pages; kill, an interrupt and a claimed event to a process whose first
# thread joins; calls beside a thread that flips what they read;
# process_exit and process_replace from a process with threads; a stop;
# then step 11's: a thread held to each processor in turn runs there and
# nowhere else (and one on every processor at once, three on one, a
# running thread moved, the caller moved, a branch), a set that names no
# processor that runs is invalid; a thread's name, its record and the
# list of threads; a thread made suspended, suspended while it runs and
# in a wait, the caller suspended, a kill to a suspended process;
# another thread that takes the process's events; a thread's times;
# then step 18's (threadtest's part 2): memory_wake's hand-over (with no
# waiter the word is left 0; the word names the thread that waited
# longest, with the bit that others wait; a hand-over, then an alert and
# an event before the waiter runs: its wait answers 0 and it holds the
# word), memory_wait's flag owner (the holder's record says that it is
# lent a priority while threads wait for it; owner_gone when it ended,
# at once or while the wait lasts; not_found for another process's
# thread), thread_alert (one whose word moved on does nothing; it ends a
# wait that takes alerts and no other; a thread in no such wait keeps
# it), a waiter moved to another word in the order of its wait's
# beginning, and a word of 64 bits; then step 27's part (1): crowds of
# threads that each read a stream or a datagram socket of their own, wait
# on a channel or wait for a child (what ends one wait readies that
# thread and no other, and the scheduler's passes visit no more entries
# for them), one thread that waits for 64 things, and an event, an alert,
# a suspension, a stop and a close that meet a thread in its read; and
# its part (2): the calls on a word of memory without the kernel's one
# lock (64 threads at 16 locks with exact counts, a hand-over, a deadline
# and an alert that meet one wait, kills, stops and a suspension among
# waits and wakes, a word on a page the kernel may not write as it is,
# and the kernel's count of the calls that take its lock). And
# "sysinfo threads [PID]" says the program's three named threads, and
# std.thread's setAffinity, setName and times do the same through std
# (tests/threads/thread_control.mlx). The vector registers
# (tests/threads/vector_state_brixos.mlx): six threads keep values of
# their own in YMM0 to YMM15 through spins, sleeps and upcalls, the
# upcall's context record holds them as Linux's fpstate (XSAVE's area,
# its software bytes and FP_XSTATE_MAGIC2; CR4.OSXSAVE and XCR0 with
# x87, SSE and AVX set by the kernel), and every other record handed back
# spoiled (MXCSR's reserved bits, XSTATE_BV with states XCR0 has not,
# XCOMP_BV, the header's reserved bytes) comes back to the registers
# without a fault in the kernel's XRSTOR, at each count; then one boot more
# on a processor without XSAVE (QEMU's qemu64, two processors), where the
# kernel keeps the state by FXSAVE: the same test with XMM0 to XMM15 and
# a context record of 704 bytes, and a static Linux program's signal
# frames (projects/brix/tools/vectors: FXSAVE's 512 bytes as fpstate,
# no UC_FP_XSTATE).
# What is checked is results and counts, never times: the bound of
# threads a process may have (the kernel's table for that many
# processors), every line of the tool, and at the end the kernel's own
# figures: no change of a space left waiting, no line of the kernel
# about a fault of its own or of its audit of the threads; with one
# processor no flush interrupt at all (a program without threads on
# other processors asks nobody).
#
#   tools/check_brix_threads.sh [compiler] [PROCESSORS...]
#
# PROCESSORS: the counts to boot with (1 4 16 64 without any; the boot
# without XSAVE follows them).
# BRIX_THREADS_SCALE is the share of threadtest's long loops that runs,
# in percent (100 without it: 100,000 rounds of a page dropped in place,
# 1,000 threads made and joined, 64 threads that each take a lock
# 1,000,000 times; without those locks, which were not timed, all four
# counts take under two minutes on a host with two processors).
# BRIX_THREADS_LOG is a directory (made when it is not there) in which
# each count's serial log is kept as threads-smpN.log (the boot without
# XSAVE's as threads-smpfxsave.log), the line editor's redraws taken out; a count that fails leaves its log there as far as
# it got. Without it no log is kept.
# BRIX_THREADS_TAGS=1 boots with translations kept under tags (the word
# `always` in the image's settings/translation-tags; projects/brix/
# README.md): the kernel says so, sysinfo names every processor, and no
# load finds a change that had not marked its tag. QEMU's own processor
# (TCG) has no PCID as of 8.2.2: there the check stops at the first boot
# and says that nothing can run with tags. BRIX_THREADS_ACCEL=kvm takes
# the host's processor instead (tcg,thread=multi without it).
# Beside its verdict each count's line says what threadtest measured,
# for a log to hold (figures, not bounds: nothing here fails by them):
# the entries the scheduler's passes visit a kernel entry, in
# thousandths, with no thread parked and with every slot parked
# (`parked`), sysinfo's line of the thread table with the kernel's
# audit of it, and, at the counts of up to 8 processors, how long it
# took from a write to a channel, and to a pipe, until the thread
# waiting on it ran while every processor was busy in user mode
# (`latency`: the median and the worst of 300 rounds at 100%, in
# microseconds, with a busy thread a processor and then with two, one
# of them queued; QEMU's and the host's time, and the host's other
# work is in the worst).
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}
if [[ $# -gt 0 && ! "$1" =~ ^[0-9]+$ ]]; then
    compiler=$1
    shift
fi
counts=("$@")
[[ ${#counts[@]} -gt 0 ]] || counts=(1 4 16 64)
if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip: no qemu-system-x86_64"
    exit 0
fi
work=$(mktemp -d)
qemu_pid=
keep=${BRIX_THREADS_LOG:-}
# The count that runs now (none: before the first, after the last).
current=
cleanup() {
    exec 3>&- 2> /dev/null || true
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
# A failure says which cases a program reported first: the last 60 lines
# alone are often those of the programs that ran after it.
fail() {
    echo "FAIL $1" >&2
    output | grep -a '^FAIL ' | cat -v >&2 || true
    output | cat -v | tail -n 60 >&2 || true
    [[ -z "$current" ]] || kept "$current" || true
    exit 1
}
# The serial output with the line editor's redraws taken out.
output() { sed 's/\x1b\[K//g' "$work/serial.txt" 2> /dev/null | tr '\r' '\n'; }
# The serial log of count $1 into BRIX_THREADS_LOG, when that is set.
kept() {
    [[ -n "$keep" ]] || return 0
    mkdir -p -- "$keep"
    output > "$keep/threads-smp$1.log"
}
# The numbers after the lines that start with $1, in the order said.
figures() { grep -a -- "^$1" "$work/serial.txt" | sed 's/^.*: //' | paste -sd ' ' -; }
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet --target=x86_64-brixos projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet --target=x86_64-brixos projects/brix/tools/threadtest/main.mlx -o "$work/threadtest"
"$compiler" --quiet --target=x86_64-brixos projects/brix/tools/sysinfo/main.mlx -o "$work/sysinfo"
# std's threads (Smart Threads step 8): std.thread.spawnRaw on thread_create
# with an arena of its own, std.sync's Lock, Once and parking lot on
# memory_wait, who a thread is, 8 threads' files in /temporary, 200,000
# threads one after the other; and step 6's fixtures on spawnRaw.
"$compiler" --quiet --target=x86_64-brixos tests/threads/thread_spawn_raw.mlx -o "$work/spawnraw"
"$compiler" --quiet --target=x86_64-brixos tests/threads/sync_lock_stress.mlx -o "$work/synclock"
"$compiler" --quiet --target=x86_64-brixos tests/threads/crash_full_arena_size.mlx -o "$work/crashfull"
"$compiler" --quiet --target=x86_64-brixos tests/threads/thread_turns.mlx -o "$work/threadturns"
"$compiler" --quiet --target=x86_64-brixos tests/threads/sync_park.mlx -o "$work/syncpark"
"$compiler" --quiet --target=x86_64-brixos tests/threads/thread_identity_foreign.mlx -o "$work/identity"
"$compiler" --quiet --target=x86_64-brixos tests/threads/files_threads.mlx -o "$work/filesthreads"
"$compiler" --quiet --target=x86_64-brixos tests/threads/thread_churn.mlx -o "$work/threadchurn"
# Step 11: std.thread's setAffinity, setName and times on thread_set and
# thread_get.
"$compiler" --quiet --target=x86_64-brixos tests/threads/thread_control.mlx -o "$work/threadcontrol"
# Step 6's fixtures (raw_threads.mlx: std.thread.spawnRaw on brixOS).
"$compiler" --quiet --target=x86_64-brixos tests/threads/crash_two_threads.mlx -o "$work/crashtwo"
"$compiler" --quiet --target=x86_64-brixos tests/threads/crash_full_arena_thread.mlx -o "$work/crashthread"
"$compiler" --quiet --target=x86_64-brixos tests/threads/heap_large_threads.mlx -o "$work/heaplarge"
"$compiler" --quiet --target=x86_64-brixos tests/threads/tinypage_threads.mlx -o "$work/tinypage"
"$compiler" --quiet --target=x86_64-brixos tests/threads/diagnostics_threads.mlx -o "$work/diagthreads"
# Threadlocals: tests/186 through spawnRaw, the main thread's area.
"$compiler" --quiet --target=x86_64-brixos tests/threads/threadlocal_threads.mlx -o "$work/tlthreads"
"$compiler" --quiet --target=x86_64-brixos tests/threads/threadlocal_main_runtime.mlx -o "$work/tlmain"
# C0's stack over a hole: the fault in the hole, through the upcall.
"$compiler" --quiet --target=x86_64-brixos tests/threads/stack_hole_runtime.mlx -o "$work/stackhole"
# The vector registers through switches, sleeps and upcalls; a Linux
# program's signal frames (the boot without XSAVE).
"$compiler" --quiet --target=x86_64-brixos tests/threads/vector_state_brixos.mlx -o "$work/vectorstate"
"$compiler" --quiet projects/brix/tools/vectors/main.mlx -o "$work/linux-vectors"
settings=()
if [[ -n "${BRIX_THREADS_TAGS:-}" ]]; then
    echo always > "$work/translation-tags"
    settings=("settings/translation-tags=$work/translation-tags")
fi
"$work/brix-image" "$work/kernel" "$work/brix.img" ${settings[@]+"${settings[@]}"} "flux=$work/flux" "threadtest=$work/threadtest" "sysinfo=$work/sysinfo" "spawnraw=$work/spawnraw" "synclock=$work/synclock" "crashfull=$work/crashfull" "threadturns=$work/threadturns" "syncpark=$work/syncpark" "identity=$work/identity" "filesthreads=$work/filesthreads" "threadchurn=$work/threadchurn" "threadcontrol=$work/threadcontrol" "crashtwo=$work/crashtwo" "crashthread=$work/crashthread" "heaplarge=$work/heaplarge" "tinypage=$work/tinypage" "diagthreads=$work/diagthreads" "tlthreads=$work/tlthreads" "tlmain=$work/tlmain" "stackhole=$work/stackhole" "vectorstate=$work/vectorstate" "linux-vectors=$work/linux-vectors"
echo "ok   the kernel, threadtest, std's thread tests and the image build"

# Waits (up to $3 s, 120 by default) until the output has $2 lines
# matching $1.
wait_for() {
    local tries=0 want=${2:-1} most=$(( ${3:-120} * 10 ))
    while (( $(output | grep -ac -- "$1" || true) < want )); do
        (( tries++ < most )) || fail "no \"$1\" (x$want) on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}

# The threads a process may have with $1 processors, less its first: the
# kernel's bounds (projects/brix/kernel/thread.mlx: Threads.slotsFor,
# perProcessFor).
bound() {
    local n=$1 slots most
    slots=$(( 256 + 15 * (n - 1) ))
    (( slots > 4095 )) && slots=4095
    most=$(( 2 * n + 64 ))
    (( most < 256 )) && most=256
    (( most > slots / 2 )) && most=$(( slots / 2 ))
    echo $(( most - 1 ))
}

scale=${BRIX_THREADS_SCALE:-100}
for n in "${counts[@]}"; do
    # (Longer where QEMU's processors outnumber the host's by far.)
    limit=$(( n <= 4 ? 900 : 1800 ))
    current=$n
    mkfifo "$work/input"
    : > "$work/serial.txt"
    qemu-system-x86_64 -m $(( n > 16 ? 1024 : 512 ))M -smp "$n" -cpu max -accel "${BRIX_THREADS_ACCEL:-tcg,thread=multi}" -display none -monitor none -no-reboot -serial stdio \
        -kernel "$work/brix.img" < "$work/input" > "$work/serial.txt" 2>&1 &
    qemu_pid=$!
    exec 3> "$work/input"
    wait_for '^root@brix:[^#]*# $' 1 600
    if [[ -n "${BRIX_THREADS_TAGS:-}" ]]; then
        ! grep -aq '^brixOS: translation-tags: this processor cannot' "$work/serial.txt" || fail "-smp $n: this QEMU's -cpu max has no PCID: nothing can run with tags (BRIX_THREADS_ACCEL=kvm where the host has it)"
        grep -aq '^brixOS: translation-tags: the processors keep the translations ' "$work/serial.txt" || fail "-smp $n: the kernel did not turn the tags on"
    fi
    printf 'threadtest %s\r' "$scale" >&3
    wait_for '^threadtest: [0-9]* failures$' 1 "$limit"
    wait_for '^root@brix:[^#]*# $' 2 120
    printf 'sysinfo\r' >&3
    wait_for '^flushes of spaces on several processors: ' 1 120
    wait_for '^root@brix:[^#]*# $' 3 120
    printf 'threadtest %s shown\r' "$scale" >&3
    wait_for '^threadtest: [0-9]* failures$' 2 "$limit"
    wait_for '^root@brix:[^#]*# $' 4 120
    printf 'spawnraw; echo "spawnraw $?"; synclock; echo "synclock $?"; crashfull; echo "crashfull $?"; crashfull small; echo "crashsmall $?"; threadturns; echo "threadturns $?"; syncpark; echo "syncpark $?"; identity; echo "identity $?"; filesthreads; echo "filesthreads $?"; threadchurn; echo "threadchurn $?"; threadcontrol; echo "threadcontrol $?"\r' >&3
    wait_for '^synclock [0-9]*$' 1 "$limit"
    wait_for '^crashfull 132$' 1 "$limit"
    wait_for '^crashsmall 132$' 1 "$limit"
    wait_for '^threadturns [0-9]*$' 1 "$limit"
    wait_for '^filesthreads [0-9]*$' 1 "$limit"
    wait_for '^threadchurn [0-9]*$' 1 "$limit"
    wait_for '^threadcontrol [0-9]*$' 1 "$limit"
    wait_for '^root@brix:[^#]*# $' 5 120
    printf 'crashtwo; echo "crashtwo $?"; crashthread; echo "crashthread $?"; heaplarge; echo "heaplarge $?"; heaplarge single; echo "heapalone $?"; tinypage; echo "tinypage $?"; tinypage alone; echo "tinyalone $?"; MLX_FRAMES=1 diagthreads; echo "diagframes $?"; diagthreads gpu; echo "diaggpu $?"; tlthreads; echo "tlthreads $?"; tlmain; echo "tlmain $?"; stackhole; echo "stackhole $?"\r' >&3
    wait_for '^crashtwo [0-9]*$' 1 "$limit"
    wait_for '^crashthread [0-9]*$' 1 "$limit"
    wait_for '^heaplarge [0-9]*$' 1 "$limit"
    wait_for '^heapalone [0-9]*$' 1 "$limit"
    wait_for '^tinyalone [0-9]*$' 1 "$limit"
    wait_for '^diaggpu [0-9]*$' 1 "$limit"
    wait_for '^stackhole [0-9]*$' 1 "$limit"
    wait_for '^root@brix:[^#]*# $' 6 120
    printf 'vectorstate; echo "vectorstate $?"\r' >&3
    wait_for '^vectorstate [0-9]*$' 1 "$limit"
    wait_for '^root@brix:[^#]*# $' 7 120
    exec 3>&-
    kill "$qemu_pid" 2> /dev/null || true
    wait "$qemu_pid" 2> /dev/null || true
    qemu_pid=
    rm -f "$work/input"
    output > "$work/serial.text"
    mv "$work/serial.text" "$work/serial.txt"
    (( n == 1 )) || grep -aq "^brixOS: smp: $n processors listed, $n running\$" "$work/serial.txt" || fail "-smp $n: the other processors did not start"
    ! grep -a '^FAIL ' "$work/serial.txt" > /dev/null || fail "-smp $n: threadtest says a case failed"
    (( $(grep -ac '^threadtest: 0 failures$' "$work/serial.txt") == 2 )) || fail "-smp $n: threadtest did not end with 0 failures, twice"
    # (`latency` runs by itself at up to 8 processors: four lines more.)
    lines=$(( n <= 8 ? 128 : 124 ))
    (( $(grep -ac '^ok   ' "$work/serial.txt") == lines )) || fail "-smp $n: threadtest has $lines lines to say, and said $(grep -ac '^ok   ' "$work/serial.txt")"
    # (Step 18's three: a hand-over then an alert and an event before the
    # waiter runs, a hand-over with no waiter, an alert whose word moved
    # on.)
    grep -aq '^ok   handover: handed the word, then sent an alert and an event before it runs, the waiter.s wait answers 0 and it holds the word; the event.s upcall runs and the alert ends its next wait$' "$work/serial.txt" || fail "-smp $n: threadtest did not say that a waiter handed its word holds it whatever comes before it runs"
    grep -aq '^ok   handover: with no waiter the word is left 0$' "$work/serial.txt" || fail "-smp $n: threadtest did not say that a hand-over with no waiter leaves 0"
    grep -aq '^ok   alert: one whose word moved on does nothing$' "$work/serial.txt" || fail "-smp $n: threadtest did not say that an alert whose word moved on does nothing"
    # (Step 27's part (2): the calls on a word go without the kernel's
    # lock, a wait has one outcome, nobody runs that is stopped.)
    grep -aq '^ok   words: 64 threads lock and unlock 16 locks, and no count under one is lost$' "$work/serial.txt" || fail "-smp $n: threadtest did not say that no count under a lock is lost"
    grep -aq '^ok   words: a hand-over, a deadline and an alert that meet one wait give one outcome, and the word names the waiter exactly then$' "$work/serial.txt" || fail "-smp $n: threadtest did not say that a wait on a word has one outcome"
    grep -aq "^ok   words: a plain wait, a wake and a move take the kernel's one lock no more\$" "$work/serial.txt" || fail "-smp $n: threadtest did not say that a plain wait goes without the kernel's lock"
    # (docs/internals/threads/FAULTS.md: the first touch of a page of
    # anonymous memory is made without the kernel's one lock, zeroed,
    # beside every change of the space.)
    grep -aq "^ok   touch: threads touch pages of their own between each other's, each zero before it is written\$" "$work/serial.txt" || fail "-smp $n: threadtest did not say that every page is zero before it is written"
    grep -aq '^ok   touch: free memory after the rounds is what it was after the first$' "$work/serial.txt" || fail "-smp $n: threadtest did not say that the rounds gave back what they took"
    grep -aq "^ok   touch-unmap: pages touched while another thread maps, unmaps and drops pages beside them are zero or their writer's\$" "$work/serial.txt" || fail "-smp $n: threadtest did not say what pages touched beside a change read"
    grep -aq "^ok   touch: first touches are made without the kernel's one lock\$" "$work/serial.txt" || fail "-smp $n: threadtest did not say that first touches go without the kernel's lock"
    # (Step 12: with every thread slot parked on a word, the scheduler's
    # passes visit no more entries a kernel entry than with none, and
    # the kernel's audit of its thread table finds nothing.)
    grep -aq '^ok   parked: the passes visit no more entries a kernel entry than with none$' "$work/serial.txt" || fail "-smp $n: threadtest did not say what the passes visit with every thread slot parked"
    grep -aq '^ok   parked: a branch could make no thread more (every slot is taken)$' "$work/serial.txt" || fail "-smp $n: threadtest did not fill the thread table with parked threads"
    parked_none=$(figures 'entries of the passes a kernel entry, in thousandths, with none parked: ')
    parked_all=$(figures 'the same with every slot parked: ')
    [[ "$parked_none" =~ ^[0-9]+$ && "$parked_all" =~ ^[0-9]+$ ]] || fail "-smp $n: threadtest did not say its two figures of the passes' entries, once each ($parked_none; $parked_all)"
    # (Step 27, part (1): as many readers of streams, datagram sockets
    # and channels as the process may have, and threads in wait4: none
    # is on a line the passes walk, and what ends one wait readies that
    # thread alone.)
    for what in streams sockets channels children; do
        grep -aq "^ok   waits: $what: the passes visit no more entries a kernel entry than with none\$" "$work/serial.txt" || fail "-smp $n: threadtest did not say what the passes visit with a crowd waiting ($what)"
    done
    for what in streams sockets channels; do
        grep -aq "^ok   waits: $what: each write readied the thread that waits for it and no other\$" "$work/serial.txt" || fail "-smp $n: threadtest did not say that a write readies its own waiter alone ($what)"
    done
    grep -aq '^ok   waits: an alert sent while its target enters a read ends that read$' "$work/serial.txt" || fail "-smp $n: threadtest did not say that an alert sent while its target enters a read ends it"
    latency="not measured (more than 8 processors)"
    queued=$latency
    if (( n <= 8 )); then
        said=
        for under in 'latency: ' 'latency queued: '; do
            for what in 'a channel' 'a pipe'; do
                for which in median worst; do
                    said+="$(figures "${under}microseconds from a write to $what until the thread waiting on it runs, the $which: ") "
                done
                grep -aq "^ok   ${under}the thread waiting on $what ran after every write\$" "$work/serial.txt" || fail "-smp $n: ${under}a thread waiting on $what did not run after a write"
            done
        done
        rounds=$(figures 'latency: rounds: ')
        [[ "$said$rounds" =~ ^([0-9]+\ ){8}[0-9]+$ ]] || fail "-smp $n: threadtest did not say the eight figures of its latency case and its rounds ($said; $rounds)"
        read -r a b c d e f g h <<< "$said"
        latency="a channel $a median and $b worst, a pipe $c median and $d worst, of $rounds rounds each"
        queued="a channel $e median and $f worst, a pipe $g median and $h worst, of $rounds rounds each"
    fi
    # (sysinfo's audit is the kernel's last, at most a second old.)
    table=$(grep -a '^thread table: ' "$work/serial.txt" | tail -n 1)
    [[ "$table" == *"; its rules hold" ]] || fail "-smp $n: sysinfo does not say that the thread table holds its rules ($table)"
    # sysinfo's list of the program's threads, said twice (the program's
    # own, then every thread): the first thread, which waits for sysinfo
    # (or is on its way there); one parked on a word; one parked,
    # suspended and, where there is more than one processor, held to the
    # last.
    held=", held to processor $(( n - 1 ))"
    (( n > 1 )) || held=
    (( $(grep -acE '^process [0-9]+ thread [0-9]+ "raw-main": (ready|running on processor [0-9]+|blocked on handles \(the first: [0-9]+\))(, last on processor [0-9]+)?, [0-9]+\.[0-9]{3} s, [0-9]+ cycles in user mode, first thread, takes the events$' "$work/serial.txt") == 2 )) || fail "-smp $n: sysinfo threads does not say the program's first thread, twice"
    (( $(grep -acE '^process [0-9]+ thread [0-9]+ "raw-worker-0": blocked on a word at 0x[0-9a-f]+, last on processor [0-9]+, [0-9]+\.[0-9]{3} s, [0-9]+ cycles in user mode$' "$work/serial.txt") == 2 )) || fail "-smp $n: sysinfo threads does not say the thread parked on a word, twice"
    (( $(grep -acE "^process [0-9]+ thread [0-9]+ \"raw-worker-1\": blocked on a word at 0x[0-9a-f]+, last on processor [0-9]+, [0-9]+\\.[0-9]{3} s, [0-9]+ cycles in user mode$held, suspended\$" "$work/serial.txt") == 2 )) || fail "-smp $n: sysinfo threads does not say the suspended thread${held:+ held to the last processor}, twice"
    grep -aq '^threads: 3$' "$work/serial.txt" || fail "-smp $n: sysinfo threads PID does not count the program's three threads"
    grep -aqE '^process [0-9]+ thread [0-9]+ \(no name\): running on processor [0-9]+, ' "$work/serial.txt" || fail "-smp $n: sysinfo threads does not say its own thread running"
    grep -aq "^threads made until too_many: $(bound "$n")\$" "$work/serial.txt" || fail "-smp $n: a process's bound of threads is not $(bound "$n")"
    ! grep -aE 'the kernel stopped|the audit of the threads found|every process waits for another|the first process ended|a wait was over and nobody said so' "$work/serial.txt" > /dev/null || fail "-smp $n: the kernel said something went wrong"
    grep -aq '^spawnraw 13$' "$work/serial.txt" || fail "-smp $n: std.thread's spawnRaw test did not exit 13"
    grep -aq '^synclock 13$' "$work/serial.txt" || fail "-smp $n: std.sync's lock test did not exit 13"
    grep -aq "^crashfull: crashed: illegal instruction (the values' arena is full: 64 MiB of values" "$work/serial.txt" || fail "-smp $n: std.crash did not report the thread arena's size"
    grep -aq 'never given back, a loop that does not release its turns with std.thread.Turns)' "$work/serial.txt" || fail "-smp $n: std.crash did not identify thread Turns"
    grep -aq '^  from tests/threads/crash_full_arena_size.mlx:[0-9]*:worker+0x' "$work/serial.txt" || fail "-smp $n: std.crash did not name the thread's entry"
    grep -aq '^crashfull: crashed: illegal instruction (a failed runtime check' "$work/serial.txt" || fail "-smp $n: std.crash reported a small arena with room left as full"
    grep -aq '^thread_turns: main and worker turns release only their own arenas$' "$work/serial.txt" || fail "-smp $n: std.thread.Turns did not isolate turns by arena"
    grep -aq '^  while reading tests/threads/worker.data:7$' "$work/serial.txt" || fail "-smp $n: std.crash did not say the worker's own context"
    (( $(grep -ac '^  on thread [1-9][0-9]* "filler"$' "$work/serial.txt") == 2 )) || fail "-smp $n: std.crash did not name the thread in both reports"
    grep -aq '^threadturns 13$' "$work/serial.txt" || fail "-smp $n: std.thread.Turns' test did not exit 13"
    grep -aq '^syncpark 13$' "$work/serial.txt" || fail "-smp $n: std.sync's parking lot test did not exit 13"
    grep -aq '^identity 13$' "$work/serial.txt" || fail "-smp $n: the thread identity test did not exit 13"
    grep -aq '^filesthreads 13$' "$work/serial.txt" || fail "-smp $n: 8 threads' files did not read back, or a handle was left"
    grep -aq '^threadchurn 13$' "$work/serial.txt" || fail "-smp $n: 200,000 threads one after the other mapped more pairs, or a threadlocal was not fresh"
    grep -aq '^threadcontrol 13$' "$work/serial.txt" || fail "-smp $n: std.thread's set of processors, name or times are not as the calling thread set them"
    grep -aq '^crashtwo 132$' "$work/serial.txt" || fail "-smp $n: two threads failing at once did not end the program with 132"
    (( $(grep -ac '^crashtwo: crashed: illegal instruction' "$work/serial.txt") == 1 )) || fail "-smp $n: two threads failing at once did not make one report"
    (( $(grep -acE ':(first|second)Fails\+0x' "$work/serial.txt") == 1 )) || fail "-smp $n: the report of two failing threads does not name one thread's function"
    grep -aq '^  from tests/threads/crash_two_threads.mlx:[0-9]*:worker+0x' "$work/serial.txt" || fail "-smp $n: the failing thread's entry is not among the frames"
    grep -aq '^crashthread 132$' "$work/serial.txt" || fail "-smp $n: a thread filling its own arena did not end the program with 132"
    grep -aq "^crashthread: crashed: illegal instruction (the values' arena is full" "$work/serial.txt" || fail "-smp $n: the full arena's report does not say so"
    grep -aq '^  from tests/threads/crash_full_arena_thread.mlx:[0-9]*:worker+0x' "$work/serial.txt" || fail "-smp $n: the full arena's thread entry is not among the frames"
    grep -aq '^heaplarge 13$' "$work/serial.txt" || fail "-smp $n: 16 threads on the heap's large blocks did not exit 13"
    grep -aq '^heapalone 13$' "$work/serial.txt" || fail "-smp $n: the heap's large blocks on the main thread alone did not exit 13"
    grep -aq '^tinypage 13$' "$work/serial.txt" || fail "-smp $n: 8 threads on the tiny pages did not exit 13"
    grep -aq '^tinyalone 13$' "$work/serial.txt" || fail "-smp $n: the tiny pages on the main thread alone did not exit 13"
    grep -aq '^diagframes 13$' "$work/serial.txt" || fail "-smp $n: framesOn asked by two threads at once did not answer both"
    grep -aq '^diaggpu 13$' "$work/serial.txt" || fail "-smp $n: a GPU name was read half written"
    grep -aq '^tlthreads 13$' "$work/serial.txt" || fail "-smp $n: two spawnRaw threads did not count in threadlocals of their own"
    grep -aq '^tlmain 13$' "$work/serial.txt" || fail "-smp $n: the main thread's threadlocals were not as the image, or not one per arena"
    grep -aq '^stackhole 13$' "$work/serial.txt" || fail "-smp $n: a thread's stack ran past its hole, or its fault was not the hole's"
    if [[ -n "${BRIX_THREADS_TAGS:-}" ]]; then
        tags=$(output | grep -a "^translations kept of spaces left: on $n processors; " | tail -1) || fail "-smp $n: sysinfo does not say that $n processors keep tags"
        [[ "$tags" =~ \;\ [1-9][0-9]*\ loads\ kept\ them, ]] || fail "-smp $n: no load of a space kept what was under its tag ($tags)"
        ! grep -aq 'a stale tag' "$work/serial.txt" || fail "-smp $n: a load found a change that had not marked its tag"
        echo "     -smp $n: $tags"
    fi
    grep -aqE '^brixOS: x87, SSE and AVX state by XSAVE, [0-9]+ bytes a thread, XCR0 0x[0-9a-f]+ ' "$work/serial.txt" || fail "-smp $n: the kernel did not keep the vector state by XSAVE on -cpu max"
    grep -aq '^vectorstate 13$' "$work/serial.txt" || fail "-smp $n: the threads' YMM registers or their upcalls' context records were not as they set them"
    vectors=$(grep -a '^vector_state: ' "$work/serial.txt" | paste -sd '|' -)
    [[ "$vectors" =~ ^vector_state:\ AVX,\ XCR0\ 0x[0-9a-f]+,\ [0-9]+\ bytes\ of\ XSAVE\ state,\ a\ context\ record\ of\ [0-9]+\ bytes\|vector_state:\ 6\ threads\ kept\ their\ YMM\ registers\ through\ 400\ rounds ]] || fail "-smp $n: the vector state test did not say AVX and its six threads' YMM registers ($vectors)"
    [[ "$vectors" =~ \ [1-9][0-9]*\ handed\ back\ spoiled\; ]] || fail "-smp $n: the vector state test handed back no spoiled context record ($vectors)"
    flushes=$(grep -a '^flushes of spaces on several processors: ' "$work/serial.txt" | tail -n 1)
    [[ "$flushes" == *", 0 waiting" ]] || fail "-smp $n: changes of a space still wait for an answer ($flushes)"
    if (( n == 1 )); then
        [[ "$flushes" == "flushes of spaces on several processors: 0 interrupts, 0 changes, 0 waiting" ]] || fail "-smp 1: a flush was asked for with one processor ($flushes)"
    else
        [[ "$flushes" != *": 0 interrupts,"* ]] || fail "-smp $n: no flush interrupt was taken ($flushes)"
    fi
    kept "$n"
    echo "ok   -smp $n: threadtest at $scale% with a thread's control and sysinfo's list, std.thread, std.sync and step 6's fixtures (${flushes#flushes of spaces on several processors: })"
    echo "     -smp $n: parked: the passes' entries a kernel entry, in thousandths: $parked_none with no thread parked, $parked_all with every slot parked"
    echo "     -smp $n: latency: microseconds from a write until the waiting thread runs, a busy thread a processor: $latency"
    echo "     -smp $n: latency queued: the same with two busy threads a processor: $queued"
    echo "     -smp $n: sysinfo: $table"
    echo "     -smp $n: ${vectors//|/; }"
    current=
done

# A processor without XSAVE (qemu64): the kernel keeps x87 and SSE by
# FXSAVE, its threads' XMM registers and their context records of 704
# bytes, a Linux program's signal frames with FXSAVE's 512 bytes.
current=fxsave
mkfifo "$work/input"
: > "$work/serial.txt"
qemu-system-x86_64 -m 512M -smp 2 -cpu qemu64 -accel tcg,thread=multi -display none -monitor none -no-reboot -serial stdio \
    -kernel "$work/brix.img" < "$work/input" > "$work/serial.txt" 2>&1 &
qemu_pid=$!
exec 3> "$work/input"
wait_for '^root@brix:[^#]*# $' 1 600
printf 'vectorstate; echo "vectorstate $?"; echo @@ vectors; linux-vectors; echo "@@ end $?"\r' >&3
wait_for '^@@ end [0-9]*$' 1 900
exec 3>&-
kill "$qemu_pid" 2> /dev/null || true
wait "$qemu_pid" 2> /dev/null || true
qemu_pid=
rm -f "$work/input"
grep -aqx 'brixOS: x87 and SSE state by FXSAVE (no XSAVE), 512 bytes a thread' <(output) || fail "qemu64: the kernel did not say it keeps the state by FXSAVE"
grep -aqx 'vectorstate 13' <(output) || fail "qemu64: the threads' XMM registers or their upcalls' context records were not as they set them"
grep -aqx 'vector_state: SSE alone (no AVX), a context record of 704 bytes' <(output) || fail "qemu64: the vector state test did not find SSE alone and records of 704 bytes"
fxsave=$(output | grep -a '^vector_state: 6 threads kept their XMM registers through 400 rounds ') || fail "qemu64: the vector state test did not say its six threads' XMM registers"
[[ "$fxsave" =~ \ [1-9][0-9]*\ handed\ back\ spoiled\; ]] || fail "qemu64: the vector state test handed back no spoiled context record ($fxsave)"
printf 'signals with the vector registers loaded: 64\nXMM registers in fpstate ok\na change to fpstate taken back by rt_sigreturn ok\nthe registers after each handler ok\n@@ end 0\n' > "$work/vectors.expected"
output | sed -n '/^@@ vectors$/,/^@@ end [0-9]*$/p' | sed '1d' | grep -v '^$' > "$work/vectors.out"
diff "$work/vectors.expected" "$work/vectors.out" > "$work/vectors.diff" || fail "qemu64: a Linux program's signal frames without XSAVE (< expected, > brixOS): $(cat "$work/vectors.diff")"
kept fxsave
echo "ok   qemu64 (no XSAVE): x87 and SSE by FXSAVE, ${fxsave#vector_state: }; a Linux program's signal frames hold FXSAVE's 512 bytes"
current=
[[ -z "$keep" ]] || echo "     the serial logs are in $keep (threads-smpN.log)"
echo "PASS"
