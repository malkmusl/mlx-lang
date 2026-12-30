#!/usr/bin/env bash
# std.leaks for C and C++ (mlxlibc): tests/support/leaks_cpp_program.cpp,
# built with mlx-cc, takes memory through malloc, new, an allocator of its
# own above malloc and mmap, frees some, and says what two parts of its
# memory are for. With MLX_LEAK_CHECK=1 its memory file names each place by
# the functions that asked (the mapping too), has the purposes, and nothing
# of what was freed; `mlx-codemap memory` shows the C++ names as written,
# adds the parts up against what is in memory, and compares two moments.
# Without the variable nothing is watched or written, and with it a program
# that only runs has its file written as it goes. Then the reader on a
# file as a large program writes it: functions by reference with name
# lines, and what was left out.
#
#   tools/check_leaks_cpp.sh    (after ./mlx build mlx-cc libc mlx-codemap)
set -euo pipefail
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
cc=mlx-out/bin/mlx-cc
codemap=mlx-out/bin/mlx-codemap
for tool in "$cc" "$codemap"; do
    [[ -x "$tool" ]] || { echo "check_leaks_cpp.sh: $tool is missing (./mlx build mlx-cc libc mlx-codemap)"; exit 1; }
done
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export XDG_RUNTIME_DIR=$work/run
mkdir -p "$XDG_RUNTIME_DIR"
failures=0
fail() {
    echo "FAIL $1"
    failures=$((failures + 1))
}
expect() {
    local file=$1 text=$2 what=$3
    if grep -qF -- "$text" "$file"; then echo "ok   $what"; else fail "$what: no '$text' in"; sed 's/^/     /' "$file" | to_end head -30; fi
}
tab=$'\t'

"$cc" -o "$work/program" tests/support/leaks_cpp_program.cpp

status=0
XDG_STATE_HOME=$work/quiet "$work/program" > "$work/quiet.out" 2>&1 || status=$?
if [[ $status -eq 13 && ! -e "$work/quiet" ]] && grep -q "^watched 0, file none$" "$work/quiet.out"; then
    echo "ok   without MLX_LEAK_CHECK nothing is watched or written"
else
    fail "without MLX_LEAK_CHECK: exit $status, said: $(head -c 200 "$work/quiet.out")"
fi

status=0
XDG_STATE_HOME=$work/first MLX_LEAK_CHECK=1 "$work/program" > "$work/first.out" 2>&1 || status=$?
first=$(ls "$work"/first/mlx/live/program/*.memory 2>/dev/null | to_end head -1)
if [[ $status -eq 13 && -n "$first" ]] && grep -q "^watched 1, file $first$" "$work/first.out"; then
    echo "ok   MLX_LEAK_CHECK=1: the program is watched and knows its memory file"
else
    fail "MLX_LEAK_CHECK=1: exit $status, said: $(head -c 300 "$work/first.out")"
    first=/dev/null
fi
expect "$first" "${tab}3024${tab}3072${tab}0${tab}0${tab}_Z14leakWithMallocv${tab}main${tab}" "malloc: the place is the function that asked"
expect "$first" "${tab}5${tab}1120${tab}1280${tab}5${tab}0${tab}_Znwm${tab}_Z11leakWithNewv${tab}main${tab}" "new: five blocks of one place, all since the mark"
expect "$first" "${tab}_ZN3own12fastAllocateEm${tab}_ZN3own14allocateBufferEmm${tab}" "an allocator of the program's own: its callers follow it"
expect "$first" "${tab}2097152${tab}1${tab}_Z8mapPagesm${tab}main${tab}" "mmap: the half that stayed, by the function that asked"
expect "$first" "purpose${tab}1${tab}2500000${tab}4000000${tab}2${tab}frames of a film" "a purpose with pages of its own, noted twice: the last numbers"
expect "$first" "purpose${tab}0${tab}300000${tab}800000${tab}1${tab}live objects of a collector" "a purpose inside memory counted already"
if grep -q "comeAndGo" "$first"; then fail "what was freed has a place"; else echo "ok   what was freed has no place"; fi
if grep "^map" "$first" | to_end grep -qE "${tab}[0-9]+$"; then echo "ok   the system's mappings with what of each is in memory"; else fail "no resident size on the map lines"; fi

XDG_STATE_HOME=$work/first "$codemap" memory program > "$work/memory.txt" 2>&1 || true
expect "$work/memory.txt" "3072 B in 1 block leakWithMalloc()" "mlx-codemap memory: a C++ name as it is written"
expect "$work/memory.txt" "1280 B in 5 blocks leakWithNew() (5 since the mark)" "mlx-codemap memory: operator new is passed over, its caller named"
expect "$work/memory.txt" "in 1 block own::fastAllocate(unsigned long)" "mlx-codemap memory: the program's own allocator"
expect "$work/memory.txt" "2048 KiB in 1 mapping mapPages(unsigned long)" "mlx-codemap memory: the mapping as a place"
expect "$work/memory.txt" "KiB frames of a film (pages of its own)" "mlx-codemap memory: the purposes"
expect "$work/memory.txt" "live objects of a collector (counted above)" "mlx-codemap memory: a purpose that is a view"
expect "$work/memory.txt" "of what is no file's: blocks " "mlx-codemap memory: the parts against what is in memory"
expect "$work/memory.txt" ": the C library and its loader" "mlx-codemap memory: the areas"

# A later moment of the same program: four blocks more from one place.
XDG_STATE_HOME=$work/second MLX_LEAK_CHECK=1 "$work/program" more > /dev/null 2>&1 || true
second=$(ls "$work"/second/mlx/live/program/*.memory 2>/dev/null | to_end head -1)
"$codemap" memory "${second:-/dev/null}" since "$first" > "$work/since.txt" 2>&1 || true
expect "$work/since.txt" "+1024 B in 9 blocks leakWithNew()" "mlx-codemap memory FILE since FILE: the place that grew, by how much"
if grep -q "+.*leakWithMalloc" "$work/since.txt"; then fail "a place that did not grow is said to"; else echo "ok   a place that did not grow is not said"; fi

# A program that only runs: its file is there before it ends or asks.
XDG_STATE_HOME=$work/stay MLX_LEAK_CHECK=1 "$work/program" stay > /dev/null 2>&1 &
stays=$!
sleep 2
if ls "$work"/stay/mlx/live/program/*.memory > /dev/null 2>&1 && kill -0 "$stays" 2> /dev/null; then
    echo "ok   a C++ program's memory is written while it runs, from its main thread"
else
    fail "no memory file two seconds into a program that runs three"
fi
wait "$stays" || true

# As a large program's file is: functions by their addresses, each named
# once, and a note of what was left out.
{
    printf 'memory\tbig\t7\t100\t10\t0\t10\t8192\t8192\t8192\t0\t20000\n'
    printf 'place\t0\t3\t4096\t4096\t0\t0\t@1000\t@2000\t@3000\n'
    printf 'place\t1\t7\t4096\t4096\t7\t0\t@1000\t@4000\n'
    printf 'mapping\t7f0000000000\t1048576\t0\t@5000\t@3000\n'
    printf 'cut\tplaces\t12\t65536\n'
    printf 'name\t1000\tSource/WTF/wtf/FastMalloc.cpp:10:_ZN3WTF10fastMallocEm\n'
    printf 'name\t2000\tSource/WebCore/css/StyleRule.cpp:20:_ZN7WebCore9StyleRule6createEv\n'
    printf 'name\t3000\tmain\n'
    printf 'name\t4000\tSource/JavaScriptCore/heap/MarkedBlock.cpp:30:_ZN3JSC11MarkedBlock9tryCreateERNS_4HeapE\n'
    printf 'name\t5000\tSource/JavaScriptCore/jit/ExecutableAllocator.cpp:40:_ZN3JSC19ExecutableAllocator8allocateEm\n'
    printf 'map\t7f0000000000\t7f0000100000\trw-p\t\t512\n'
    printf 'map\t7f0000200000\t7f0000300000\tr-xp\t/usr/bin/big\t1000\n'
} > "$work/big.memory"
"$codemap" memory "$work/big.memory" > "$work/big.txt" 2>&1 || true
expect "$work/big.txt" "4096 B in 3 blocks WebCore::StyleRule::create() (Source/WebCore/css/StyleRule.cpp:20) <- main [style (CSS)]" "names by reference: the allocator's frame passed over, the place's file and line, who asked, its area"
expect "$work/big.txt" "4096 B in 7 blocks JSC::MarkedBlock::tryCreate(JSC::Heap&) (Source/JavaScriptCore/heap/MarkedBlock.cpp:30) [JavaScript heap (objects, structures)] (7 since the mark)" "the collector's blocks are the JavaScript heap"
expect "$work/big.txt" "512 KiB in 1 mapping JSC::ExecutableAllocator::allocate(unsigned long) (Source/JavaScriptCore/jit/ExecutableAllocator.cpp:40) <- main [JavaScript code (bytecode, JIT, parser)] (of 1024 KiB asked for)" "a mapping: what of it is in memory, of what was asked for"
expect "$work/big.txt" "left out by the snapshot: 12 places (64 KiB)" "what the snapshot left out is said"
expect "$work/big.txt" "the program's file 1000 KiB" "the program's file is a part"
expect "$work/big.txt" "blocks 72 KiB, mappings the program asked for 512 KiB" "the parts: the blocks (with those left out) and the mappings"
"$codemap" memory "$work/big.memory" area style > "$work/area.txt" 2>&1 || true
if grep -q "StyleRule" "$work/area.txt" && ! grep -q "MarkedBlock" "$work/area.txt"; then echo "ok   area TEXT: one area's places"; else fail "area style: $(to_end head -c 400 "$work/area.txt")"; fi

if [[ $failures -ne 0 ]]; then
    echo "check_leaks_cpp.sh: $failures failed"
    exit 1
fi
echo "check_leaks_cpp.sh: all checks passed"
