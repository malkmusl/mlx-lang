#!/usr/bin/env bash
# The kernel's region table and memory objects under one process's
# stress (SMART-THREADS.md, step 5): projects/brix/tools/regions in
# brixOS (512 MiB, 4 processors) fills the machine's memory and empties
# it, maps 20,000 regions of one to eight pages and cuts them at random
# (whole, the first page, the last, a middle page: a split), each live one
# as memory_region says and a page of some as written; maps one-page
# regions until the table is full (32,768 a process, less the few it had:
# the map's answer then is no_memory) and takes them out in one unmap;
# fills it again with exact-address regions at every other page, takes
# its last 100 out and maps 100 into gaps spread over its middle (every
# leaf full, the directory full: the room at the end), then its first 100
# and 100 more (the room at the start), each made and the table full
# again, every region as memory_region says and the gaps' pages kept;
# maps at an exact address inside one mapping (it stays one region); and
# holds 40 memory objects at once (one of 16 MiB, one of 600 pages), each
# written and read back through a second mapping, and still mapped after
# its handle closed; maps 64 TiB twice (from 16 TiB on: the second would
# run into the start stack, at 128 TiB) and 2^64 - 1 bytes: no_memory.
#
#   tools/check_brix_regions.sh [compiler]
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
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet --target=x86_64-brixos projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet --target=x86_64-brixos projects/brix/tools/regions/main.mlx -o "$work/regions"
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "regions=$work/regions"
echo "ok   the kernel, the region stress and the image build"
# Typed at through a FIFO once the prompt is there (not after a fixed
# time: TCG on a busy host runs at any speed).
mkfifo "$work/input"
: > "$work/serial.txt"
qemu-system-x86_64 -m 512M -smp 4 -cpu max -display none -monitor none -no-reboot -serial stdio \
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
wait_for '^root@brix:[^#]*# $' 1 300
printf '%s\r' 'regions; echo "ended $?"' >&3
wait_for '^ended [0-9]*$' 1 900
exec 3>&-
kill "$qemu_pid" 2> /dev/null || true
wait "$qemu_pid" 2> /dev/null || true
qemu_pid=
output > "$work/serial.text"
mv "$work/serial.text" "$work/serial.txt"
found=$(grep -a -m 1 'brixOS: page fault\|crashed\|every process waits\|brixOS: the audit of the threads found' "$work/serial.txt" || true)
[[ -z $found ]] || fail "a fault on the way (or the kernel's audit of its threads): $found"
grep -aEq '^failed: ' "$work/serial.txt" && fail "the stress found something wrong: $(grep -a -m 1 '^failed: ' "$work/serial.txt")"
grep -aq '^regions: 0 failures$' "$work/serial.txt" || fail "the stress did not end with no failures"
grep -aq '^ended 0$' "$work/serial.txt" || fail "the stress did not exit 0"
# (What each part says it did.)
said() { grep -a -m 1 "^$1: " "$work/serial.txt" | sed "s/^$1: //"; }
filled=$(said 'filled (MiB)')
(( ${filled:-0} >= 300 )) || fail "the memory filled is ${filled:-none} MiB, not most of 512"
echo "ok   the machine's memory filled ($filled MiB) and emptied: free again as before (free after: $(said 'free after (MiB)') MiB)"
[[ $(said maps) == 20000 ]] || fail "not 20,000 maps: $(said maps)"
splits=$(said 'middle pages unmapped (splits)')
fronts=$(said 'first pages unmapped')
backs=$(said 'last pages unmapped')
wholes=$(said 'whole unmaps')
(( ${splits:-0} > 0 && ${fronts:-0} > 0 && ${backs:-0} > 0 && ${wholes:-0} > 0 )) || fail "not every kind of cut was made"
grep -aEq '^mapped: [0-9]+ regions, 0 wrong$' "$work/serial.txt" || fail "regions wrong after the first maps"
grep -aEq '^cut at random: [0-9]+ regions, 0 wrong$' "$work/serial.txt" || fail "regions wrong after the cuts"
echo "ok   20,000 regions mapped and cut at random ($wholes whole, $fronts first and $backs last pages, $splits splits): every live one as memory_region says, its written page kept; $(grep -a -m 1 '^cut at random: ' "$work/serial.txt" | sed 's/^cut at random: //; s/ regions.*//') live at the end"
full=$(said 'one-page regions mapped until the table was full')
(( ${full:-0} >= 32700 && ${full:-0} <= 32768 )) || fail "the table was full at $full regions, not at 32,768 less the process's few"
[[ $(said "the map's answer then (no_memory 8)") == 8 ]] || fail "the map at the limit did not answer no_memory"
[[ $(said 'a map after (room again)') == 1 ]] || fail "no room after the regions were taken out"
echo "ok   the table full at $full one-page regions (32,768 a process, less its own): the next map answers no_memory; one unmap takes them all out, and a map has room again"
exact=$(said 'exact-address regions at every other page until the table was full')
(( ${exact:-0} >= 32700 && ${exact:-0} <= 32768 )) || fail "the table was full at $exact exact-address regions, not at 32,768 less the process's few"
[[ $(said 'maps into middle gaps, the room at the end, made') == 100 && $(said 'maps into middle gaps, the room at the start, made') == 100 ]] || fail "a map into the middle of a full table's leaves was refused below 32,768 regions"
[[ $(said 'the table full again after each (1: yes)') == 1 && $(said 'regions after, wrong') == 0 ]] || fail "the table after the maps into its middle is not as mapped"
echo "ok   the table full at $exact exact-address regions, its last 100 out: 100 maps into gaps over its middle made; its first 100 out: 100 more made; full again after each, every region as memory_region says"
[[ $(said 'the mapping one region still') == 1 && $(said 'its pages there new (zero), the others kept') == 1 ]] || fail "an exact-address map inside one mapping cut it"
echo "ok   an exact-address map inside one mapping: the mapping stays one region, its pages there new"
[[ $(said 'memory objects at once') == 40 && $(said 'read back through a second mapping') == 40 && $(said 'still mapped after their handles closed') == 40 ]] || fail "not 40 memory objects at once, each read back"
echo "ok   40 memory objects at once ($(said 'their pages') pages, one of 16 MiB): each read back through a second mapping, and still mapped after its handle closed"
[[ $(said 'a map of 64 TiB') == 1 && $(said 'a second map of 64 TiB (no_memory 8)') == 8 && $(said 'a map of 2^64 - 1 bytes (no_memory 8)') == 8 ]] || fail "the maps below the start stack are not bound"
echo "ok   the mappings end below the start stack: a map of 64 TiB fits, a second answers no_memory, and so does one of 2^64 - 1 bytes"
echo PASS
