#!/usr/bin/env bash
# brixOS on more than one processor: QEMU with -smp 4; the kernel finds
# them in ACPI's MADT and starts the other three through the local APIC
# (INIT, startup IPIs, the trampoline at layout.Ap.START); they come into
# the kernel (brix_ap), each with a trap stack, TSS and block of its own
# and its local APIC timer, and run processes beside the first one (the
# kernel itself on one processor at a time, by its lock): a pipeline's
# programs, background jobs, a shell restart while others run; sysinfo
# says how many processors ran programs, and that no flush was asked for
# and no address handed out a second time
# (programs with one thread: tools/check_brix_threads.sh has the others). (tools/check_brix_smp_many.sh:
# 8, 16 and 65 processors, each one busy, and the scheduler's cases.)
#
#   tools/check_brix_smp.sh [compiler]
set -euo pipefail
cd "$(dirname "$0")/.."
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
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
fail() { echo "FAIL $1" >&2; output | cat -v | tail -n 40 >&2 || true; exit 1; }
# The serial output with the line editor's redraws taken out.
output() { sed 's/\x1b\[K//g' "$work/serial.txt" 2> /dev/null | tr '\r' '\n'; }
mkdir -p "$work/bin"
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet --target=x86_64-brixos projects/shell/main.mlx -o "$work/flux"
for program in seq wc cat ls echo; do
    "$compiler" --quiet --target=x86_64-brixos "projects/coreutils/$program/main.mlx" -o "$work/bin/$program"
done
"$compiler" --quiet --target=x86_64-brixos projects/brix/tools/sysinfo/main.mlx -o "$work/sysinfo"
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "sysinfo=$work/sysinfo" "$work/bin/"
echo "ok   the kernel and the image (with the trampoline) build"
# Typed at through a FIFO, each line once the one before has answered
# (not after a fixed time: multi-threaded TCG on a busy host runs the
# lines at any speed, and a kernel that does more an entry takes longer).
mkfifo "$work/input"
: > "$work/serial.txt"
qemu-system-x86_64 -m 256M -smp 4 -cpu max -display none -monitor none -no-reboot -serial stdio \
    -kernel "$work/brix.img" < "$work/input" > "$work/serial.txt" 2>&1 &
qemu_pid=$!
exec 3> "$work/input"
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
prompts=0
# Types $1 and Enter at the next prompt.
type_line() {
    prompts=$((prompts + 1))
    wait_for '^root@brix:[^#]*# $' "$prompts" 300
    printf '%s\r' "$1" >&3
}
type_line 'seq 1 100000 | wc -l; echo done'
wait_for '^done$'
type_line 'ls / | wc -l; seq 1 50000 | cat | cat | wc -l; (seq 1 20000 | wc -l) & (seq 1 30000 | wc -l) & wait; echo waited'
wait_for '^waited$'
type_line 'sysinfo'
# (sysinfo's last line written: the prompt after it.)
wait_for '^root@brix:[^#]*# $' 4 120
exec 3>&-
kill "$qemu_pid" 2> /dev/null || true
wait "$qemu_pid" 2> /dev/null || true
qemu_pid=
output > "$work/serial.text"
mv "$work/serial.text" "$work/serial.txt"
grep -aq '^brixOS: smp: 4 processors listed, 4 running$' "$work/serial.txt" || fail "the other processors did not start"
for cpu in 1 2 3; do
    grep -aq "^brixOS: processor $cpu runs$" "$work/serial.txt" || fail "processor $cpu does not run the kernel"
done
for expected in '^100000$' '^done$' '^5$' '^50000$' '^20000$' '^30000$' '^waited$'; do
    grep -aq "$expected" "$work/serial.txt" || fail "no \"$expected\" on the serial line"
done
# (The kernel's report of one, not sysinfo's count of the page faults served.)
found=$(grep -a -m 1 'brixOS: page fault\|crashed\|every process waits\|brixOS: the audit of the threads found' "$work/serial.txt" || true)
[[ -z $found ]] || fail "a fault on the way (or the kernel's audit of its threads): $found"
echo "ok   4 processors run the kernel: pipelines and background jobs across them give the right answers"
# The waits for the kernel as sysinfo says them (system_info's words 8 to
# 13): the pipelines above made processors wait for it, and each wait has
# a holder.
grep -aq '^processors: 4$' "$work/serial.txt" || fail "sysinfo does not say 4 processors"
grep -aEq '^waits for the kernel: [0-9]+\.[0-9]{3} ms in all; the longest [0-9]+\.[0-9]{3} ms \(behind [^)]*\); in the last 10 to 20 s [0-9]+\.[0-9]{3} ms \(behind [^)]*\)$' "$work/serial.txt" || fail "sysinfo does not say the waits for the kernel and their holders"
grep -aEq "^idle processors' waits for the kernel: [0-9]+\.[0-9]{3} ms\$" "$work/serial.txt" || fail "sysinfo does not say the idle processors' waits"
echo "ok   sysinfo says how long processors waited for the kernel, and behind what"
# Where the programs ran (system_info's words after the record's): every
# processor's time, two of them at least ran some (the pipelines above).
grep -aEq '^processors that ran programs: [2-4] of 4; the least [0-9]+\.[0-9]{3} s, the most [0-9]+\.[0-9]{3} s$' "$work/serial.txt" || fail "sysinfo does not say where the programs ran"
grep -aEq '^processor times: 0:[0-9.]+ s 1:[0-9.]+ s 2:[0-9.]+ s 3:[0-9.]+ s$' "$work/serial.txt" || fail "sysinfo does not say each processor's time"
echo "ok   sysinfo says each processor's time running programs"
# Programs with one thread ask no processor to drop its translations
# (SMART-THREADS.md, step 7: a change of a space waits for the other
# processors only where threads of its process run on them): no flush
# interrupt, no change that asked for one, none waiting.
grep -aq '^flushes of spaces on several processors: 0 interrupts, 0 changes, 0 waiting$' "$work/serial.txt" || fail "programs with one thread caused a flush (or sysinfo does not say the flushes)"
echo "ok   no flush was asked for: every program here has one thread"
# ... and none of them gets an address a second time (step 13: only a
# process that has had a second thread does; tools/check_brix_places.sh).
grep -aq '^mappings placed at addresses given back: 0$' "$work/serial.txt" || fail "a program with one thread was placed at an address given back (or sysinfo does not say the count)"
echo "ok   no mapping was placed at an address given back: every program here has one thread"
echo PASS
