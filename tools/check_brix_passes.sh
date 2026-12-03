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
# At -smp 4 the four processors are one round-robin thread of QEMU's on
# one instruction clock: a processor's cycles in a hold of the kernel, or
# in user mode, take in what the other three ran meanwhile. 4,000 setUmask
# calls held the kernel 7,601 cycles a call alone and 9,441 beside a child
# that spins in user mode (2,078 and 2,081 at -smp 1); two processes that
# spin 1.2 x 10^8 instructions each counted 479,733,535 user cycles
# together (240,007,087 at -smp 1). So at -smp 4 only what does not ride
# on that clock is held: the entries the two passes that run there alone
# look at (runnableBeyond's, noteQuiet's) and the slices that ended taking
# the kernel; the cycles, and the passes that also run at one processor,
# are said. They are held at -smp 1.
#
# The figures of a run, the counters' differences over the workload
# (sysinfo before and after it):
#   <kind>_entries   entries of the process table a pass looked at, for
#                    each kind of pass (scan, runnable: runnableBeyond,
#                    deadline: nearestDeadline, tell: anyToTell, quiet:
#                    noteQuiet): its own loop's rounds and the entries of
#                    the lookups it made for a blocked process (canGo's
#                    find, child, changed, hasChild, groupLives). Bounded,
#                    not above (at -smp 4 runnable and quiet only);
#   call_cycles      cycles the kernel lock was held a system call,
#   fault_cycles     a program's fault,
#   interrupt_cycles an interrupt (ticks, devices, IPIs: what a tick finds
#                    to do is fixed under icount once a run is),
#   idle_cycles      and a take of the idle loop's: bounded, not above, at
#                    -smp 1 (work a pass does that its count does not see,
#                    a second loop over the table, shows here);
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
# quiet_entries and tick_takes at -smp 1). With --record this script
# writes the file; without, it fails when a bounded median is out of its
# bound. A median that is lower than the least recorded is said (record
# again when that is the change's point). --runs N runs the phases 0 to
# N - 1 (5; a run takes about 22 s at -smp 1 and 35 s at -smp 4).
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
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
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
# The image of phase $1 (brix.$1.img).
image() {
    local phase=$1
    [[ -f "$work/brix.$phase.img" ]] && return 0
    if (( phase == 0 )); then
        sed '/^@@PHASE@@$/d' "$work/passes" > "$work/passes.$phase"
    else
        sed "s|^@@PHASE@@\$|seq 1 $(( phase * 1013 )) > /devices/null|" "$work/passes" > "$work/passes.$phase"
    fi
    "$work/brix-image" "$work/kernel" "$work/brix.$phase.img" "impulse=$work/impulse" "settings/init/services/passes.service=$work/passes.service" "flux=$work/flux" "snapshot=$work/snapshot" "brixfs=$work/brixfs" "floats=$work/floats" "signals=$work/signals" "native=$work/native" "events=$work/events" "objects=$work/objects" "kinds=$work/kinds" "sysinfo=$work/sysinfo" "passes=$work/passes.$phase" "linux-cat=$work/linux-tools/bin/cat" "linux-ls=$work/linux-tools/bin/ls" "every-program=tools/brix_programs.sh" "$work/bin/" > "$work/image.$phase.txt" 2>&1 || { cat "$work/image.$phase.txt" >&2; fail "brix-image"; }
}
image 0
echo "ok   the kernel and check_brix.sh's system with sysinfo and the workload build"
output() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
# Waits (up to $2 s, 600 by default) until the output has a line matching $1.
wait_for() {
    local tries=0 most=$(( ${2:-600} * 10 ))
    until output | to_end grep -q -- "$1"; do
        (( tries++ < most )) || fail "no \"$1\" on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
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
# line each ("name value").
run() {
    local smp=$1 into=$2 phase=$3
    image "$phase"
    : > "$work/serial.txt"
    # (No disk: the workload does not use one, and a virtio disk's reads
    # and writes complete in the host's time.)
    qemu-system-x86_64 -accel tcg,thread=single -icount shift=0,sleep=off -smp "$smp" -m 256M -cpu max \
        -nodefaults -vga none -display none -monitor none -no-reboot -seed 1 -rtc base=2026-01-01T00:00:00,clock=vm \
        -serial "file:$work/serial.txt" -kernel "$work/brix.$phase.img" < /dev/null > "$work/qemu.txt" 2>&1 &
    qemu_pid=$!
    wait_for '^@@ passes done$' 1200
    kill "$qemu_pid" 2> /dev/null || true
    wait "$qemu_pid" 2> /dev/null || true
    qemu_pid=
    output > "$work/run.txt"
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
        function d(name) { return b[name] - a[name] }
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
            print "tick_takes", d("tick_takes")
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
}

# The figures that are bounded, and how (a check's median of five phases
# against the recorded one): "up" not above the median and 1% of it;
# "both" within twice the spread and 0.2% of the median on either side; "none" 0 (what cannot happen at one
# processor: the passes for the other processors, their slice ends). At
# -smp 4 only the two passes that run there alone and the slice ends that
# take the kernel (the rest rides on the one clock of four processors:
# the header). The others are said.
bounded() {
    case "$1 $2" in
        "1 runnable_entries"|"1 quiet_entries"|"1 tick_takes") echo none ;;
        "1 call_cycles"|"1 fault_cycles"|"1 interrupt_cycles"|"1 idle_cycles"|"1 "*_entries) echo up ;;
        "1 user_cycles") echo both ;;
        "4 runnable_entries"|"4 quiet_entries"|"4 tick_takes") echo up ;;
        *) echo said ;;
    esac
}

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
    {
        echo "# (P), tools/check_brix_passes.sh --record at $(git rev-parse --short HEAD)$(git diff --quiet HEAD -- projects std tools || echo ' and the changes on it'): $runs runs at each processor count, at the phases 0 to $(( runs - 1 )), under -icount shift=0,sleep=off on single-threaded TCG, the workload started with the boot."
        echo "# processors, figure, the runs' median, least and most, and the bound a check's median is held to (up: not above it; none: 0, what cannot happen at one processor; both: the two ends; said: no bound)."
        for smp in 1 4; do
            names=$(awk '{ print $1 }' "$work/figures.$smp.1")
            for name in $names; do
                how=$(bounded "$smp" "$name")
                summary "$smp" "$name" | awk -v smp="$smp" -v name="$name" -v how="$how" '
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
    cat "$expected"
    exit 0
fi

# Held against the file: the median of the runs (phases 0 to runs - 1).
out=0
for smp in 1 4; do
    while read -r name _; do
        read -r value low high <<< "$(summary "$smp" "$name")"
        line=$(awk -v smp="$smp" -v n="$name" '$1 == smp && $2 == n' "$expected")
        [ -n "$line" ] || { echo "new  -smp $smp $name $value (not in $expected)"; continue; }
        read -r _ _ median least most how bound <<< "$line"
        verdict=$(awk -v v="$value" -v least="$least" -v how="$how" -v bound="$bound" '
            BEGIN {
                if (how == "up" || how == "none") { print (v + 0 > bound + 0) ? "above" : (v + 0 < least + 0) ? "below" : "within"; exit }
                if (how == "both") { split(bound, b, "\\.\\."); print (v + 0 > b[2] + 0) ? "above" : (v + 0 < b[1] + 0) ? "under" : "within"; exit }
                print "said"
            }')
        case "$verdict" in
            above|under) echo "FAIL -smp $smp $name $value ($low to $high), bound $bound (recorded $median, $least to $most)"; out=1 ;;
            below) echo "ok   -smp $smp $name $value ($low to $high), below the least recorded ($least; bound $bound): record again if that is the point" ;;
            within) echo "ok   -smp $smp $name $value ($low to $high; bound $bound; recorded $median, $least to $most)" ;;
            *) echo "said -smp $smp $name $value ($low to $high; recorded $median, $least to $most)" ;;
        esac
    done < "$work/figures.$smp.1"
done
[ $out -eq 0 ] || exit 1
echo "ok   the kernel's passes, its lock's holds and the user cycles are within $expected"
