#!/usr/bin/env bash
# (P), the passes (docs/internals/threads/SMART-THREADS.md, 4.0): what
# the kernel's own work costs, counted by the kernel itself
# (projects/brix/kernel/counters.mlx; system_info's counters, as sysinfo
# says them), while check_brix.sh's system (its kernel, flux, every
# coreutils program and its tools, and sysinfo) runs a fixed workload:
# every coreutils program (tools/brix_programs.sh), brixOS's own calls,
# events, objects and kinds, the signals, two computations at once. Under
# -icount shift=0 on single-threaded TCG the time-stamp counter the
# kernel reads counts the guest's instructions (one a nanosecond). At
# -smp 1 and at -smp 4 (with one processor the pass that looks for work
# for an idle processor and the quiet-tick pass never run).
#
# What makes a run the same run after run (as check_single_thread_speed.sh's
# brixOS half has it): the workload starts with the boot, not when a line
# is typed (the image's init, impulse, runs it as a oneshot service on the
# serial console: nothing waits for the host); -icount's sleep=off moves
# the guest's clock to the next timer when every processor idles (a
# program's timed wait), where it would move with the host's time; -seed
# fixes the processor's random numbers, -rtc ... clock=vm the date;
# -nodefaults leaves out QEMU's default network card and display, whose
# events come in the host's time, and there is no disk (check_brix.sh's
# virtio disk: the workload does not use it, and its reads and writes
# complete in the host's time; with it, two of five runs differed at each
# processor count). So a run is the same, figure for figure, at -smp 1
# and at -smp 4, whatever the host's load: ten runs of each processor
# count, beside other QEMUs and the speed check's single steps, gave one
# line each. (Typed into -serial stdio once the prompt showed, under plain
# -icount shift=0 with the default devices, two runs alone differed in the
# calls, the passes and the interrupt cycles.)
#
# The same run is not the same measure: where the workload starts among
# the ticks (and, at -smp 4, among the other processors' slices) moves the
# figures, and any change of the kernel moves where it starts. So a run
# has a phase, K: the workload begins after a seq of K x 1013 lines. At
# the phases 0 to 4 of one kernel, -smp 1's interrupt_cycles were 11,016
# to 11,964 and its scan_entries 17.12 to 17.20; -smp 4's runnable_entries
# 36.70 to 37.18, its interrupt_cycles 9,524 to 13,127 and its scan passes
# 2,536 to 4,090. Five runs, at the phases 0 to 4, are a check: their
# median is held, and the median of the same five phases of the same
# kernel is the recorded one exactly. Five planted kernels, checked so
# against the record (each its five phases at both counts, beside other
# QEMUs): one with a compare more an entry (nothing counted) passed; one
# with a little work in every system call failed only -smp 1's
# call_cycles (4,144 against 4,130); one that counted an entry more a
# scan only scan_entries (18.18 against 17.35); one whose nearestDeadline
# looked at the table a second time, its count unchanged, only
# interrupt_cycles and idle_cycles (11,253 and 6,661 against 11,147 and
# 6,436); one that counted an entry more a runnableBeyond only -smp 4's
# runnable_entries (38.18 against 37.54). What a plant did not change
# stayed within its bound, though at times past the range recorded
# (scan_entries 17.25, fault_cycles 9,191).
#
# At -smp 4, while a processor idles (as in most of this workload), every
# kernel entry ends with two passes over the threads, one of
# runnableBeyond (kickIdle: whether a thread waits for the idle one) and
# one of noteQuiet (what waits, for the others' slice ends): 22 to 27
# entries each while they went over the process table, 20.6 since step 4
# of the plan has them read the threads' briefs, the lookups for the
# blocked ones included. Before step 4, with the other processors idle,
# a clock_read call held the kernel 7,691 cycles at -smp 4 against 2,168
# at -smp 1, and 1,959 in a kernel without those two passes after a call
# (a probe of 100,000 calls).
# Those passes are the kernel's own work and are held: -smp 4's
# call_cycles and fault_cycles, as at -smp 1, and runnable_per_entry and
# quiet_per_entry, the passes of the two kinds a kernel entry (calls,
# faults and interrupts; 1.00 each when recorded). A kernel that made the
# quiet pass twice an entry passed this check before they were held (its
# call_cycles 17,278 against 12,737 recorded, said only); now it fails
# (call_cycles 17,255 against the bound 12,877, fault_cycles 18,353
# against 15,367, quiet_per_entry 2.00 against 1.01). A second loop over
# the table in each quiet pass, its count unchanged, made call_cycles
# 13,123 (+3.0%); the code graph below refuses it before that. The four processors are one round-robin
# thread of QEMU's on one instruction clock, and that comes on top: a
# processor's cycles in a hold, or in user mode, take in what the others
# ran meanwhile when they run (4,000 setUmask calls held the kernel 9,441
# cycles a call beside a child that spins in user mode, 1,840 more than
# alone; two processes that spin 1.2 x 10^8 instructions each counted
# 479,733,535 user cycles together, 240,007,087 at -smp 1). In this
# workload the other processors mostly idle, so the calls' and faults'
# holds are as steady as at -smp 1 (the five phases of a kernel within
# 0.3%, and within 0.15% of each other's median); the interrupts' and the
# idle takes' are not (9,524 to 13,127, 14,028 to 18,024): those, the
# user cycles and the passes that also run at one processor are said
# there. They are held at -smp 1.
#
# The kernel entries inside a hold (nested: a fault the kernel takes in a
# call, on a page of the program's it did not prepare before it read or
# wrote it) are held at 0 at both counts, as recorded: step 5's item 2
# took them from 238 to 0, and a kernel whose reads prepared no page
# took 28 and passed while they were only said.
#
# What an entries figure is. Since step 12 of the plan a pass goes over
# no table: it walks the lines the thread table keeps
# (projects/brix/kernel/thread.mlx): the ready queue from its head, up to
# the first thread its processor may take (scan) or until enough are
# found (runnableBeyond, noteQuiet, and only while a queued thread has a
# mark: else the queue's count answers and no brief is read); the polled
# waits (the terminal's, the keyboard's, the mouse's, poll's, and a `wait`
# that names a device's node or a group: thread.mlx's Line.forKind), each
# asked once, when an entry of the kernel that may have ended
# one came since they were last asked (poll; the restless ones, a
# fence's, whenever the polled waits are asked: by every pass that
# looks for work for a processor with none, and by scan with a thread at
# hand only once every thread that was ready at the last asking has been
# taken and two ticks have come, so that a switch to a thread at hand
# walks none of them; a walk begins with the newest wait and stops when
# its pass has the ready threads it looks for, and goes to the end once
# two ticks came since every wait was asked); the lists of the objects
# that changed since the last look (wakeNoted, step 27's part (1):
# waiters.mlx, those who wait for that pipe, socket, channel, process, for
# a child, a chunk or a sound output, and nobody else's); the deadline
# heap's top while its time
# has come (expire); and, for an event a running thread has to take, the
# threads the processors are on, while one was queued since the last
# look (anyTold). A thread that waits on a word, or for an object that
# did not change, is on no line: a pass reads nothing of it, however many
# there are. Each of those seven walks
# reads the threads' briefs (16 bytes a thread, all a walk reads of one
# it does not open) and each lookup the process table, at one place, in
# its loop, an entry a round, and counts the rounds its loop ran
# (projects/brix/kernel/scheduler.mlx's find says how; rouse adds the
# rounds of expire and poll to the pass under way, wakeNoted its own; one
# made on the way out of the kernel, outside a pass, counts nowhere).
# Before the figures
# are taken, this script holds that with the code graph (tools/codemap):
# each of the seven walks (scan, runnableBeyond, noteQuiet, expire, poll,
# wakeNoted, anyTold) reads Threads.briefs at one place, as
# const b = &self.*.threads.briefs[k], and opens no other entry than its
# round's thread's: its process as &self.*.processes[b.*.process], its
# record as &self.*.threads.records[k] and its Linux view as
# &self.*.views[k] (for a blocked thread whose wait it polls, or a
# running one whose events it looks at); nearestDeadline (the heap's
# top, which the table says), anyToTell and rouse read none of the four
# themselves; each of the five lookups reads Scheduler.processes at one
# place, as &self.*.processes[k], and not the thread table or the views;
# no other function of scheduler.mlx that a pass calls reads any of the
# four (what a walk needs of its round's thread it hands on: goes,
# goesOn, goesNoted, readied); outside scheduler.mlx only
# native/processes.mlx's list and open read the process table
# (process_list, process_open: system calls no pass reaches), only
# thread.mlx (the table's own: take, release, clear, the lines, the heap
# and the audit) the briefs and the records, and nothing Scheduler.views
# (the Linux layer reads its views through linux/threads.mlx); a reader
# more is refused until it is looked at and added here.
# So a loop that runs a round more counts it, and a pass that reads an
# entry or the table a second time is refused. (Measured while the passes
# read the process table, before step 4: nearestDeadline over capacity +
# 1 entries made deadline_entries 17.00 against the bound 16.16; one more
# read of processes[0] after nearestDeadline's loop and anyToTell's, its
# count unchanged, passed every figure, idle_cycles 6,391 against the
# bound 6,436.) Counting at each read instead, through a function a pass
# calls for each entry, was built and measured: the kernel is built
# without inlining, so it made a clock_read call 1,291 instructions more
# at -smp 4 (the two passes) and a tick at -smp 1 884 more.
#
# Before the figures, two things the kernel with one thread a process
# cannot show by itself. tests/threads/thread_table.mlx, the thread table
# built for the host, exits 13: its bounds (decision 5.2), the process
# slot of a first thread, the ids, and the counts given back when a
# thread is let go. And a kernel whose numberings differ runs the
# workload: in step 4 a process's first thread takes its process's slot,
# so every thread slot is its process's slot, and a pass, a lookup or a
# switch that indexed one table by the other numbering would pass every
# check. Built from a copy of the kernel's sources (its depfile) with
# thread.mlx's APART true, a first thread takes the highest free slot;
# that kernel runs the workload at phase 0 at -smp 1 and -smp 4 and must
# give check_brix.sh's statuses, as the kernel does (its figures are not
# held). A kernel whose switchTo took the thread slot for the process's
# fails there (a fault of the kernel's own); the kernel that is measured
# is built with APART false, which leaves no code of it.
#
# Every run, of either kernel, also fails on the kernel's line that its
# audit of the threads found something (scheduler.mlx's tableWords, made
# where sysinfo asks for the counters): the queue, the heap, the words'
# buckets, and whether each processor is in the loaded set of the space
# it has loaded and in no other.
#
# The figures of a run, the counters' differences over the workload
# (sysinfo before and after it):
#   <kind>_entries   entries a pass read, for each kind of pass (scan,
#                    runnable: runnableBeyond, deadline: nearestDeadline,
#                    tell: anyToTell, quiet: noteQuiet): its own loop's
#                    rounds over the briefs and the process entries of the
#                    lookups it made for a blocked thread (canGo's find,
#                    child, changed, hasChild, groupLives). Bounded at the
#                    recorded median and 1% (at -smp 4 runnable and quiet
#                    only);
#   <kind>_per_entry the passes of runnableBeyond (runnable) and noteQuiet
#                    (quiet) a kernel entry (a call, a fault, an
#                    interrupt): bounded at -smp 4;
#   call_cycles      cycles the kernel lock was held a system call,
#   fault_cycles     a program's fault: bounded at both counts;
#   interrupt_cycles an interrupt (ticks, devices, IPIs: what a tick finds
#                    to do is fixed under icount once a run is),
#   idle_cycles      and a take of the idle loop's: bounded at -smp 1 (an
#                    unseen piece of work in a pass shows here when it is
#                    over 1% of a take);
#   tick_takes       other processors' time slices that ended taking the
#                    kernel (0 while nothing waits to run): bounded at
#                    -smp 4;
#   user_cycles      the cycles in user mode from sysinfo before one
#                    `floats` (a fixed computation over many time slices)
#                    to sysinfo after it: at -smp 1 the base of (S),
#                    tools/check_single_thread_speed.sh; bounded both ways;
# and, said with them, how many calls, faults, interrupts, passes and
# quiet ticks there were.
#
# tools/brix_passes.expected holds, for each figure and processor count,
# the median of the five runs that recorded it, the least and the most,
# and the bound the median of a check's five runs is held to: the median
# and 1% of it (rounded up, and one in the last place at least) above;
# for user_cycles twice the spread and 0.2% of the median on both sides;
# 0 for what cannot happen at one processor (runnable_entries,
# quiet_entries, the passes a kernel entry and tick_takes at -smp 1). It
# names the QEMU it was recorded under (-cpu max is that QEMU's processor,
# and the kernel takes its paths by what CPUID says): a check under
# another QEMU says so, and with each figure out of its bound that the
# QEMU may be why. Every counter counts modulo 2^64; a figure is a
# difference of two readings of one run from the boot, and a difference
# that comes out below 0 (a counter that went round) fails the run. With
# --record this script writes the file; without, it fails when a bounded
# median is out of its bound. A median that is lower than the least
# recorded is said (record again when that is the change's point). A
# record keeps an "up" figure's bound where the file it replaces has a
# lower one, and says so: SMART-THREADS.md 4.0 holds every step against
# the numbers step 1 committed, each not above its median and 1%, so a
# step that records again lowers a bound but never raises it (a step's
# records had raised the -smp 1 call's from step 1's 4,130 to 4,186). A
# raise is the plan's decision, written into the file by hand with it.
# (Four times so far. With step 12: the -smp 1 interrupt's bound, 10,522 to
# 11,400, the recorded median and 1%; a tick's switch keeps the ready
# queue and the lines of the waits, which a round over the table did
# not have to (SMART-THREADS.md's "K2c as built" says what was
# measured). The record under the compiler of codegen epoch 127 has it
# at 10,277 again. With that record: the -smp 1 deadline_entries bound,
# 0.14 to 0.16; the passes read the same entries and are fewer, the
# workload's user code taking less than half the instructions. And with
# the record after phase C, 31 December 2026: the calls' at both
# processor counts and the -smp 1 interrupt's and the -smp 4
# quiet_entries'; the coreutils gather their output since 07297c20f, so
# the workload makes one call for 45 before, the dear ones. And with the
# record under the fast code generator, the same day: the -smp 4
# quiet_entries' once more, the programs taking half the page faults. The
# file's last lines say what was measured.)
# --runs N runs the phases 0 to N - 1 (5; a run takes about 22 s at -smp 1
# and 35 s at -smp 4).
#
#   tools/check_brix_passes.sh [--record] [--runs N] [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
record=0
runs=
compiler=
while [ $# -gt 0 ]; do
    case "$1" in
        --record) record=1 ;;
        --runs) shift; runs=$1 ;;
        -*) echo "check_brix_passes.sh: unknown option $1" >&2; exit 2 ;;
        *) compiler=$1 ;;
    esac
    shift
done
compiler=${compiler:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
runs=${runs:-5}
expected=tools/brix_passes.expected

if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip brixOS: no qemu-system-x86_64"
    exit 0
fi
if [ $record -eq 0 ] && [ ! -f "$expected" ]; then
    echo "check_brix_passes.sh: no $expected (run with --record)" >&2
    exit 2
fi

work=$(mktemp -d)
qemu_pid=
cleanup() {
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -f "$work/serial.txt" ]] && cat -v "$work/serial.txt" | tail -n 30 >&2; exit 1; }

# check_brix.sh's system, and sysinfo.
brix=--target=x86_64-brixos
mkdir -p "$work/bin" "$work/linux-tools/bin"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix projects/init/brixos.mlx -o "$work/impulse"
"$compiler" --quiet --target=x86_64-freestanding --depfile="$work/kernel.d" projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
programs=()
for main in projects/coreutils/*/main.mlx; do
    programs+=("$(basename "$(dirname "$main")")")
done
printf '%s\n' "${programs[@]}" | xargs -P "$(nproc)" -I{} "$compiler" --quiet $brix "projects/coreutils/{}/main.mlx" -o "$work/bin/{}"
for program in cat ls; do
    "$compiler" --quiet "projects/coreutils/$program/main.mlx" -o "$work/linux-tools/bin/$program"
done
for tool in snapshot brixfs floats signals native events objects kinds sysinfo; do
    "$compiler" --quiet $brix "projects/brix/tools/$tool/main.mlx" -o "$work/$tool"
done
# The workload, a script of flux's: sysinfo before and after the work,
# then once more after one floats; each program's status, then the
# three sysinfo outputs (printed after the work: the serial line's
# speed is the host's).
# (A run's phase, K: the workload starts after a seq of K x 1013 lines,
# at another place among the ticks and the other processors' slices.)
cat > "$work/passes" <<'END'
cd /temporary
@@PHASE@@
sysinfo > /temporary/p0
flux /system/programs/every-program < /devices/null > /temporary/programs 2>&1
native > /devices/null; a=$?
events > /devices/null; b=$?
objects > /devices/null; c=$?
kinds > /devices/null; d=$?
signals > /devices/null 2>&1; e=$?
floats > /temporary/f1 & floats > /temporary/f2; wait
sysinfo > /temporary/p1
floats > /temporary/f3
sysinfo > /temporary/p2
echo "@@ statuses $a $b $c $d $e $(wc -l < /temporary/programs) $(cat /temporary/f1 /temporary/f2 /temporary/f3 | sort -u | wc -l) $(tail -n 1 /temporary/programs)"
echo @@ p0; cat /temporary/p0; echo @@ p1; cat /temporary/p1; echo @@ p2; cat /temporary/p2
echo @@ passes done
END
# (Run by impulse from the boot: a oneshot service on the serial console.)
printf '%s\n' "description = tools/check_brix_passes.sh's workload" "type = oneshot" \
    "exec = flux /system/programs/passes" "stdio = /devices/console" > "$work/passes.service"
# The image of phase $1 (brix.$1.img), with the kernel $work/kernel$2.
image() {
    local phase=$1 tag=${2:-}
    [[ -f "$work/brix$tag.$phase.img" ]] && return 0
    if (( phase == 0 )); then
        sed '/^@@PHASE@@$/d' "$work/passes" > "$work/passes.$phase"
    else
        sed "s|^@@PHASE@@\$|seq 1 $(( phase * 1013 )) > /devices/null|" "$work/passes" > "$work/passes.$phase"
    fi
    "$work/brix-image" "$work/kernel$tag" "$work/brix$tag.$phase.img" "impulse=$work/impulse" "settings/init/services/passes.service=$work/passes.service" "flux=$work/flux" "snapshot=$work/snapshot" "brixfs=$work/brixfs" "floats=$work/floats" "signals=$work/signals" "native=$work/native" "events=$work/events" "objects=$work/objects" "kinds=$work/kinds" "sysinfo=$work/sysinfo" "passes=$work/passes.$phase" "linux-cat=$work/linux-tools/bin/cat" "linux-ls=$work/linux-tools/bin/ls" "every-program=tools/brix_programs.sh" "$work/bin/" > "$work/image.$phase.txt" 2>&1 || { cat "$work/image.$phase.txt" >&2; fail "brix-image"; }
}
image 0
echo "ok   the kernel and check_brix.sh's system with sysinfo and the workload build"

# The passes' reads of the threads' briefs (and of their processes,
# records and Linux views) and the lookups' reads of the process table,
# by the code graph (the header: what an entries figure
# is). A function's lines are from its line in the outline to the next
# one's; a read is the field's name at the line and column the graph
# gives.
"$compiler" --quiet tools/codemap/main.mlx -o "$work/mlx-codemap"
codemap() { "$work/mlx-codemap" -C "$repo_root" "$@"; }
scheduler_file=projects/brix/kernel/scheduler.mlx
thread_file=projects/brix/kernel/thread.mlx
passes="scan runnableBeyond nearestDeadline noteQuiet anyToTell"
# (The walks: the passes that read briefs themselves and the four they
# share; the plain ones read no table.)
walks="scan runnableBeyond noteQuiet expire poll wakeNoted anyTold"
plain="nearestDeadline anyToTell rouse"
lookups="find child changed hasChild groupLives"
codemap outline "$scheduler_file" | awk '$2 == "function" { print $1, $3 }' > "$work/functions"
codemap refs "$scheduler_file:Scheduler.processes" > "$work/table-refs"
codemap refs "$thread_file:Threads.briefs" > "$work/brief-refs"
codemap refs "$thread_file:Threads.records" > "$work/record-refs"
codemap refs "$scheduler_file:Scheduler.views" > "$work/view-refs"
[[ -s "$work/functions" ]] && grep -q '^projects/' "$work/table-refs" && grep -q '^projects/' "$work/brief-refs" && grep -q '^projects/' "$work/record-refs" && grep -q '^projects/' "$work/view-refs" \
    || fail "mlx-codemap found no functions of $scheduler_file, or no reads of Scheduler.processes, Threads.briefs, Threads.records or Scheduler.views"
# Each read in scheduler.mlx of a field ($1, its references): "function
# <TAB> the line from the field's name on <TAB> the line", into $2.
reads() {
    awk -v file="$scheduler_file" '
        FILENAME == ARGV[1] { start[++n] = $1; name[n] = $2; next }
        FILENAME == ARGV[2] { source[FNR] = $0; next }
        index($0, file ":") == 1 && / read: / {
            split($0, at, ":"); line = at[2] + 0; column = at[3] + 0
            holder = ""
            for (k = 1; k <= n; k++) if (start[k] <= line) holder = name[k]
            text = source[line]; gsub(/^ +| +$/, "", text)
            print holder "\t" substr(source[line], column) "\t" text
        }' "$work/functions" "$scheduler_file" "$1" > "$2"
}
reads "$work/table-refs" "$work/table-reads"
reads "$work/brief-refs" "$work/brief-reads"
reads "$work/record-refs" "$work/record-reads"
reads "$work/view-refs" "$work/view-reads"
# How many reads function $2 makes in $1; with $3, those whose field is
# not followed by $3. said: the line of its first such read.
count() { awk -F '\t' -v n="$2" -v at="${3:-}" '$1 == n && (at == "" || index($2, at) != 1)' "$1" | wc -l; }
said() { awk -F '\t' -v n="$2" -v at="${3:-}" '$1 == n && (at == "" || index($2, at) != 1) { print $3; exit }' "$1"; }
for name in $walks $plain $lookups; do
    grep -q " $name\$" "$work/functions" || fail "no Scheduler.$name in $scheduler_file (mlx-codemap outline): this check names the passes' functions"
done
for name in $plain; do
    [[ $(count "$work/brief-reads" "$name") -eq 0 && $(count "$work/table-reads" "$name") -eq 0 && $(count "$work/record-reads" "$name") -eq 0 && $(count "$work/view-reads" "$name") -eq 0 ]] \
        || fail "Scheduler.$name reads the thread table, the process table or the Linux views itself: it walks nothing, and counts no round"
done
for name in $walks; do
    [[ $(count "$work/brief-reads" "$name") -eq 1 ]] || fail "Scheduler.$name reads the briefs at $(count "$work/brief-reads" "$name") places (mlx-codemap refs of Threads.briefs): a pass reads them at one, in its loop, so that the rounds it counts are the briefs it read"
    awk -F '\t' -v n="$name" '$1 == n' "$work/brief-reads" | to_end grep -q 'const b = &self\.\*\.threads\.briefs\[k\]' \
        || fail "Scheduler.$name reads the briefs as \"$(said "$work/brief-reads" "$name")\", not as one brief a round (const b = &self.*.threads.briefs[k])"
    [[ $(count "$work/table-reads" "$name" 'processes[b.*.process]') -eq 0 ]] \
        || fail "Scheduler.$name reads the process table other than as its round's thread's process (processes[b.*.process]): \"$(said "$work/table-reads" "$name" 'processes[b.*.process]')\""
    [[ $(count "$work/record-reads" "$name" 'records[k]') -eq 0 ]] \
        || fail "Scheduler.$name reads the thread records other than as its round's thread's (records[k]): \"$(said "$work/record-reads" "$name" 'records[k]')\""
    [[ $(count "$work/view-reads" "$name" 'views[k]') -eq 0 ]] \
        || fail "Scheduler.$name reads the Linux views other than as its round's thread's (views[k]): \"$(said "$work/view-reads" "$name" 'views[k]')\""
done
for name in $lookups; do
    reads=$(count "$work/table-reads" "$name")
    [[ $reads -eq 1 ]] || fail "Scheduler.$name reads the process table at $reads places (mlx-codemap refs of Scheduler.processes): a lookup reads it at one, in its loop, so that the rounds it counts are the entries it read"
    awk -F '\t' -v n="$name" '$1 == n' "$work/table-reads" | to_end grep -q 'const [pq] = &self\.\*\.processes\[k\]' \
        || fail "Scheduler.$name reads the process table as \"$(said "$work/table-reads" "$name")\", not as one entry a round (&self.*.processes[k])"
    [[ $(count "$work/brief-reads" "$name") -eq 0 && $(count "$work/record-reads" "$name") -eq 0 && $(count "$work/view-reads" "$name") -eq 0 ]] \
        || fail "Scheduler.$name, a lookup of the process table, reads the thread table or the Linux views too: those entries count for no pass"
done
# What the passes call in scheduler.mlx, and what that calls (callees).
readers=" $(cat "$work/table-reads" "$work/brief-reads" "$work/record-reads" "$work/view-reads" | awk -F '\t' '{ print $1 }' | sort -u | tr '\n' ' ')"
reached=" $passes "
todo=$passes
while [[ -n "${todo// /}" ]]; do
    next=
    for name in $todo; do
        for callee in $(codemap callees "$scheduler_file:Scheduler.$name" | awk -v file="$scheduler_file" '$2 == file ":" || index($2, file ":") == 1 { sub(/^Scheduler\./, "", $NF); print $NF }' | sort -u); do
            [[ "$reached" == *" $callee "* ]] && continue
            reached="$reached$callee "
            next="$next $callee"
            if [[ "$readers" == *" $callee "* && " $lookups $walks " != *" $callee "* ]]; then
                fail "a pass calls Scheduler.$callee (through Scheduler.$name), which reads the process or the thread table, or the Linux views, itself: its entries count for no pass"
            fi
        done
    done
    todo=$next
done
# Outside scheduler.mlx: native/processes.mlx's two of the process table
# (list, open), the thread table's own (thread.mlx's Threads) of the
# briefs and the records, and none of Scheduler.views.
outside=$(grep '^projects/' "$work/table-refs" | grep -v "^$scheduler_file:" | sed 's/:.*//' | sort | uniq -c | awk '{ print $2 " " $1 }' | tr '\n' ' ')
[[ "$outside" == "projects/brix/kernel/native/processes.mlx 2 " ]] || fail "the process table is read outside scheduler.mlx at other places than native/processes.mlx's list and open ($outside): whether a pass reaches them is to be looked at, and this check told"
others=$(cat "$work/brief-refs" "$work/record-refs" | awk -v s="$scheduler_file:" -v t="$thread_file:" '/^projects\// && / read: / && index($0, s) != 1 && index($0, t) != 1 { sub(/:.*/, ""); print }' | sort -u | tr '\n' ' ')
[[ -z "$others" ]] || fail "the thread table's briefs or records are read outside scheduler.mlx and thread.mlx ($others): whether a pass reaches them is to be looked at, and this check told"
views=$(awk -v s="$scheduler_file:" '/^projects\// && / read: / && index($0, s) != 1 { sub(/:.*/, ""); print }' "$work/view-refs" | sort -u | tr '\n' ' ')
[[ -z "$views" ]] || fail "Scheduler.views is read outside scheduler.mlx ($views): the Linux layer reads its views through linux/threads.mlx"
echo "ok   the code graph: the seven walks of the passes each read the briefs at one place, a brief a round, and open only that thread's process, record and Linux view; nearestDeadline, anyToTell and rouse read no table; the five lookups each read the process table at one place; the passes reach no other reader (${reached# })"
output() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
# Waits (up to $2 s, 600 by default) until the output has a line matching
# $1; fails at once when the kernel stopped by a fault of its own (it
# halts, and QEMU goes on).
wait_for() {
    local tries=0 most=$(( ${2:-600} * 10 ))
    until output | to_end grep -q -- "$1"; do
        (( tries++ < most )) || fail "no \"$1\" on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        output > "$work/serial.now"
        if grep -q '^brixOS: the kernel stopped' "$work/serial.now"; then fail "the kernel stopped (a fault of its own)"; fi
        sleep 0.1
    done
}

# The counters of one sysinfo output ($1) as "name value" lines.
counters() {
    awk '
        /^page faults: / { gsub(",", ""); print "syscalls", $6 }
        /^user mode: / { print "user", $3 }
        /^kernel held by system calls: / { print "call_c", $6; print "call_n", $8 }
        /^kernel held by faults: / { print "fault_c", $5; print "fault_n", $7 }
        /^kernel held by interrupts: / { print "interrupt_c", $5; print "interrupt_n", $7 }
        /^kernel held by the idle loop: / { print "idle_c", $7; print "idle_n", $9 }
        /^kernel entries inside a hold: / { print "nested", $6 }
        /^pass [A-Za-z]*: / { sub(":", "", $2); print $2 "_p", $3; print $2 "_e", $5 }
        /^slice ends taking the kernel: / { print "tick_takes", $6 }
        /^slice ends without the kernel: / { print "quiet_ticks", $6 }
    ' "$1" | tr -d ','
}

# One run at $1 processors, of phase $3: the workload's figures into $2, a
# line each ("name value"); with the kernel $work/kernel$4.
run() {
    local smp=$1 into=$2 phase=$3 tag=${4:-}
    image "$phase" "$tag"
    : > "$work/serial.txt"
    # (No disk: the workload does not use one, and a virtio disk's reads
    # and writes complete in the host's time.)
    qemu-system-x86_64 -accel tcg,thread=single -icount shift=0,sleep=off -smp "$smp" -m 256M -cpu max \
        -nodefaults -vga none -display none -monitor none -no-reboot -seed 1 -rtc base=2026-01-01T00:00:00,clock=vm \
        -serial "file:$work/serial.txt" -kernel "$work/brix$tag.$phase.img" < /dev/null > "$work/qemu.txt" 2>&1 &
    qemu_pid=$!
    wait_for '^@@ passes done$' 1200
    kill "$qemu_pid" 2> /dev/null || true
    wait "$qemu_pid" 2> /dev/null || true
    qemu_pid=
    output > "$work/run.txt"
    # (The kernel's audit of its threads, which it says once.)
    ! grep -q '^brixOS: the audit of the threads found ' "$work/run.txt" || fail "the kernel's audit found something: $(grep '^brixOS: the audit of the threads found ' "$work/run.txt")"
    # Each program as check_brix.sh has it: native 7, the others 0;
    # every coreutils program run to the end (its last line, and more
    # lines than there are programs); the three floats alike.
    local statuses
    statuses=$(sed -n 's/^@@ statuses //p' "$work/run.txt" | tail -n 1)
    [[ "$statuses" =~ ^7\ 0\ 0\ 0\ 0\ ([0-9]+)\ 1\ @@\ done$ ]] || fail "the workload did not run as check_brix.sh's does (native, events, objects, kinds, signals, the coreutils' lines, floats, their last line: $statuses)"
    (( BASH_REMATCH[1] > 300 )) || fail "the coreutils programs said only ${BASH_REMATCH[1]} lines"
    sed -n '/^@@ p0$/,/^@@ p1$/p' "$work/run.txt" > "$work/p0"
    sed -n '/^@@ p1$/,/^@@ p2$/p' "$work/run.txt" > "$work/p1"
    sed -n '/^@@ p2$/,/^@@ passes done$/p' "$work/run.txt" > "$work/p2"
    grep -q '^pass noteQuiet: ' "$work/p0" || fail "sysinfo says no counters (an older kernel?)"
    counters "$work/p0" > "$work/c0"
    counters "$work/p1" > "$work/c1"
    counters "$work/p2" > "$work/c2"
    awk '
        FILENAME == ARGV[1] { a[$1] = $2; next }
        FILENAME == ARGV[2] { b[$1] = $2; next }
        { c[$1] = $2 }
        # (A counter that went round between the readings: below 0. The
        # counters count modulo 2^64; from the boot of a run under QEMU
        # none comes near it.)
        function d(name) { if (b[name] - a[name] < 0) print "wrapped " name; return b[name] - a[name] }
        function per(cycles, count) { return d(count) == 0 ? 0 : int(d(cycles) / d(count) + 0.5) }
        function each(entries, passes) { return d(passes) == 0 ? "0.00" : sprintf("%.2f", d(entries) / d(passes)) }
        END {
            print "call_cycles", per("call_c", "call_n")
            print "fault_cycles", per("fault_c", "fault_n")
            print "interrupt_cycles", per("interrupt_c", "interrupt_n")
            print "idle_cycles", per("idle_c", "idle_n")
            print "scan_entries", each("scan_e", "scan_p")
            print "runnable_entries", each("runnableBeyond_e", "runnableBeyond_p")
            print "deadline_entries", each("nearestDeadline_e", "nearestDeadline_p")
            print "tell_entries", each("anyToTell_e", "anyToTell_p")
            print "quiet_entries", each("noteQuiet_e", "noteQuiet_p")
            entries = d("call_n") + d("fault_n") + d("interrupt_n")
            print "runnable_per_entry", entries == 0 ? "0.00" : sprintf("%.2f", d("runnableBeyond_p") / entries)
            print "quiet_per_entry", entries == 0 ? "0.00" : sprintf("%.2f", d("noteQuiet_p") / entries)
            print "tick_takes", d("tick_takes")
            if (c["user"] - b["user"] < 0) print "wrapped user"
            print "user_cycles", c["user"] - b["user"]
            print "calls", d("call_n")
            print "faults", d("fault_n")
            print "interrupts", d("interrupt_n")
            print "nested", d("nested")
            print "scan_passes", d("scan_p")
            print "runnable_passes", d("runnableBeyond_p")
            print "deadline_passes", d("nearestDeadline_p")
            print "tell_passes", d("anyToTell_p")
            print "quiet_passes", d("noteQuiet_p")
            print "quiet_ticks", d("quiet_ticks")
            print "workload_user_cycles", d("user")
        }
    ' "$work/c0" "$work/c1" "$work/c2" > "$into"
    ! grep -q '^wrapped ' "$into" || fail "a counter went round between two readings of one run ($(grep '^wrapped ' "$into" | tr '\n' ' ')): a difference modulo 2^64 is not taken here"
}

# The figures that are bounded, and how (a check's median of five phases
# against the recorded one): "up" not above the median and 1% of it;
# "both" within twice the spread and 0.2% of the median on either side;
# "none" 0 (what cannot happen at one processor: the passes for the other
# processors, their slice ends; and at both counts the kernel's entries
# inside a hold, the header). At -smp 4 the calls' and faults' holds,
# the entries of the two passes that run there alone, those passes a
# kernel entry and the slice ends that take the kernel (the interrupts'
# and idle takes' holds and the user cycles ride on the one clock of four
# processors: the header). The others are said.
bounded() {
    case "$1 $2" in
        "1 runnable_entries"|"1 quiet_entries"|"1 "*_per_entry|"1 tick_takes"|"1 nested"|"4 nested") echo none ;;
        "1 call_cycles"|"1 fault_cycles"|"1 interrupt_cycles"|"1 idle_cycles"|"1 "*_entries) echo up ;;
        "1 user_cycles") echo both ;;
        "4 call_cycles"|"4 fault_cycles"|"4 runnable_entries"|"4 quiet_entries"|"4 "*_per_entry|"4 tick_takes") echo up ;;
        *) echo said ;;
    esac
}

# The thread table built for the host (the header).
"$compiler" --quiet tests/threads/thread_table.mlx -o "$work/thread_table"
table_status=0
"$work/thread_table" > "$work/thread_table.txt" 2>&1 || table_status=$?
[[ $table_status -eq 13 ]] || { cat "$work/thread_table.txt" >&2; fail "tests/threads/thread_table.mlx exited $table_status"; }
echo "ok   the thread table's bounds, ids and counts (tests/threads/thread_table.mlx)"

# A kernel whose thread slots are not its processes' runs the workload
# (the header): thread.mlx's APART, in a copy of the kernel's sources.
while read -r source; do
    mkdir -p "$work/apart/$(dirname "$source")"
    cp "$source" "$work/apart/$source"
done < "$work/kernel.d"
sed -i 's/^pub const APART: bool = false$/pub const APART: bool = true/' "$work/apart/projects/brix/kernel/thread.mlx"
grep -q '^pub const APART: bool = true$' "$work/apart/projects/brix/kernel/thread.mlx" || fail "projects/brix/kernel/thread.mlx has no line 'pub const APART: bool = false'"
"$compiler" --quiet --target=x86_64-freestanding "$work/apart/projects/brix/kernel/main.mlx" -o "$work/kernel-apart"
for smp in 1 4; do
    started=$(date +%s)
    run "$smp" "$work/apart.$smp" 0 -apart
    echo "ok   -smp $smp, the kernel with its thread slots apart from its processes' (APART): the workload's statuses as check_brix.sh's ($(( $(date +%s) - started )) s)"
done

# The QEMU of this run, and the one the file was recorded under.
qemu=$(qemu-system-x86_64 --version | to_end head -n 1 | sed 's/^QEMU emulator version \([^ ]*\).*/\1/')
recorded_qemu=
[[ $record -eq 1 ]] || recorded_qemu=$(awk '$1 == "qemu" { print $2 }' "$expected")
qemu_note=
if [[ $record -eq 0 && "$recorded_qemu" != "$qemu" ]]; then
    qemu_note="; recorded under QEMU ${recorded_qemu:-(none named)}, run under $qemu: -cpu max is another processor there, which may be why"
    echo "note $expected was recorded under QEMU ${recorded_qemu:-(none named)} and this is $qemu (-cpu max): a figure may move with it"
fi

# Run k at phase k - 1, in a check as in the record.
for smp in 1 4; do
    for (( k = 1; k <= runs; k++ )); do
        started=$(date +%s)
        run "$smp" "$work/figures.$smp.$k" $(( k - 1 ))
        echo "ok   -smp $smp, run $k, phase $(( k - 1 )) ($(( $(date +%s) - started )) s): $(tr '\n' ' ' < "$work/figures.$smp.$k")"
    done
done

# The median, least and most of figure $2 over the runs at $1 processors.
summary() {
    for (( k = 1; k <= runs; k++ )); do awk -v n="$2" '$1 == n { print $2 }' "$work/figures.$1.$k"; done | sort -g | awk '
        { v[NR] = $1 }
        END {
            median = (NR % 2 == 1) ? v[(NR + 1) / 2] : (v[NR / 2] + v[NR / 2 + 1]) / 2
            decimals = (index(v[1], ".") > 0) ? 2 : 0
            printf "%s %s %s\n", sprintf("%." decimals "f", median), v[1], v[NR]
        }'
}

if [ $record -eq 1 ]; then
    # The file this record replaces: its "up" bounds are the most a new
    # one may be (the header).
    : > "$work/previous"
    [[ ! -f "$expected" ]] || cp "$expected" "$work/previous"
    : > "$work/kept"
    {
        echo "# (P), tools/check_brix_passes.sh --record at $(git rev-parse --short HEAD)$(git diff --quiet HEAD -- projects std tools ':!tools/brix_passes.expected' ':!tools/single_thread_speed.expected' || echo ' and the changes on it'): $runs runs at each processor count, at the phases 0 to $(( runs - 1 )), under -icount shift=0,sleep=off on single-threaded TCG, the workload started with the boot."
        echo "# processors, figure, the runs' median, least and most, and the bound a check's median is held to (up: not above it; none: 0, what cannot happen at one processor or inside a hold; both: the two ends; said: no bound)."
        echo "qemu $qemu -cpu max"
        for smp in 1 4; do
            names=$(awk '{ print $1 }' "$work/figures.$smp.1")
            for name in $names; do
                how=$(bounded "$smp" "$name")
                previous=$(awk -v s="$smp" -v n="$name" '$1 == s && $2 == n && $6 == "up" { print $7 }' "$work/previous")
                summary "$smp" "$name" | awk -v smp="$smp" -v name="$name" -v how="$how" -v previous="$previous" -v kept="$work/kept" '
                    {
                        median = $1; least = $2; most = $3; spread = most - least
                        decimals = (index(median, ".") > 0) ? 2 : 0
                        if (how == "up") {
                            # (1% of the median, rounded up, and one in
                            # the last place at least: a count that is
                            # rare, 0 in five runs and 1 in the sixth,
                            # is not out of its bound.)
                            margin = median / 100
                            if (decimals == 0 && margin != int(margin)) margin = int(margin) + 1
                            if (margin < (decimals == 0 ? 1 : 0.01)) margin = (decimals == 0 ? 1 : 0.01)
                            bound = sprintf("%." decimals "f", median + margin)
                            if (previous != "" && previous + 0 < bound + 0) {
                                printf "kept -smp %s %s bound %s, the file'"'"'s before this record (the median and 1%%: %s)\n", smp, name, previous, bound >> kept
                                bound = previous
                            }
                        } else if (how == "none") {
                            bound = sprintf("%." decimals "f", 0)
                        } else if (how == "both") {
                            margin = int(median / 500) + 1
                            bound = sprintf("%d..%d", median - 2 * spread - margin, median + 2 * spread + margin)
                        } else bound = "-"
                        printf "%s %s %s %s %s %s %s\n", smp, name, median, least, most, how, bound
                    }'
            done
        done
    } > "$expected"
    echo "recorded $expected"
    cat "$work/kept"
    cat "$expected"
    exit 0
fi

# Held against the file: the median of the runs (phases 0 to runs - 1).
out=0
for smp in 1 4; do
    while read -r name _; do
        read -r value low high <<< "$(summary "$smp" "$name")"
        line=$(awk -v smp="$smp" -v n="$name" '$1 == smp && $2 == n' "$expected")
        [[ "$name" == qemu ]] && continue
        [ -n "$line" ] || { echo "new  -smp $smp $name $value (not in $expected)"; continue; }
        read -r _ _ median least most how bound <<< "$line"
        verdict=$(awk -v v="$value" -v least="$least" -v how="$how" -v bound="$bound" '
            BEGIN {
                if (how == "up" || how == "none") { print (v + 0 > bound + 0) ? "above" : (v + 0 < least + 0) ? "below" : "within"; exit }
                if (how == "both") { split(bound, b, "\\.\\."); print (v + 0 > b[2] + 0) ? "above" : (v + 0 < b[1] + 0) ? "under" : "within"; exit }
                print "said"
            }')
        case "$verdict" in
            above|under) echo "FAIL -smp $smp $name $value ($low to $high), bound $bound (recorded $median, $least to $most$qemu_note)"; out=1 ;;
            below) echo "ok   -smp $smp $name $value ($low to $high), below the least recorded ($least; bound $bound): record again if that is the point" ;;
            within) echo "ok   -smp $smp $name $value ($low to $high; bound $bound; recorded $median, $least to $most)" ;;
            *) echo "said -smp $smp $name $value ($low to $high; recorded $median, $least to $most)" ;;
        esac
    done < "$work/figures.$smp.1"
done
[ $out -eq 0 ] || exit 1
echo "ok   the kernel's passes, its lock's holds and the user cycles are within $expected"
