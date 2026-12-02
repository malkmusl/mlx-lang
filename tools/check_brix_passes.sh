#!/usr/bin/env bash
# (P), the passes (docs/internals/threads/SMART-THREADS.md, 4.0): what
# the kernel's own work costs, counted by the kernel itself
# (projects/brix/kernel/counters.mlx; system_info's counters, as sysinfo
# says them), while check_brix.sh's system (its kernel, flux, every
# coreutils program and its tools, and sysinfo) runs a fixed workload:
# every coreutils program (tools/brix_programs.sh), brixOS's own calls,
# events, objects and kinds, the signals, two computations at once. Under
# -icount shift=0 on single-threaded TCG the time-stamp counter the
# kernel reads counts the guest's instructions (one a nanosecond), so a
# figure says how much was done, not how long the host took. At -smp 1
# and at -smp 4 (with one processor the pass that looks for work for an
# idle processor and the quiet-tick pass never run). The workload starts
# after the prompt and the typed command, and ends before the output is
# printed: nothing in it waits for the host. What is left of the host's
# time: when the line is typed, and where every processor idles (a
# program's timed wait), QEMU moving the guest's clock on by the host's
# time; where later ticks fall then differs by a little. At -smp 1 that
# is a few calls of 814,000 and, for the user cycles of `floats`, a few
# hundred now and then (950310247 in 19 runs of 23, 950310289 in one,
# 950310531 in three, two of them in five runs on a host whose load was
# 10);
# at -smp 4, where the counter is one clock for all four processors
# (each one's user time takes in what the others ran meanwhile), more.
# The recorded spread takes it in.
#
# The figures of a run, the counters' differences over the workload
# (sysinfo before and after it):
#   <kind>_entries   entries of the process table a pass looked at, for
#                    each kind of pass (scan, runnable: runnableBeyond,
#                    deadline: nearestDeadline, tell: anyToTell, quiet:
#                    noteQuiet): bounded, not above;
#   call_cycles      cycles the kernel lock was held a system call,
#   fault_cycles     and a program's fault: bounded, not above;
#   tick_takes       other processors' time slices that ended taking the
#                    kernel (0 while nothing waits to run; the workload
#                    has moments where something waits: 0 or 1 at -smp 4
#                    in the runs so far): bounded;
#   interrupt_cycles cycles a hold for an interrupt (ticks come by the
#                    clock, not by the work): said, not bounded;
#   user_cycles      the cycles in user mode from sysinfo before one
#                    `floats` (a fixed computation over many time slices)
#                    to sysinfo after it: at -smp 1 the base of (S),
#                    tools/check_single_thread_speed.sh; bounded both ways;
# and, said with them, how many calls, faults, interrupts, passes and
# quiet ticks there were.
#
# tools/brix_passes.expected holds, for each figure and processor count,
# the median of the runs that recorded it, the least and the most, and
# the bound a run is held to: the median and twice the spread (the most
# less the least: five runs see less of it than many, and at -smp 4 a
# scan's entries went from 19.88 to 20.62 over twenty runs, five of them
# from 19.88 to 20.33) and a margin of 1% of the median (rounded up, and
# one in the last place at least: a rare count, 0 in five runs and 1 in
# a sixth, is within) above; for user_cycles, twice the spread and 0.2%
# of the median on both sides; 0 for what cannot happen at one processor
# (runnable_entries, quiet_entries and tick_takes at -smp 1). With
# --record this script runs five times at each count (--runs N) and
# writes the file; without, once at each, and it fails when a bounded
# figure is out of its bound. A figure that is lower than the least
# recorded is said (record again when that is the change's point).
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
runs=${runs:-$(( record ? 5 : 1 ))}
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
    exec 3>&- 2> /dev/null || true
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -f "$work/serial.txt" ]] && cat -v "$work/serial.txt" | tail -n 30 >&2; exit 1; }

# check_brix.sh's system, and sysinfo.
brix=--target=x86_64-brixos
mkdir -p "$work/bin" "$work/linux-tools/bin"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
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
cat > "$work/passes" <<'END'
cd /temporary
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
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "snapshot=$work/snapshot" "brixfs=$work/brixfs" "floats=$work/floats" "signals=$work/signals" "native=$work/native" "events=$work/events" "objects=$work/objects" "kinds=$work/kinds" "sysinfo=$work/sysinfo" "passes=$work/passes" "linux-cat=$work/linux-tools/bin/cat" "linux-ls=$work/linux-tools/bin/ls" "every-program=tools/brix_programs.sh" "$work/bin/"
echo "ok   the kernel and check_brix.sh's system with sysinfo and the workload build"
head -c 4194304 /dev/zero > "$work/disk.img"
printf 'brix disk' | dd of="$work/disk.img" conv=notrunc status=none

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

# One run at $1 processors: the workload's figures into $2, a line each
# ("name value").
run() {
    local smp=$1 into=$2
    rm -f "$work/input"
    mkfifo "$work/input"
    : > "$work/serial.txt"
    qemu-system-x86_64 -accel tcg,thread=single -icount shift=0 -smp "$smp" -m 256M -display none -monitor none -no-reboot -cpu max \
        -serial stdio -kernel "$work/brix.img" -drive "file=$work/disk.img,format=raw,if=virtio" < "$work/input" > "$work/serial.txt" 2>&1 &
    qemu_pid=$!
    exec 3> "$work/input"
    wait_for '^root@brix:[^#]*# $'
    printf 'flux /system/programs/passes\r' >&3
    wait_for '^@@ passes done$' 1200
    exec 3>&-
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

# The figures that are bounded, and how: "up" not above the median, twice
# the spread and 1% of the median; "both" within twice the spread and
# 0.2% of the median on either side; "none" 0 (what cannot happen at one processor:
# the passes for the other processors, their slice ends). The others are
# said.
bounded() {
    case "$1 $2" in
        "1 runnable_entries"|"1 quiet_entries"|"1 tick_takes") echo none ;;
        *" call_cycles"|*" fault_cycles"|*_entries|*" tick_takes") echo up ;;
        *" user_cycles") echo both ;;
        *) echo said ;;
    esac
}

for smp in 1 4; do
    for (( k = 1; k <= runs; k++ )); do
        started=$(date +%s)
        run "$smp" "$work/figures.$smp.$k"
        echo "ok   -smp $smp, run $k ($(( $(date +%s) - started )) s): $(tr '\n' ' ' < "$work/figures.$smp.$k")"
    done
done

if [ $record -eq 1 ]; then
    {
        echo "# (P), tools/check_brix_passes.sh --record at $(git rev-parse --short HEAD)$(git diff --quiet HEAD -- projects std tools || echo ' and the changes on it'): $runs runs at each processor count under -icount shift=0 on single-threaded TCG."
        echo "# processors, figure, the runs' median, least and most, and the bound (up: not above it; none: 0, what cannot happen at one processor; both: the two ends; said: no bound)."
        for smp in 1 4; do
            names=$(awk '{ print $1 }' "$work/figures.$smp.1")
            for name in $names; do
                values=$(for (( k = 1; k <= runs; k++ )); do awk -v n="$name" '$1 == n { print $2 }' "$work/figures.$smp.$k"; done | sort -g)
                how=$(bounded "$smp" "$name")
                echo "$values" | awk -v smp="$smp" -v name="$name" -v how="$how" '
                    { v[NR] = $1 }
                    END {
                        median = (NR % 2 == 1) ? v[(NR + 1) / 2] : (v[NR / 2] + v[NR / 2 + 1]) / 2
                        least = v[1]; most = v[NR]; spread = most - least
                        decimals = (index(v[1], ".") > 0) ? 2 : 0
                        if (how == "up") {
                            # (1% of the median, rounded up, and one in
                            # the last place at least: a count that is
                            # rare, 0 in five runs and 1 in the sixth,
                            # is not out of its bound.)
                            margin = median / 100
                            if (decimals == 0 && margin != int(margin)) margin = int(margin) + 1
                            if (margin < (decimals == 0 ? 1 : 0.01)) margin = (decimals == 0 ? 1 : 0.01)
                            bound = sprintf("%." decimals "f", median + 2 * spread + margin)
                        } else if (how == "none") {
                            bound = sprintf("%." decimals "f", 0)
                        } else if (how == "both") {
                            margin = int(median / 500) + 1
                            bound = sprintf("%d..%d", median - 2 * spread - margin, median + 2 * spread + margin)
                        } else bound = "-"
                        printf "%s %s %s %s %s %s %s\n", smp, name, sprintf("%." decimals "f", median), least, most, how, bound
                    }'
            done
        done
    } > "$expected"
    echo "recorded $expected"
    cat "$expected"
    exit 0
fi

# Held against the file.
out=0
for smp in 1 4; do
    while read -r name value; do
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
            above|under) echo "FAIL -smp $smp $name $value, bound $bound (recorded $median, $least to $most)"; out=1 ;;
            below) echo "ok   -smp $smp $name $value, below the least recorded ($least; bound $bound): record again if that is the point" ;;
            within) echo "ok   -smp $smp $name $value (bound $bound; recorded $median, $least to $most)" ;;
            *) echo "said -smp $smp $name $value (recorded $median, $least to $most)" ;;
        esac
    done < "$work/figures.$smp.1"
done
[ $out -eq 0 ] || exit 1
echo "ok   the kernel's passes, its lock's holds and the user cycles are within $expected"
