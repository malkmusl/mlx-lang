#!/usr/bin/env bash
# brixOS on many processors: QEMU (its multi-threaded TCG).
#
# First, short boots for what the count alone does not show:
# - four processors, the scheduler's cases (tools/smp-spin): a wait of
#   15 ms ends at its deadline while the first processor runs a program
#   (an idle processor's timer is set for it, however far it is: not found
#   at a timer tick after it); an event sent to busy programs by one that
#   stays busy is given on each one's own processor (the interrupt, and
#   the fault, which std.crash's report takes from the program's own
#   queue), and ends the wait of programs that wait; nproc says the
#   processors, also through the Linux layer (sched_getaffinity);
# - a firmware that lists processors as off (-smp 4,maxcpus=8) and a
#   system told to run two (/system/settings/processors): the four that
#   are off are said and not started, two run, nproc says 2 and nproc
#   --all 4, sysinfo the listed and those the firmware may bring on;
# - processors without CPUID's leaf 0xB (the trampoline takes the id from
#   leaf 1): all come up;
# - 128 processors on 176 MiB: as many are started as leave half of the
#   memory to the programs, said in the log, and the system runs.
#
# Then -smp 8, 16 and 65 (a processor beyond the first 64: the second
# word of the sets of processors). The kernel starts every processor the
# MADT lists, however many (smp.mlx: their trap stacks, blocks, TSSs, GDT
# entries and arenas made for the processors found, all started at once
# and counted as they reach long mode), and says "smp: N processors
# listed, N running"; each one comes into the kernel. Then N busy
# programs (a process each, made as a tree) run on all of them: sysinfo's
# processor times (system_info's words after its record) say every
# processor ran programs for most of the time, and the shell answers a
# pipeline while every processor is busy (the kernel lock taken by all of
# them, nobody left out for good). Then 2 N busy programs (up to 65
# processors): each gets its share (a processor whose time slice ends
# takes one that waits; the process table has room for them). Then N
# busy programs in the foreground, ended by Ctrl-C: they ran (the
# processors' times grew), the
# interrupt reaches each of them on its processor (a time slice ends
# without the kernel while nothing waits, but not while a running program
# has a signal to take), and the processors' times stop growing. The
# kernel's waits for its lock are said as sysinfo says them. No fault on
# the way, no processor that did not come up.
#
#   tools/check_brix_smp_many.sh [compiler] [counts...]   (8 16 65)
set -euo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
shift || true
counts=("$@")
(( ${#counts[@]} > 0 )) || counts=(8 16 65)
if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip: no qemu-system-x86_64"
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
fail() { echo "FAIL $1" >&2; [[ -f "$work/serial.txt" ]] && output | grep -av '^root@brix:[^#]*# .' | tail -n 40 >&2; exit 1; }

brix=--target=x86_64-brixos
mkdir -p "$work/bin"
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix projects/brix/tools/sysinfo/main.mlx -o "$work/sysinfo"
"$compiler" --quiet $brix tools/smp-spin/main.mlx -o "$work/smp-spin"
for program in ls wc echo seq cat nproc; do
    "$compiler" --quiet $brix "projects/coreutils/$program/main.mlx" -o "$work/bin/$program"
done
# (nproc as a Linux program: its count is the Linux layer's sched_getaffinity.)
"$compiler" --quiet projects/coreutils/nproc/main.mlx -o "$work/nproc-linux"
image=("flux=$work/flux" "sysinfo=$work/sysinfo" "smp-spin=$work/smp-spin" "nproc-linux=$work/nproc-linux" "$work/bin/")
"$work/brix-image" "$work/kernel" "$work/brix.img" "${image[@]}" > /dev/null
# (The same system told to run two processors.)
echo 2 > "$work/processors"
"$work/brix-image" "$work/kernel" "$work/brix-two.img" "${image[@]}" "settings/processors=$work/processors" > /dev/null
echo "ok   the kernel, the images and smp-spin build"

# QEMU with `image` and the machine's arguments (-smp, -m, -cpu).
boot() {
    local image=$1
    shift
    rm -f "$work/input"
    mkfifo "$work/input"
    : > "$work/serial.txt"
    qemu-system-x86_64 "$@" -accel tcg,thread=multi -display none -monitor none -no-reboot \
        -serial stdio -kernel "$image" < "$work/input" > "$work/serial.txt" 2>&1 &
    qemu_pid=$!
    exec 3> "$work/input"
    prompts=0
    sysinfos=0
}
stop() {
    exec 3>&-
    kill "$qemu_pid" 2> /dev/null || true
    wait "$qemu_pid" 2> /dev/null || true
    qemu_pid=
}
output() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
# Whether the serial line has a line like `pattern`. (The log is written
# to a file and that is searched: `grep -q` on a pipe ends at its first
# match, the writer then dies of SIGPIPE, and under pipefail the answer
# would be "no".)
seen() {
    output > "$work/log.txt"
    grep -aq -- "$1" "$work/log.txt"
}
# A line on the serial line (`want` of them), waited for up to `seconds`.
wait_for() {
    local want=${2:-1} seconds=${3:-60} tries=0
    while (( $(output | grep -ac -- "$1" || true) < want )); do
        (( tries++ < seconds * 10 )) || fail "no \"$1\" (x$want) on the serial line within $seconds s"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}
type_line() {
    prompts=$((prompts + 1))
    wait_for '^root@brix:[^#]*# $' "$prompts" "${2:-60}"
    printf '%s\r' "$1" >&3
}
# The last line like `pattern` on the serial line.
last_line() { output | grep -a -- "$1" | tail -n 1; }
# sysinfo, and its lines there (the `sysinfos`-th time), whole: the
# prompt after them has come (the processors' times are a long line with
# many of them).
sysinfos=0
sysinfo_now() {
    sysinfos=$((sysinfos + 1))
    type_line 'sysinfo' 120
    wait_for '^processor times:' "$sysinfos" 120
    wait_for '^root@brix:[^#]*# $' "$((prompts + 1))" 120
}
# The processors' times summed (ms), as the last sysinfo said them.
times_sum() {
    last_line '^processor times:' | tr ' ' '\n' | sed -n 's/^[0-9]*:\([0-9]*\)\.\([0-9]*\)$/\1\2/p' | awk '{ s += $1 } END { print s + 0 }'
}
# sysinfo twice, two seconds apart: how many processors' times grew by
# half a second or more between them (how many are busy), in `busy`.
busy=0
busy_now() {
    sysinfo_now
    sleep 2
    sysinfo_now
    busy=$(output | grep -a '^processor times:' | tail -n 2 | awk '{ for (i = 3; i <= NF; i += 2) { split($i, a, ":"); t[NR, a[1]] = a[2] + 0 }; n = (NF - 2) / 2 } END { g = 0; for (k = 0; k < n; k++) if (t[2, k] - t[1, k] >= 0.5) g++; print g }')
}
# Every processor of `n` came into the kernel, none was left.
came_up() {
    local n=$1 ran
    wait_for "^brixOS: smp: $n processors listed, $n running\$" 1 120
    wait_for '^brixOS: processor [0-9]* runs$' $((n - 1)) 120
    ran=$(output | grep -a '^brixOS: processor [0-9]* runs$' | sort -u | wc -l)
    (( ran == n - 1 )) || fail "$((n - 1)) processors besides the first do not each say they run ($ran do)"
    seen 'did not come up\|have not said\|memory for [0-9]* more' && fail "a processor did not come up"
    return 0
}
no_fault() {
    seen 'brixOS: page fault\|crashed\|kernel stopped\|every process waits\|brixOS: the audit of the threads found' && fail "a fault on the way (or the kernel's audit of its threads)"
    return 0
}

# ---- Four processors: the scheduler's cases ----
boot "$work/brix.img" -m 512M -smp 4 -cpu max
came_up 4
# A wait's deadline a time slice or more away, while the first processor
# runs a program and the waiting one's idles.
type_line 'smp-spin naps 100 15000 busy'
wait_for '^smp-spin: 100 waits of 15000 us beside a busy program on the first processor: ' 1 60
line=$(last_line '^smp-spin: 100 waits')
[[ $line =~ the\ median\ ([0-9]+)\ us ]] || fail "smp-spin does not say the waits' median: $line"
(( BASH_REMATCH[1] >= 15000 && BASH_REMATCH[1] < 18000 )) || fail "waits of 15 ms beside a busy first processor do not end at their deadline (20 ms: at its timer tick): $line"
echo "ok   4 processors: a wait of 15 ms ends at its deadline while the first processor runs a program (${line#*: })"
# An event to programs busy on their processors, from one that stays
# busy (no processor idles, nothing waits to run): the interrupt, then
# the fault (std.crash's report takes it: three reports).
type_line 'smp-spin 3 event 1'
wait_for '^smp-spin: event 1 to 3 busy programs: ' 1 60
line=$(last_line '^smp-spin: event 1 to 3 busy programs: ')
[[ $line == *'every one took it'* ]] || fail "an interrupt sent to busy programs on other processors is not given: $line"
no_fault
type_line 'smp-spin 3 event 8'
wait_for '^smp-spin: event 8 to 3 busy programs: ' 1 60
fault=$(last_line '^smp-spin: event 8 to 3 busy programs: ')
[[ $fault == *'every one took it'* ]] || fail "a fault event sent to busy programs with std.crash's report is not given: $fault"
(( $(output | grep -ac '^smp-spin: crashed: ') == 3 )) || fail "three programs sent a fault do not each write their report"
# And to programs that wait: the event ends the wait.
type_line 'smp-spin 3 event 8 waiting'
wait_for '^smp-spin: event 8 to 3 waiting programs: ' 1 60
waiting=$(last_line '^smp-spin: event 8 to 3 waiting programs: ')
[[ $waiting == *'every one took it'* ]] || fail "a fault event sent to waiting programs with std.crash's report does not end their wait: $waiting"
(( $(output | grep -ac '^smp-spin: crashed: ') == 6 )) || fail "three waiting programs sent a fault do not each write their report"
seen 'brixOS: page fault\|kernel stopped\|every process waits\|brixOS: the audit of the threads found' && fail "a fault on the way (or the kernel's audit of its threads)"
echo "ok   4 processors: an event is given to busy programs on their own processors (interrupt: ${line#*: }; fault: ${fault#*: }) and ends a wait (${waiting#*: })"
# The count, by brixOS's own call and by the Linux layer's.
type_line 'echo counts $(nproc) $(nproc --all) $(nproc-linux)'
wait_for '^counts 4 4 4$' 1 60
sysinfo_now
seen '^processors listed: 4; 0 more the firmware may bring on$' || fail "sysinfo does not say the processors listed"
stop
echo "ok   4 processors: nproc says 4, by system_info and by the Linux layer's sched_getaffinity"

# ---- Processors listed as off, and a system told to run two ----
boot "$work/brix-two.img" -m 512M -smp 4,maxcpus=8 -cpu max
wait_for '^brixOS: smp: 4 processors listed, 2 running$' 1 120
seen '^brixOS: smp: 4 more listed as off (not started; 4 of them the firmware may bring on later)$' || fail "the four processors the firmware lists as off are not said"
wait_for '^brixOS: processor 1 runs$' 1 120
type_line 'echo counts $(nproc) $(nproc --all) $(nproc-linux)'
wait_for '^counts 2 4 2$' 1 60
sysinfo_now
seen '^processors: 2$' || fail "sysinfo does not say 2 processors"
seen '^processors listed: 4; 4 more the firmware may bring on$' || fail "sysinfo does not say the processors listed and those that may come"
seen '^processor times: 0:[0-9.]* s 1:[0-9.]* s$' || fail "sysinfo does not say two processors' times"
(( $(output | grep -ac '^brixOS: processor [0-9]* runs$') == 1 )) || fail "more than one other processor came into the kernel"
seen 'did not come up\|have not said' && fail "a processor did not come up"
no_fault
stop
echo "ok   -smp 4,maxcpus=8 with /system/settings/processors 2: four listed as off and left, two of four run, nproc 2 and nproc --all 4"

# ---- Processors that say their id by CPUID's leaf 1 ----
boot "$work/brix.img" -m 512M -smp 4 -cpu max,cpuid-0xb=off
came_up 4
type_line 'echo counts $(nproc)'
wait_for '^counts 4$' 1 60
no_fault
stop
echo "ok   4 processors without CPUID leaf 0xB: each says its id by leaf 1 and comes up"

# ---- More processors than the memory holds ----
boot "$work/brix.img" -m 176M -smp 128 -cpu max
wait_for '^brixOS: smp: 128 processors listed, [0-9]* running$' 1 240
line=$(last_line '^brixOS: smp: memory for [0-9]* more processors only$')
[[ $line =~ memory\ for\ ([0-9]+)\ more ]] || fail "128 processors on 176 MiB: the log does not say how many memory holds"
held=${BASH_REMATCH[1]}
(( held >= 8 && held < 127 )) || fail "128 processors on 176 MiB: $held more started"
seen "^brixOS: smp: 128 processors listed, $((held + 1)) running\$" || fail "not the $held processors memory holds run"
wait_for '^brixOS: processor [0-9]* runs$' "$held" 240
type_line 'ls / | wc -l; seq 1 2000 | cat | wc -l; echo answered' 240
wait_for '^answered$' 1 240
seen '^2000$' || fail "the pipeline on a machine short of memory did not give 2000"
sysinfo_now
seen "^processors: $((held + 1))\$" || fail "sysinfo does not say $((held + 1)) processors"
line=$(last_line '^memory: ')
[[ $line =~ ^memory:\ ([0-9]+)\ MiB,\ ([0-9]+)\ free$ ]] || fail "sysinfo does not say the memory: $line"
(( BASH_REMATCH[2] >= 8 )) || fail "the processors' stacks and arenas left the programs less than 8 MiB: $line"
seen 'did not come up\|have not said\|no memory for the process table' && fail "a processor did not come up, or no process table"
no_fault
stop
echo "ok   128 processors on 176 MiB: $((held + 1)) run (\"memory for $held more processors only\"), the system answers, ${line#memory: }"

for n in "${counts[@]}"; do
    # (How long the busy programs run: longer than QEMU takes to make
    # them all, or the last ones find the first processors idle again and
    # the highest-numbered ones are never taken; 255 are made in some 45 s
    # on four host threads.)
    spin=$(( n > 128 ? 120 : n > 16 ? 20 : 10 ))
    began=$SECONDS
    # (512 MiB, a GiB past 128 processors: twice as many processes as
    # processors run below.)
    boot "$work/brix.img" -m $(( n > 128 ? 1024 : 512 ))M -smp "$n" -cpu max
    wait_for "^brixOS: smp: $n processors listed, $n running\$" 1 120
    booted=$((SECONDS - began))
    came_up "$n"
    echo "ok   $n processors: \"smp: $n processors listed, $n running\" after ${booted} s, each one in the kernel"

    # N busy programs, a pipeline while they run, then where they ran.
    type_line "smp-spin $n $spin &" 120
    sleep 3
    type_line 'ls / | wc -l; seq 1 2000 | cat | wc -l; echo answered' 120
    wait_for '^answered$' 1 120
    seen '^2000$' || fail "the pipeline under load did not give 2000"
    type_line 'wait; echo spun' 120
    wait_for '^spun$' 1 $((spin + 120))
    sysinfo_now
    seen "^processors: $n\$" || fail "sysinfo does not say $n processors"
    line=$(last_line '^processors that ran programs: ')
    [[ $line =~ ^processors\ that\ ran\ programs:\ ([0-9]+)\ of\ ([0-9]+)\;\ the\ least\ ([0-9]+)\.[0-9]{3}\ s,\ the\ most\ ([0-9]+)\.[0-9]{3}\ s$ ]] || fail "sysinfo does not say where the programs ran: $line"
    (( BASH_REMATCH[1] == n && BASH_REMATCH[2] == n )) || fail "not every processor ran programs: $line"
    (( BASH_REMATCH[3] * 2 >= spin )) || fail "a processor ran programs for less than half of the ${spin} s every one was busy: $line"
    last_line '^waits for the kernel: ' | sed "s/^/     ($n processors) /"
    echo "ok   $n processors: $n busy programs spread over all of them (${line#processors that ran programs: }), the shell answered meanwhile"

    # Twice as many busy programs as processors: each one's own processor
    # time (half of the time, where every processor whose slice ends takes
    # one that waits; a ninth and less for most where only the first
    # processor does). (Up to 65 processors: every slice's end takes the
    # kernel while a process waits, a hundred times a second on each
    # processor through its one lock, and with more processors than that
    # QEMU on a host of a few threads does not get through them.)
    if (( n <= 65 )); then
        type_line "smp-spin $((2 * n)) $spin shares" 120
        wait_for "^smp-spin: $((2 * n)) busy processes, the least processor time one had: " 1 $((2 * spin + 240))
        line=$(last_line "^smp-spin: $((2 * n)) busy processes")
        [[ $line =~ one\ had:\ ([0-9]+)\.([0-9])\ s$ ]] || fail "smp-spin does not say the least processor time: $line"
        (( BASH_REMATCH[1] * 10 + BASH_REMATCH[2] >= spin * 10 / 5 )) || fail "of $((2 * n)) busy programs on $n processors one had less than a fifth of the ${spin} s (half is its share): $line"
        seen 'smp-spin: no more processes' && fail "the process table has no room for $((2 * n)) processes on $n processors"
        echo "ok   $n processors: $((2 * n)) busy programs share them (${line#*, })"
    fi

    # N busy programs in the foreground that make no system call once
    # each has said it is there, Ctrl-C, and the times of two sysinfos
    # three seconds apart: they ran, and no busy program is left (each
    # one's signal was given on its own processor's tick). (Every one
    # there first: a process branched off while its maker has the
    # interrupt to take, and has not taken it yet, is not in the group's
    # interrupt and stays, which is the kernel's to mend, not what is
    # asked here. And none busy before: a timed program of the phases
    # above may be at its last turn still.)
    tries=0
    busy_now
    while (( busy > 0 )); do
        (( tries++ < 30 )) || fail "the processors do not come to rest after the timed programs ($busy busy)"
        busy_now
    done
    idle=$(times_sum)
    type_line "smp-spin $n 0 said" 120
    wait_for '^smp-spin: busy$' "$n" 300
    sleep 5
    printf '\003' >&3
    type_line 'echo interrupted' 120
    wait_for '^interrupted$' 1 120
    sleep 2
    sysinfo_now
    before=$(times_sum)
    (( before - idle >= n * 2500 )) || fail "$n busy programs did not run on $n processors before Ctrl-C (the processors' times grew by $((before - idle)) ms)"
    sleep 3
    sysinfo_now
    after=$(times_sum)
    (( after - before < 1500 )) || fail "busy programs ran on after Ctrl-C: the processors' times grew by $((after - before)) ms in 3 s"
    no_fault
    stop
    echo "ok   $n processors: Ctrl-C ends $n busy programs across them (the processors' times grew by $((before - idle)) ms while they ran, by $((after - before)) ms in the 3 s after)"
done
echo PASS
