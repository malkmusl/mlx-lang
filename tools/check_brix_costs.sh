#!/usr/bin/env bash
# What one call of the memory and process calls costs a single-threaded
# program on brixOS, call by call (SMART-THREADS.md, step 5): (P) holds
# the kernel's mean hold over a whole workload, where a change of one
# call's cost is lost among the others, and (S) user mode only. Here
# projects/brix/tools/costs runs from the boot (impulse's oneshot service
# on the serial console, as tools/check_brix_passes.sh starts its
# workload) under -icount shift=0,sleep=off on single-threaded TCG at
# -smp 1, where the time-stamp counter the program reads counts the
# guest's instructions, and says for each of umask, memory_region, a
# one-page map, its first write (a fault), its unmap, a branch, a spawn
# and a spawn's run to its end (of a program that ends at once), with about 1, 150, 4,000 and 30,000
# regions, the least of 64 samples (no tick inside) and the median.
#
# tools/brix_costs.expected holds each figure's least as recorded and
# its bound, 1% above it (a run is the same run after run: the least
# moves only with the kernel, the compiler or QEMU). A least above its
# bound fails: a finding, or a change that says why and records again
# (a bound is not raised without its reason). With --record the file is
# written from this run.
#
#   tools/check_brix_costs.sh [--record] [compiler]
set -euo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
expected=tools/brix_costs.expected
record=0
compiler=
for argument in "$@"; do
    case "$argument" in
        --record) record=1 ;;
        -*) echo "check_brix_costs.sh: unknown option $argument" >&2; exit 2 ;;
        *) compiler=$argument ;;
    esac
done
compiler=${compiler:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip brixOS: no qemu-system-x86_64"
    exit 0
fi
if [[ $record -eq 0 && ! -f "$expected" ]]; then
    echo "check_brix_costs.sh: no $expected (run with --record)" >&2
    exit 2
fi
# A reader that stops early, its pipe read to the end (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }
work=$(mktemp -d)
qemu_pid=
cleanup() {
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -f "$work/serial.txt" ]] && cat -v "$work/serial.txt" | tail -n 30 >&2; exit 1; }

brix=--target=x86_64-brixos
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix projects/init/brixos.mlx -o "$work/impulse"
"$compiler" --quiet $brix projects/brix/tools/costs/main.mlx -o "$work/costs"
"$compiler" --quiet $brix projects/brix/tools/costs/end.mlx -o "$work/costs-end"
printf '%s\n' 'costs' 'echo @@ costs done' > "$work/costsrun"
printf '%s\n' "description = the cost of a call, call by call" "type = oneshot" \
    "exec = flux /system/programs/costsrun" "stdio = /devices/console" > "$work/costs.service"
"$work/brix-image" "$work/kernel" "$work/brix.img" "impulse=$work/impulse" "settings/init/services/costs.service=$work/costs.service" \
    "flux=$work/flux" "costs=$work/costs" "costs-end=$work/costs-end" "costsrun=$work/costsrun" > "$work/image.txt" 2>&1 || { cat "$work/image.txt" >&2; fail "brix-image"; }
echo "ok   the kernel, the cost tool and the image build"

: > "$work/serial.txt"
qemu-system-x86_64 -accel tcg,thread=single -icount shift=0,sleep=off -smp 1 -m 256M -cpu max \
    -nodefaults -vga none -display none -monitor none -no-reboot -seed 1 -rtc base=2026-01-01T00:00:00,clock=vm \
    -serial "file:$work/serial.txt" -kernel "$work/brix.img" < /dev/null > "$work/qemu.txt" 2>&1 &
qemu_pid=$!
tries=0
while ! grep -aq '^@@ costs done' "$work/serial.txt"; do
    kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
    (( tries++ < 12000 )) || fail "no \"@@ costs done\" in 1,200 s"
    sleep 0.1
done
kill "$qemu_pid" 2> /dev/null || true
wait "$qemu_pid" 2> /dev/null || true
qemu_pid=
tr -d '\r' < "$work/serial.txt" | sed 's/\x1b\[K//g' > "$work/serial.text"
found=$(grep -a -m 1 'brixOS: page fault\|crashed\|brixOS: the loaded set\|^cost .* failed\|^cost no room' "$work/serial.text" || true)
[[ -z $found ]] || fail "the cost tool did not run through: $found"
grep -aq '^cost done$' "$work/serial.text" || fail "the cost tool did not end"
# "NAME REGIONS LEAST MEDIAN" for each figure.
awk '$1 == "cost" && $3 == "regions" && $5 == "least" { sub(/:$/, "", $4); print $2, $4, $6, $8 }' "$work/serial.text" > "$work/figures"
(( $(wc -l < "$work/figures") == 32 )) || fail "not 32 figures (8 calls at 4 table sizes): $(wc -l < "$work/figures")"
qemu=$(qemu-system-x86_64 --version | to_end head -n 1 | sed 's/^QEMU emulator version \([^ ]*\).*/\1/')

if [[ $record -eq 1 ]]; then
    {
        echo "# tools/check_brix_costs.sh --record at $(git rev-parse --short HEAD)$(git diff --quiet HEAD -- projects std tools ':!tools/brix_costs.expected' || echo ' and the changes on it'): one run at -smp 1 under -icount shift=0,sleep=off on single-threaded TCG, the tool started with the boot."
        echo "# call, regions, the least of 64 samples (guest instructions), their median, and the bound the least is held to (1% above it)."
        echo "qemu $qemu -cpu max"
        awk '{ printf "%s %s %s %s %d\n", $1, $2, $3, $4, int($3 * 1.01 + 0.999) }' "$work/figures"
    } > "$expected"
    echo "ok   recorded $(wc -l < "$work/figures") figures in $expected"
    echo PASS
    exit 0
fi

recorded_qemu=$(awk '$1 == "qemu" { print $2 }' "$expected")
note=
[[ "$recorded_qemu" == "$qemu" ]] || note=" (recorded under QEMU ${recorded_qemu:-(none named)}, run under $qemu: -cpu max is another processor there, which may be why)"
out=0
while read -r name regions least median; do
    line=$(awk -v n="$name" -v r="$regions" '$1 == n && $2 == r' "$expected")
    [[ -n $line ]] || { echo "FAIL $name with $regions regions: not in $expected (record again)"; out=1; continue; }
    read -r _ _ was _ bound <<< "$line"
    if (( least > bound )); then
        echo "FAIL $name with $regions regions: least $least (median $median), above its bound $bound (recorded $was)$note"
        out=1
    fi
done < "$work/figures"
[[ $out -eq 0 ]] || exit 1
summary=$(awk '$2 == 1 { printf "%s%s %s", sep, $1, $3; sep = ", " }' "$work/figures")
echo "ok   each call's least at or below its bound, at 1, 150, 4,000 and 30,000 regions (with 1: $summary)"
echo PASS
