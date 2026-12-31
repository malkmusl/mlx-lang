#!/usr/bin/env bash
# mlxlibc (compiler/libc, built by tools/build_mlxlibc.sh) against glibc:
#
#   - the image: soname libmlxc.so.1, no library needed (no DT_NEEDED at
#     all), the C names exported, stdin/stdout/stderr, environ and the
#     getopt variables as data symbols;
#   - tools/mlxlibc_check.py: the same calls through ctypes into both
#     libraries answer the same (strings, ctype, malloc, stdlib, unistd,
#     signals, printf, stdio, time, pthread);
#   - compiler/libc/tests/blocks.c: memcpy, strlen, strcmp, strstr and
#     their like at the ends of pages, at every alignment and overlapping,
#     with the processor's vectors and with those of 16 bytes;
#   - compiler/libc/tests/heap.c: malloc and its family, from one thread
#     and from several, across fork, and under the leak check;
#   - compiler/libc/tests/sort.c: qsort, qsort_r and bsearch, every size of
#     element, whatever the comparison answers, and without memory;
#   - compiler/libc/tests/heapstress.c: threads that come and go, key
#     destructors and children of fork beside each other for some seconds,
#     every block filled with a pattern of its own and looked at again;
#   - compiler/libc/tests/locks.c: mutexes, condition variables and
#     read-write locks between threads and between processes, each destroyed
#     the moment that is allowed, children of fork beside threads and from a
#     signal's handler, keys, the environment, the clocks;
#   - tools/libm_check.py: libm.so.6 (compiler/libc/libm.mlx, built next
#     to it) answers as the system's libm does, bit for bit or within a
#     few ulps; compiler/libc/tests/math.c: the largest error of each
#     function over some hundred thousand arguments is below its limit,
#     and the exact ones give the system's bits, with FMA and without;
#     tools/libm_tables.py: the tables are what it writes;
#   - compiler/libc/tests/text.c: strtod, strtol and theirs, snprintf,
#     gmtime_r and the calls on streams, a few million of them with random
#     and with hard arguments, answer as glibc's to the last bit;
#     tools/decimal_tables.py: the tables are what it writes;
#   - tools/mlxlibc_check.c: a C program gcc links twice, against
#     libmlxc.so (every libc symbol it uses binds there; glibc is left the
#     program start alone) and against glibc alone; both runs print the
#     same, to stdout and to stderr;
#   - compiler/libc/tests/mutexcalls.c: mutexes nobody waits for make no
#     system call, and the recursive ones tell the threads apart;
#   - the library as dynamic loader: run alone it says what it is; the
#     glibc-linked program run under it (`libmlxc.so.1 PROGRAM`, no glibc
#     in the process) prints the same again, now with dlopen of an Mlx
#     plugin and the program's thread-local variables; the program linked
#     with libmlxc as its PT_INTERP runs on its own; and the system's own
#     /bin/echo, env, cat and sh (glibc-linked binaries) run under it.
#
#   tools/check_mlxlibc.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
for tool in gcc python3 readelf nm; do
    command -v "$tool" > /dev/null || { echo "check_mlxlibc.sh: $tool is not installed" >&2; exit 2; }
done

work=$(mktemp -d /tmp/mlx-libc.XXXXXX)
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; exit 1; }

tools/build_mlxlibc.sh --compiler "$compiler" --out "$work/lib" > /dev/null
lib="$work/lib/libmlxc.so.1"
[[ -L "$work/lib/libmlxc.so" ]] || fail "no libmlxc.so link"

# The image.
dynamic=$(readelf -d "$lib")
[[ "$dynamic" == *"Library soname: [libmlxc.so.1]"* ]] || fail "no soname libmlxc.so.1"
if grep -q 'Shared library:' <<< "$dynamic"; then fail "needs a library: $(grep -o 'Shared library: \[[^]]*\]' <<< "$dynamic" | tr '\n' ' ')"; fi
defined=$(nm -D --defined-only "$lib")
for name in malloc free printf fopen pthread_create strtod qsort __errno_location; do
    grep -q " T $name\$" <<< "$defined" || fail "$name is not exported"
done
# (In .data, or in .bss when its image is zero: stdin, stdout and stderr,
# which the start writes, environ and optarg; nm says B for those.)
for name in stdin stdout stderr environ optind optarg; do
    grep -qE " [DB] $name\$" <<< "$defined" || fail "$name is not a data symbol"
done
count=$(awk '{print $3}' <<< "$defined" | grep -c .)
echo "ok   libmlxc.so.1: $count symbols, soname, nothing needed"

# The same calls into both libraries.
result=$(python3 -I tools/mlxlibc_check.py "$lib" 2>&1) || fail "ctypes: $(tail -5 <<< "$result")"
libm_result=$(python3 -I tools/libm_check.py "$work/lib/libm.so.6" 2>&1) || fail "libm: $(tail -8 <<< "$libm_result")"
echo "$libm_result"
python3 -I tools/libm_tables.py --check || fail "libm's tables"
gcc -O1 -fno-builtin -ffp-contract=off -Wall -Wextra compiler/libc/tests/math.c -o "$work/math" -lm -ldl 2> "$work/gcc.log" || fail "gcc: $(head -5 "$work/gcc.log")"
"$work/math" "$work/lib/libm.so.6" || fail "libm: errors above their limits"
echo "ok   ctypes: $(tail -1 <<< "$result") as glibc's"
python3 -I tools/decimal_tables.py --check || fail "the powers of ten"
gcc -O1 -fno-builtin -Wall -Wextra compiler/libc/tests/text.c -o "$work/text" -lm -ldl 2> "$work/gcc.log" || fail "gcc: $(head -5 "$work/gcc.log")"
[[ ! -s "$work/gcc.log" ]] || fail "gcc warnings: $(head -5 "$work/gcc.log")"
TMPDIR="$work" timeout 300 "$work/text" "$lib" 40000 || fail "numbers and text differ from glibc's"

# The C program, on libmlxc and on glibc.
gcc -O2 -Wall -Wextra -c tools/mlxlibc_check.c -o "$work/check.o" 2> "$work/gcc.log" || fail "gcc: $(head -5 "$work/gcc.log")"
[[ ! -s "$work/gcc.log" ]] || fail "gcc warnings: $(head -5 "$work/gcc.log")"
gcc "$work/check.o" -o "$work/check_mlx" -L"$work/lib" -lmlxc -Wl,-rpath,"$work/lib" -pthread
gcc "$work/check.o" -o "$work/check_glibc" -pthread
# Every libc name the program uses binds to libmlxc; glibc keeps the start.
unresolved=$(nm -D -u "$work/check_mlx" | awk '{print $NF}' | sed 's/@.*//' | sort -u)
ours=$(awk '{print $3}' <<< "$defined" | sort -u)
from_glibc=$(comm -23 <(echo "$unresolved") <(echo "$ours") | grep -v '^__libc_start_main$\|^__cxa_finalize$\|^__gmon_start__$\|^_ITM_' || true)
[[ -z "$from_glibc" ]] || fail "the C program takes from glibc: $(tr '\n' ' ' <<< "$from_glibc")"
for which in mlx glibc; do
    mkdir -p "$work/$which"
    status=0
    (
        export TZ=UTC LC_ALL=C MLXLIBC_CHECK=present
        unset MLXLIBC_MISSING
        "$work/check_$which" "$work/$which" "$which" > "$work/$which.out" 2> "$work/$which.err"
    ) || status=$?
    [[ $status -eq 0 ]] || fail "the C program on $which exited $status: $(tail -3 "$work/$which.err")"
done
cmp -s "$work/mlx.out" "$work/glibc.out" || fail "stdout differs (glibc < > mlx): $(diff "$work/glibc.out" "$work/mlx.out" | to_end head -12)"
cmp -s "$work/mlx.err" "$work/glibc.err" || fail "stderr differs (glibc < > mlx): $(diff "$work/glibc.err" "$work/mlx.err" | to_end head -12)"
grep -q '^atexit ran$' "$work/mlx.out" || fail "the atexit handler did not run on libmlxc"
echo "ok   C program: $(wc -l < "$work/mlx.out") lines on libmlxc as on glibc"

# pthread_exit from main: the last thread to end ends the process as
# exit(0) does (atexit handlers, stdout flushed), main's key destructors
# run (compiler/libc/tests/mainexit.c, stdout a file).
gcc -O1 -Wall -Wextra -c compiler/libc/tests/mainexit.c -o "$work/mainexit.o" 2> "$work/gcc.log" || fail "gcc: $(head -5 "$work/gcc.log")"
[[ ! -s "$work/gcc.log" ]] || fail "gcc warnings: $(head -5 "$work/gcc.log")"
gcc "$work/mainexit.o" -o "$work/mainexit_mlx" -L"$work/lib" -lmlxc -Wl,-rpath,"$work/lib" -pthread
gcc "$work/mainexit.o" -o "$work/mainexit_glibc" -pthread
for which in mlx glibc; do
    status=0
    timeout 20 "$work/mainexit_$which" > "$work/mainexit_$which.out" 2>&1 || status=$?
    echo "exit $status" >> "$work/mainexit_$which.out"
done
cmp -s "$work/mainexit_mlx.out" "$work/mainexit_glibc.out" || fail "pthread_exit from main: libmlxc prints otherwise (glibc < > mlx): $(diff "$work/mainexit_glibc.out" "$work/mainexit_mlx.out" | to_end head -8)"
grep -q '^atexit handler$' "$work/mainexit_mlx.out" || fail "pthread_exit from main: the atexit handler did not run"
echo "ok   pthread_exit from main: the last thread ends the process as exit(0), as on glibc"

# Mutexes nobody waits for: no system call (a seccomp filter says which),
# and threads told apart by their own ids, in the child of a fork as well
# (compiler/libc/tests/mutexcalls.c, under the loader: there the thread's
# block is mlxlibc's own).
gcc -O2 -Wall -Wextra compiler/libc/tests/mutexcalls.c -o "$work/mutexcalls" -pthread 2> "$work/gcc.log" || fail "gcc: $(head -5 "$work/gcc.log")"
[[ ! -s "$work/gcc.log" ]] || fail "gcc warnings: $(head -5 "$work/gcc.log")"
timeout 60 "$work/mutexcalls" > "$work/mutexcalls_glibc.out" 2>&1 || fail "mutexes on glibc: $(tail -3 "$work/mutexcalls_glibc.out")"
chmod +x "$lib"
timeout 60 env -i "$lib" "$work/mutexcalls" > "$work/mutexcalls_mlx.out" 2>&1 || fail "mutexes: $(tail -3 "$work/mutexcalls_mlx.out")"
cmp -s "$work/mutexcalls_glibc.out" "$work/mutexcalls_mlx.out" || fail "mutexes: libmlxc prints otherwise (glibc < > mlx): $(diff "$work/mutexcalls_glibc.out" "$work/mutexcalls_mlx.out" | to_end head -8)"
echo "ok   mutexes: free ones are taken and given back with no system call, by the thread's own id"

# Bytes and texts at page ends, at every alignment, overlapping
# (compiler/libc/tests/blocks.c): on glibc, and under the loader with the
# vectors the processor has and with the narrow ones every processor has.
gcc -O1 -fno-builtin -Wall -Wextra compiler/libc/tests/blocks.c -o "$work/blocks" 2> "$work/gcc.log" || fail "gcc: $(head -5 "$work/gcc.log")"
[[ ! -s "$work/gcc.log" ]] || fail "gcc warnings: $(head -5 "$work/gcc.log")"
blocks=$(timeout 60 "$work/blocks" 2>&1) || fail "bytes and texts on glibc: $(tail -3 <<< "$blocks")"
for vectors in 32 16; do
    chmod +x "$lib"
    blocks=$(timeout 60 env -i MLXLIBC_VECTORS=$vectors "$lib" "$work/blocks" 2>&1) || fail "bytes and texts, vectors of $vectors: $(tail -5 <<< "$blocks")"
done
echo "ok   bytes and texts: $blocks at page ends, alignments and overlaps, with wide and with narrow vectors"

# malloc: what is written in a block stays while others come and go, on
# several threads, across fork, and the memory goes back
# (compiler/libc/tests/heap.c); the same with the heap watched.
gcc -O1 -fno-builtin -Wall -Wextra compiler/libc/tests/heap.c -o "$work/heap" -lpthread 2> "$work/gcc.log" || fail "gcc: $(head -5 "$work/gcc.log")"
[[ ! -s "$work/gcc.log" ]] || fail "gcc warnings: $(head -5 "$work/gcc.log")"
heap=$(timeout 120 "$work/heap" 2>&1) || fail "malloc on glibc: $(tail -3 <<< "$heap")"
for threads in 1 4 8; do
    heap=$(timeout 120 env -i "$lib" "$work/heap" $threads 2>&1) || fail "malloc, $threads threads: $(tail -5 <<< "$heap")"
done
heap=$(XDG_STATE_HOME="$work/watched" MLX_LEAK_CHECK=1 timeout 240 "$lib" "$work/heap" 2 2>&1) || fail "malloc, watched: $(tail -5 <<< "$heap")"
gcc -O1 -fno-builtin -Wall -Wextra compiler/libc/tests/sort.c -o "$work/sort" 2> "$work/gcc.log" || fail "gcc: $(head -5 "$work/gcc.log")"
[[ ! -s "$work/gcc.log" ]] || fail "gcc warnings: $(head -5 "$work/gcc.log")"
sort=$(timeout 120 "$work/sort" 2>&1) || fail "qsort on glibc: $(tail -3 <<< "$sort")"
sort=$(timeout 120 env -i "$lib" "$work/sort" 2>&1) || fail "qsort: $(tail -5 <<< "$sort")"
echo "$sort"
gcc -O2 -fno-builtin -Wall -Wextra compiler/libc/tests/heapstress.c -o "$work/heapstress" -lpthread 2> "$work/gcc.log" || fail "gcc: $(head -5 "$work/gcc.log")"
[[ ! -s "$work/gcc.log" ]] || fail "gcc warnings: $(head -5 "$work/gcc.log")"
for threads in 2 7 16; do
    heap=$(timeout 120 env -i "$lib" "$work/heapstress" 6 $threads 2>&1) || fail "malloc under $threads threads that come and go: $(tail -5 <<< "$heap")"
done
gcc -O1 -fno-builtin -Wall -Wextra compiler/libc/tests/locks.c -o "$work/locks" -lpthread 2> "$work/gcc.log" || fail "gcc: $(head -5 "$work/gcc.log")"
[[ ! -s "$work/gcc.log" ]] || fail "gcc warnings: $(head -5 "$work/gcc.log")"
locks=$(timeout 120 "$work/locks" 2>&1) || fail "locks on glibc: $(tail -3 <<< "$locks")"
for _ in 1 2 3; do
    locks=$(timeout 120 env -i "$lib" "$work/locks" 2>&1) || fail "locks: $(tail -3 <<< "$locks")"
done
echo "ok   $locks"
echo "ok   malloc: blocks of every size and alignment keep their bytes, with 1, 4 and 8 threads, across fork, and watched, and under up to 16 that come and go; what a program does wrong with one is said"


# The library as the dynamic loader. Run alone it introduces itself.
chmod +x "$lib"
banner=$("$lib" 2>&1) || fail "libmlxc.so.1 run alone exited $?"
[[ "$banner" == mlxlibc* ]] || fail "libmlxc.so.1 run alone said: $banner"
# The glibc-linked program under it, with an Mlx plugin for its dlopen and
# nothing of glibc in the process (env -i: no LD_LIBRARY_PATH either); the
# reference run is glibc's own with the same plugin.
plugin="$work/lib/libmlxplugin.so"
"$compiler" --quiet --plugin --soname=libmlxplugin.so tests/support/plugin_library.mlx -o "$plugin" || fail "building the plugin"
for which in reference loader; do
    mkdir -p "$work/$which"
    status=0
    if [[ $which == reference ]]; then
        env -i TZ=UTC LC_ALL=C MLXLIBC_CHECK=present "$work/check_glibc" "$work/$which" glibc "$plugin" > "$work/$which.out" 2> "$work/$which.err" || status=$?
    else
        env -i TZ=UTC LC_ALL=C MLXLIBC_CHECK=present "$lib" "$work/check_glibc" "$work/$which" mlx "$plugin" > "$work/$which.out" 2> "$work/$which.err" || status=$?
    fi
    [[ $status -eq 0 ]] || fail "the C program ($which) exited $status: $(tail -3 "$work/$which.err")"
done
cmp -s "$work/reference.out" "$work/loader.out" || fail "under the loader, stdout differs (glibc < > loader): $(diff "$work/reference.out" "$work/loader.out" | to_end head -12)"
cmp -s "$work/reference.err" "$work/loader.err" || fail "under the loader, stderr differs: $(diff "$work/reference.err" "$work/loader.err" | to_end head -12)"
grep -q '^== dlfcn' "$work/loader.out" || fail "the dlfcn section did not run under the loader"
echo "ok   loader: the glibc-linked program runs under libmlxc.so.1 with no glibc in the process ($(wc -l < "$work/loader.out") lines as glibc's, dlopen of an Mlx plugin, thread-local variables)"
# A library opened with RTLD_LAZY that calls a function nobody has (Mesa's
# drivers are such): it opens, and the rest of it runs. The loader gives
# such a function a stub of its own, in a page that lies below libmlxc.
gcc -O1 -Wall -Wextra -shared -fPIC -DLIBRARY -Wl,-z,lazy compiler/libc/tests/lazy.c -o "$work/liblazy.so" 2> "$work/gcc.log" || fail "gcc: $(head -5 "$work/gcc.log")"
gcc -O1 -Wall -Wextra compiler/libc/tests/lazy.c -o "$work/lazy" 2> "$work/gcc.log" || fail "gcc: $(head -5 "$work/gcc.log")"
"$work/lazy" "$work/liblazy.so" > "$work/lazy_glibc.out" 2>&1 || fail "a lazy library on glibc: $(head -3 "$work/lazy_glibc.out")"
env -i "$lib" "$work/lazy" "$work/liblazy.so" > "$work/lazy_mlx.out" 2>&1 || fail "a lazy library that calls a function nobody has, under the loader: $(head -4 "$work/lazy_mlx.out")"
cmp -s "$work/lazy_glibc.out" "$work/lazy_mlx.out" || fail "a lazy library prints otherwise (glibc < > loader): $(diff "$work/lazy_glibc.out" "$work/lazy_mlx.out" | to_end head -6)"
echo "ok   loader: a library opened lazily that calls a function nobody has opens, and the rest of it runs"
# strtold, which only the loader has (it returns on the x87 stack), and %La.
gcc -O1 -fno-builtin -Wall -Wextra compiler/libc/tests/longs.c -o "$work/longs" 2> "$work/gcc.log" || fail "gcc: $(head -5 "$work/gcc.log")"
[[ ! -s "$work/gcc.log" ]] || fail "gcc warnings: $(head -5 "$work/gcc.log")"
"$work/longs" > "$work/longs_glibc.out" 2>&1 || fail "strtold on glibc: $(tail -3 "$work/longs_glibc.out")"
env -i "$lib" "$work/longs" > "$work/longs_mlx.out" 2>&1 || fail "strtold under the loader: $(tail -4 "$work/longs_mlx.out")"
cmp -s "$work/longs_glibc.out" "$work/longs_mlx.out" || fail "strtold reads otherwise (glibc < > loader): $(diff "$work/longs_glibc.out" "$work/longs_mlx.out" | to_end head -6)"
echo "ok   strtold: $(wc -l < "$work/longs_mlx.out") long doubles from texts as glibc's, their errno, and %La"
# The program with libmlxc as its interpreter runs on its own.
gcc "$work/check.o" -o "$work/check_interp" -Wl,--dynamic-linker="$lib" -pthread
readelf -l "$work/check_interp" | to_end grep -q "interpreter: $lib" || fail "the relinked program does not name libmlxc.so.1 as interpreter"
mkdir -p "$work/interp"
status=0
env -i TZ=UTC LC_ALL=C MLXLIBC_CHECK=present "$work/check_interp" "$work/interp" mlx "$plugin" > "$work/interp.out" 2> "$work/interp.err" || status=$?
[[ $status -eq 0 ]] || fail "the program with libmlxc as PT_INTERP exited $status: $(tail -3 "$work/interp.err")"
cmp -s "$work/reference.out" "$work/interp.out" || fail "as PT_INTERP, stdout differs: $(diff "$work/reference.out" "$work/interp.out" | to_end head -12)"
echo "ok   PT_INTERP: the program linked with libmlxc.so.1 as its interpreter runs on its own"
# A crash of a program under the loader is reported by std.crash's handler,
# which the loader installs: the signal, the function (from the program's
# symbol table) and its callers on stderr, 128 plus the signal as the exit
# status, and a line in crashes.log naming the program.
cat > "$work/crash.c" <<'EOF'
#include <stdlib.h>
#include <string.h>
static void store(long *at) { *at = 1; }
int main(int argc, char **argv) {
    if (argc > 1 && strcmp(argv[1], "abort") == 0) abort();
    store((long *)8);
    return 0;
}
EOF
gcc -O0 -fno-omit-frame-pointer "$work/crash.c" -o "$work/crash"
crash_under_loader() {
    set +e
    env -i XDG_STATE_HOME="$work/state" "$lib" "$work/crash" "$1" > "$work/crash.out" 2> "$work/crash.err"
    status=$?
    set -e
    [[ $status -eq $2 ]] || fail "the crashing program ($1) under the loader exited $status, not $2: $(head -3 "$work/crash.err")"
    [[ ! -s "$work/crash.out" ]] || fail "the crash report ($1) went to stdout"
}
crash_under_loader null 139
grep -q '^crash: crashed: segmentation fault touching 0x8$' "$work/crash.err" || fail "the bad store is not reported: $(head -3 "$work/crash.err")"
grep -q '^  at store+0x[0-9a-f]*$' "$work/crash.err" || fail "the fault is not placed in store: $(head -4 "$work/crash.err")"
grep -q '^  from main+0x[0-9a-f]*$' "$work/crash.err" || fail "main is not among the callers: $(head -4 "$work/crash.err")"
crash_under_loader abort 134
grep -q '^crash: crashed: aborted' "$work/crash.err" || fail "abort() is not reported: $(head -3 "$work/crash.err")"
[[ $(wc -l < "$work/state/mlx/crashes.log") -eq 2 ]] || fail "crashes.log does not hold the two crashes"
awk -F'\t' '$1 != "crash" || $3 != "crash" { bad = 1 } END { exit bad }' "$work/state/mlx/crashes.log" || fail "crashes.log does not name the program: $(cat "$work/state/mlx/crashes.log")"
echo "ok   crash report: a program crashing under the loader says the function and the callers, and the crash is kept"
# A C signal wrapper, as WebKit's JSC dispatcher is, replaces std.crash's
# SA_ONSTACK handler. A pthread worker overflowing its stack must still run
# the wrapper and the old handler on that worker's alternate signal stack.
# (The stack pointer is in the guard below the worker's stack then, a
# mapping mincore calls mapped and nothing may read: a read of it in the
# handler is a second fault, which ends the program without a word, the
# wrapper having left SIGSEGV blocked. The report is whole: nothing failed
# while it was made.)
"$compiler" --quiet tests/support/crash_worker.mlx -o "$work/crash-worker" || fail "building the worker crash probe"
set +e
env -i XDG_STATE_HOME="$work/state" "$lib" "$work/crash-worker" > "$work/crash-worker.out" 2> "$work/crash-worker.err"
status=$?
set -e
[[ $status -eq 139 ]] || fail "the worker crash exited $status, not 139: $(head -4 "$work/crash-worker.err")"
grep -q '^crash-worker: crashed: segmentation fault touching 0x.*: the stack ran out' "$work/crash-worker.err" || fail "the worker stack overflow was not reported: $(head -4 "$work/crash-worker.err")"
grep -q '^  at tests/support/crash_worker.mlx:16:worker+0x[0-9a-f]*' "$work/crash-worker.err" || fail "the worker stack overflow did not name worker: $(head -6 "$work/crash-worker.err")"
grep -q '^  from tests/support/crash_worker.mlx:16:worker+0x[0-9a-f]* at tests/support/crash_worker.mlx:19 ([0-9]* more times)$' "$work/crash-worker.err" || fail "the worker stack overflow did not say the recursion once: $(head -6 "$work/crash-worker.err")"
! grep -q 'the report failed' "$work/crash-worker.err" || fail "the worker stack overflow's report failed while it was made: $(grep 'the report failed' "$work/crash-worker.err")"
awk -F'\t' '$1 == "crash" && $3 == "crash-worker" { found = 1 } END { exit !found }' "$work/state/mlx/crashes.log" || fail "the worker crash was not kept: $(tail -1 "$work/state/mlx/crashes.log")"
echo "ok   crash report: a pthread worker's stack overflow runs through a C signal wrapper"
# The system's own programs (glibc-linked) under the loader.
ran=()
if [[ -x /bin/echo ]]; then
    out=$(env -i "$lib" /bin/echo hello 2>&1) && [[ "$out" == "hello" ]] || fail "/bin/echo under the loader: $out"
    ran+=(echo)
fi
if [[ -x /usr/bin/env ]]; then
    out=$(env -i MLX_CHECK=yes "$lib" /usr/bin/env 2>&1) && [[ "$out" == "MLX_CHECK=yes" ]] || fail "/usr/bin/env under the loader: $out"
    ran+=(env)
fi
if [[ -x /bin/cat ]]; then
    printf 'through cat\n' > "$work/cat.txt"
    out=$(env -i "$lib" /bin/cat "$work/cat.txt" 2>&1) && [[ "$out" == "through cat" ]] || fail "/bin/cat under the loader: $out"
    ran+=(cat)
fi
if [[ -x /bin/sh ]]; then
    out=$(env -i "$lib" /bin/sh -c 'x=abc; echo $((2+3)) ${#x}' 2>&1) && [[ "$out" == "5 3" ]] || fail "/bin/sh under the loader: $out"
    ran+=(sh)
fi
echo "ok   system programs under the loader: ${ran[*]:-none here}"
echo "PASS mlxlibc"
