#!/usr/bin/env bash
# Where brixOS places a process's mappings
# (docs/internals/threads/SMART-THREADS.md, step 13): a process with one
# thread gets every address once in its life, and a process that has had
# a second thread gets the addresses of a mapping again once all of it
# is unmapped and no processor can still hold a translation of it. QEMU
# boots with 1, 4, 16 and 64 processors (multi-threaded TCG), and
# placetest (projects/brix/tools/placetest: raw calls only) runs at each,
# twice:
#
#   - "placetest single", a process that makes no thread: 300 mappings,
#     each a page above the one before whatever was unmapped, a
#     terabyte mapped and unmapped 111 times and then no_memory (the 112
#     TiB of placed addresses, used once); after it the kernel has
#     placed no mapping at an address given back (sysinfo's line says 0:
#     the shell and the tools before it have one thread each);
#   - "placetest", with threads that keep the other processors on its
#     space: a mapping mapped again where it was, its pages zero; the
#     hole below a stack (std's) and a page reserved in one (mlxlibc's)
#     kept while any of their mapping is left, the reservation also
#     alone, and replaced only by a map at its exact address; a map of
#     the program's own inside a range given back; a memory object
#     mapped over and over; a thread that keeps its processor and never
#     reads a page's bytes where an object was placed after it; stacks
#     unmapped by their threads' ends; 200 TiB mapped and unmapped in
#     all by several threads at once; the addresses used up to the
#     start stack and a mapping that still finds its place; children
#     that start a thread, place mappings and end with ranges given
#     back, after which the machine's free memory is what it was.
#
# What is checked is results and counts, never times: every line of the
# tool, the kernel's count of mappings placed at addresses given back (0
# after the single-threaded run, above 0 after the other), no change of
# a space left waiting, and no line of the kernel about a fault of its
# own or of its audit of the threads.
#
#   tools/check_brix_places.sh [compiler] [PROCESSORS...]
#
# PROCESSORS: the counts to boot with (1 4 16 64 without any).
# BRIX_PLACES_SCALE is the share of placetest's loops that runs, in
# percent (100 without it: 200 TiB).
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }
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
cleanup() {
    exec 3>&- 2> /dev/null || true
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; output | cat -v | tail -n 60 >&2 || true; exit 1; }
# The serial output with the line editor's redraws taken out.
output() { sed 's/\x1b\[K//g' "$work/serial.txt" 2> /dev/null | tr '\r' '\n'; }
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet --target=x86_64-brixos projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet --target=x86_64-brixos projects/brix/tools/placetest/main.mlx -o "$work/placetest"
"$compiler" --quiet --target=x86_64-brixos projects/brix/tools/sysinfo/main.mlx -o "$work/sysinfo"
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "placetest=$work/placetest" "sysinfo=$work/sysinfo"
echo "ok   the kernel, placetest and the image build"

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

scale=${BRIX_PLACES_SCALE:-100}
for n in "${counts[@]}"; do
    # (Longer where QEMU's processors outnumber the host's by far.)
    limit=$(( n <= 4 ? 900 : 1800 ))
    mkfifo "$work/input"
    : > "$work/serial.txt"
    qemu-system-x86_64 -m $(( n > 16 ? 1024 : 512 ))M -smp "$n" -cpu max -accel tcg,thread=multi -display none -monitor none -no-reboot -serial stdio \
        -kernel "$work/brix.img" < "$work/input" > "$work/serial.txt" 2>&1 &
    qemu_pid=$!
    exec 3> "$work/input"
    wait_for '^root@brix:[^#]*# $' 1 600
    printf 'placetest single\r' >&3
    wait_for '^placetest: [0-9]* failures$' 1 "$limit"
    wait_for '^root@brix:[^#]*# $' 2 120
    printf 'sysinfo\r' >&3
    wait_for '^mappings placed at addresses given back: ' 1 120
    wait_for '^root@brix:[^#]*# $' 3 120
    printf 'placetest %s\r' "$scale" >&3
    wait_for '^placetest: [0-9]* failures$' 2 "$limit"
    wait_for '^root@brix:[^#]*# $' 4 120
    printf 'sysinfo\r' >&3
    wait_for '^mappings placed at addresses given back: ' 2 120
    wait_for '^root@brix:[^#]*# $' 5 120
    exec 3>&-
    kill "$qemu_pid" 2> /dev/null || true
    wait "$qemu_pid" 2> /dev/null || true
    qemu_pid=
    rm -f "$work/input"
    output > "$work/serial.text"
    mv "$work/serial.text" "$work/serial.txt"
    (( n == 1 )) || grep -aq "^brixOS: smp: $n processors listed, $n running\$" "$work/serial.txt" || fail "-smp $n: the other processors did not start"
    # (With the lines of the failed cases and what the tool counted.)
    ! grep -a '^FAIL ' "$work/serial.txt" > /dev/null || fail "-smp $n: placetest says a case failed: $(grep -aE '^FAIL |^[a-zA-Z][^:]*: [0-9]+$' "$work/serial.txt" | grep -av '^placetest' | tr '\n' ';')"
    (( $(grep -ac '^placetest: 0 failures$' "$work/serial.txt") == 2 )) || fail "-smp $n: placetest did not end with 0 failures both times"
    # The run with one thread, then the run with threads.
    sed -n '/^placetest single$/,/^placetest: [0-9]* failures$/p' "$work/serial.txt" > "$work/single.txt"
    sed '1,/^placetest: [0-9]* failures$/d' "$work/serial.txt" | sed -n '/^placetest$/,/^placetest: [0-9]* failures$/p' > "$work/threaded.txt"
    (( $(grep -ac '^ok   ' "$work/single.txt") == 3 )) || fail "-smp $n: placetest single has 3 lines to say, and said $(grep -ac '^ok   ' "$work/single.txt")"
    grep -aq '^terabytes mapped and unmapped until no_memory: 111$' "$work/single.txt" || fail "-smp $n: a process with one thread did not use its 112 TiB of placed addresses up"
    (( $(grep -ac '^ok   ' "$work/threaded.txt") == 27 )) || fail "-smp $n: placetest has 27 lines to say, and said $(grep -ac '^ok   ' "$work/threaded.txt")"
    if (( scale >= 100 )); then
        mapped=$(sed -n 's/^TiB mapped and unmapped: //p' "$work/threaded.txt")
        (( mapped >= 200 )) || fail "-smp $n: $mapped TiB were mapped and unmapped, not 200"
    fi
    # The kernel's count: none after the process with one thread, some
    # after the one with threads.
    first=$(grep -a '^mappings placed at addresses given back: ' "$work/serial.txt" | to_end head -n 1)
    last=$(grep -a '^mappings placed at addresses given back: ' "$work/serial.txt" | tail -n 1)
    [[ "$first" == "mappings placed at addresses given back: 0" ]] || fail "-smp $n: a mapping was placed at an address given back before any process had a second thread ($first)"
    [[ "$last" != "mappings placed at addresses given back: 0" ]] || fail "-smp $n: no mapping was placed at an address given back in a process with threads"
    ! grep -aE 'the kernel stopped|the audit of the threads found|every process waits for another|the first process ended' "$work/serial.txt" > /dev/null || fail "-smp $n: the kernel said something went wrong"
    flushes=$(grep -a '^flushes of spaces on several processors: ' "$work/serial.txt" | tail -n 1)
    [[ "$flushes" == *", 0 waiting" ]] || fail "-smp $n: changes of a space still wait for an answer ($flushes)"
    if (( n == 1 )); then
        [[ "$flushes" == "flushes of spaces on several processors: 0 interrupts, 0 changes, 0 waiting" ]] || fail "-smp 1: a flush was asked for with one processor ($flushes)"
    else
        [[ "$flushes" != *": 0 interrupts,"* ]] || fail "-smp $n: no flush interrupt was taken ($flushes)"
    fi
    echo "ok   -smp $n: placetest single and placetest at $scale% (${last#mappings placed at addresses given back: } mappings placed at addresses given back; ${flushes#flushes of spaces on several processors: })"
    # (What the tool counted on the way: said, not held.)
    grep -ahE '^[a-zA-Z][^:]*: [0-9]+$' "$work/single.txt" "$work/threaded.txt" | grep -av '^placetest' | sed 's/^/       /'
done
echo "PASS"
