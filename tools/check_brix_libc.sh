#!/usr/bin/env bash
# mlxlibc on brixOS (compiler/libc, its system calls on the native
# interface: sys_calls.brixos.mlx): a C program mlx-cc built against it
# runs in QEMU without the kernel's Linux layer:
#   - the program names /system/programs/libmlxc.so.1 as its interpreter
#     (PT_INTERP): the kernel loads the library beside it (a shared object
#     at a place of its own, AT_BASE) and starts it, which maps the
#     program's libraries, relocates and enters the program;
#   - run as `libmlxc.so.1 PROGRAM ARGS`, the library is the program the
#     kernel loads (ET_DYN) and maps PROGRAM itself;
#   - either way the program prints what compiler/cc/tests/libc.c prints
#     on the host (memory, strings, conversions, a file written and read
#     back, errno, the environment, stdio), and neither the library nor
#     the program made a call of the Linux layer (the kernel's log names
#     each such call: "linux call: PROGRAM ...");
#   - the main thread's identity and stack (tests/threads/
#     libc_pthreads_brixos.c): gettid is the pid on the first thread (as
#     on Linux; WebKit's StackBounds tells its main thread so) and none on
#     another, tgkill takes those ids back (ESRCH once a thread ended),
#     pthread_kill reaches the main thread from another, and
#     pthread_getattr_np gives the main thread the kernel's stack window
#     (memory_region), holding a local, about 8 MiB; a mutex with
#     PTHREAD_PRIO_INHERIT is one the kernel knows the holder of
#     (memory_wait's flag owner) and hands over (memory_wake's flag): its
#     word names the holder, says that a thread waits, and names the next
#     one after the unlock;
#   - one table of upcall handlers a process (tests/threads/
#     libc_upcall_plugin_brixos.c and .mlx): a C program linked with a
#     plugin of Mlx whose DT_INIT installs std.crash, as Voyager's
#     libvoyager.so does; the plugin's copy of std's upcalls.mlx joins
#     mlxlibc's table (the loader gives it mlxlibc's registration before
#     the plugin's init runs) instead of setting an upcall over it, so a
#     SIGUSR1 handler the program sets afterwards runs, the plugin sees
#     it, and a store through address 0 in the plugin is reported once
#     (the plugin is built with --stack-arena, as mlxlibc is); SIG_DFL
#     for SIGSEGV leaves the plugin's std.crash in place, and a C fault
#     handler that finds
#     SIG_DFL, puts it back and returns (JavaScriptCore's way with a
#     fault it does not know) faults again into the plugin's report;
#     each report is read whole (its lines a reason, the registers and
#     frames, the C program's main among them named, and nothing that
#     failed while it was made: the handler ran out of the upcall's stack
#     once, naming the frames); a second plugin opened with dlopen
#     (tests/threads/libc_upcall_dl_brixos.mlx) registers for the user
#     event as std.live's wake by the bus does: such an event (no signal
#     in its detail) reaches it alone and the C program's SIGUSR1 and
#     SIGUSR2 their own handlers alone, whichever registered first, and
#     dlclose of its last handle takes it out of the table (opened again,
#     it is back);
#   - plugins of Mlx built without --stack-arena, as libvoyager.so and
#     libmlxwebport.so are (tests/threads/libc_plugin_arena_brixos.c and
#     .mlx, plugin_arena_switch.mlx): each export maps its arena on entry
#     and unmaps it on return by memory_map and memory_unmap, not the
#     Linux layer's mmap and munmap: 400 calls that write 1 MiB of their
#     arena each (more than the machine has: only arenas unmapped on
#     return give it back) and 2000 of an export that switches inside its
#     arena (unmapped by the base its frame kept);
#   - a thread's control through the C library (Smart Threads step 11,
#     tests/threads/libc_thread_control_brixos.c): sched_setaffinity and
#     sched_getaffinity (also of a thread its gettid names),
#     pthread_setaffinity_np, sched_getcpu, the names
#     of pthread_setname_np and prctl, a thread's clock, all on
#     thread_set and thread_get; and the system's list of threads
#     (thread_list, "sysinfo threads") shows the C program's threads
#     with the names it gave them;
#   - a pthread's guard after the addresses of unmapped mappings were
#     handed out again many times (Smart Threads step 13,
#     tests/threads/libc_guard_reuse_brixos.c): three threads live at
#     addresses joined threads' stacks had, 4500 mappings and 200 stacks
#     come and go around them and none lies over a living thread's guard
#     or stack, a fresh mapping reads zero where another was, a stack
#     overflow still faults in the guard and writes nothing below it,
#     and only the program's own MAP_FIXED at a guard replaces it;
#   - the libraries in Mlx built for brixOS (build step brix-libraries,
#     mlx-out/lib/brix; here zlib's and libm built from the tree as it
#     does): tests/brix_libraries/zlib_math.c, linked by soname
#     (-l:libmlxz.so.1 -lm: it needs libmlxz.so.1 and libm.so.6, which
#     the image has beside libmlxc.so.1, the loader's own directory),
#     gives a text back through compress2 and uncompress and prints
#     zlib's crc32 and libm's sin and cos as on the host;
#   - a C program that needs thirty libraries starts: the loader opens
#     each within the value arena of 64 KiB it has for all it does (a
#     path's buffer of 4 KiB an open filled it, and Voyager's twelve
#     libraries ended it in its first microseconds, ud2 in openPath);
#   - libmlxsqlite3.so.0 for brixOS (tests/brix_libraries/
#     sqlite_threads.c, -l:libmlxsqlite3.so.0): one connection shared
#     by four pthreads, whose recursive mutexes in a plugin ask
#     thread_self for the caller each time (builtin.thread_locals is
#     false there), gives SQLite's counts and an intact database;
#   - a C++ program with mlxlibcpp (tests/brix_libraries/cpp_runtime.cpp,
#     -fexceptions -lmlxcpp: the host's libmlxcpp.a, whose objects call
#     the C library): exceptions caught by type through several frames,
#     std::thread with an exception thrown and caught on each thread, and
#     a thread_local int of each thread's own;
#   - neither of them made a call of the Linux layer.
#   - signals to one thread (tests/threads/libc_signals_brixos.c), as
#     JavaScriptCore's collector suspends and resumes threads (WTF's
#     Thread::suspend): pthread_kill is a thread_event with the signal's
#     number as its detail, the handler runs on the target's own stack
#     (its ucontext_t's REG_RSP there too) and waits in sigsuspend inside
#     itself until a second pthread_kill: thousands of cycles of a busy
#     thread, of one blocked in a futex (SA_RESTART: no EINTR) and of the
#     main thread; SIGUSR1 and SIGUSR2 (both Event.USER) stay apart; a
#     futex wait without SA_RESTART says EINTR; masks, sigpending and
#     sigsuspend are a thread's own;
#   - what such a signal does to a call and a process (tests/threads/
#     libc_signal_calls_brixos.c): a read of a pipe and a futex wait go on
#     through a signal the thread blocks or ignores, and after a handler
#     with SA_RESTART; a handler that forks returns in the child too (the
#     kernel's branch leaves the child in its copy of the upcall); a wait
#     for a child (waitpid) is made anew after a handler with SA_RESTART
#     (SIGUSR1's, SIGCHLD's) and says EINTR after one without; a child
#     that ends by SIGUSR2, abort or SIGTERM is said ended by that signal
#     (the event's detail says the number, as the Linux layer's does);
#     a processor's fault reaches its own signal's handler, not SIGSEGV's
#     (ud2 SIGILL's, a division by zero SIGFPE's, int3 SIGTRAP's: the
#     fault event, its vector the signal, as the kernel's Linux layer's
#     table has them; int3 is the breakpoint, the IDT's gate for it DPL
#     3), and kill of SIGBUS its handler as a sent signal; with a SIGFPE
#     handler alone (it takes the fault event), a store through address 0
#     is still the C library's crash report (std.crash, the handler the
#     fault had before sigaction took it), as on Linux;
#   - non-blocking descriptors (tests/threads/libc_nonblocking_brixos.c):
#     brixOS's native read and write wait, so O_NONBLOCK is mlxlibc's own
#     (pipe2, fcntl's F_SETFL and F_GETFL, socketpair's SOCK_NONBLOCK,
#     FIONBIO, MSG_DONTWAIT, a copy by dup): a read or write that would
#     wait says EAGAIN, as a drain of Voyager's wake-up pipe needs;
#   - descriptors beyond the first 64 (tests/threads/
#     libc_descriptors_brixos.c; SMART-THREADS.md, step K6): 500 opens,
#     pipe2's O_NONBLOCK past descriptor 500, dup2 to descriptor 3000 and
#     past the table, F_DUPFD from 700 with the copies below given back,
#     RLIMIT_NOFILE, close_range over all of them (in a program that was
#     given them by execve too); poll and select of 100 descriptors (one
#     native wait takes 64), of a closed one, of an entry of -1; fopen,
#     opendir and mmap there; what a closed descriptor's calls say;
#   - PROT_NONE (tests/threads/libc_protection_brixos.c): mmap's and
#     mprotect's PROT_NONE are memory_map's reservations, so a touch
#     faults at its address (a wasm memory's guard: JavaScriptCore makes
#     the fault a trap), mprotect maps them again, MADV_DONTNEED leaves
#     them reserved, a MAP_FIXED mapping inside one and a JIT's mprotect
#     between other protections keep their bytes, and a fork while
#     another thread changes protections leaves the child no lock held;
#   - the vector registers of a C program's threads (tests/threads/
#     libc_vector_state_brixos.c): six pthreads keep values of their own
#     in YMM0 to YMM15 through spins, sleeps and SIGUSR1 after SIGUSR1,
#     and the handler's ucontext_t has them in fpregs as Linux's fpstate
#     (XSAVE's area with the software bytes and FP_XSTATE_MAGIC2,
#     UC_FP_XSTATE in uc_flags); then a boot more on a processor without
#     XSAVE (QEMU's qemu64), where the kernel keeps x87 and SSE by FXSAVE
#     and fpregs holds FXSAVE's 512 bytes.
#
#   tools/check_brix_libc.sh [compiler]
# BRIX_LIBC_SMP selects the QEMU processor count (default 1),
# BRIX_LIBC_SIGNAL_CYCLES the signal test's suspend and resume cycles
# (default 4000).
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
cc=${MLX_CC:-mlx-out/bin/mlx-cc}

if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip brixOS: no qemu-system-x86_64"
    exit 0
fi
if [[ ! -x $cc ]]; then
    echo "skip: no mlx-cc ($cc; ./mlx build cc)"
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
fail() { echo "FAIL $1" >&2; [[ -f "${2:-$work/serial.txt}" ]] && cat -v "${2:-$work/serial.txt}" | tail -n 30 >&2; exit 1; }

brix=--target=x86_64-brixos
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix projects/coreutils/cat/main.mlx -o "$work/cat"
"$compiler" --quiet $brix --plugin --stack-arena --no-libc --soname=libmlxc.so.1 --entry=__mlx_start --init=__mlx_init \
    compiler/libc/libc.mlx -o "$work/libmlxc.so.1"
"$compiler" --quiet $brix tests/threads/libc_futex_brixos.mlx -o "$work/libcfutex"
"$compiler" --quiet $brix --plugin --stack-arena --soname=libupcallplugin.so --init=upcall_plugin_initialize \
    tests/threads/libc_upcall_plugin_brixos.mlx -o "$work/libupcallplugin.so"
# (Without --stack-arena: each export's arena mapped for its call.)
"$compiler" --quiet $brix --plugin --soname=libarenaplugin.so tests/threads/libc_plugin_arena_brixos.mlx -o "$work/libarenaplugin.so"
"$compiler" --quiet $brix --plugin --soname=libswitchplugin.so tests/threads/plugin_arena_switch.mlx -o "$work/libswitchplugin.so"
"$compiler" --quiet $brix --plugin --stack-arena --soname=libupcalldl.so --init=upcall_dl_initialize \
    tests/threads/libc_upcall_dl_brixos.mlx -o "$work/libupcalldl.so"
"$compiler" --quiet $brix projects/brix/tools/threadtest/main.mlx -o "$work/threadtest"
"$compiler" --quiet $brix projects/brix/tools/sysinfo/main.mlx -o "$work/sysinfo"
"$repo_root/mlx-out/bin/mlx-cheaders" "$work/include" compiler/libc/api/pthread.mlx compiler/libc/api/sched.mlx
# zlib, libm and sqlite3 for brixOS as brix-libraries builds them
# (mlx-out/lib/brix), and zlib's and sqlite3's headers made of their
# API's modules.
mkdir -p "$work/lib"
"$compiler" --quiet $brix --plugin --stack-arena --soname=libmlxz.so.1 compiler/libc/zlib/zlib.mlx -o "$work/lib/libmlxz.so.1"
"$compiler" --quiet $brix --plugin --stack-arena --no-libc --soname=libm.so.6 compiler/libc/libm.mlx -o "$work/lib/libm.so.6"
"$compiler" --quiet $brix --plugin --stack-arena --soname=libmlxsqlite3.so.0 compiler/libc/sqlite3/sqlite3.mlx -o "$work/lib/libmlxsqlite3.so.0"
"$repo_root/mlx-out/bin/mlx-cheaders" "$work/zlib" compiler/libc/zlib/api/*.mlx
"$repo_root/mlx-out/bin/mlx-cheaders" "$work/sqlite3" compiler/libc/sqlite3/api/*.mlx
# The host's test program, its file in brixOS's /temporary (/tmp is the
# Linux layer's name for it).
sed 's|/tmp/mlxcc-libc-test.txt|/temporary/mlxcc-libc-test.txt|' compiler/cc/tests/libc.c > "$work/libc.c"
"$cc" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/ctest" "$work/libc.c" 2> "$work/cc.err" || fail "mlx-cc: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" -I"$work/include" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/cpthread" tests/threads/libc_pthreads_brixos.c 2> "$work/cc.err" || fail "mlx-cc pthread test: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" -I"$work/include" -nostdlib++ --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/cppthread" tests/threads/libc_pthreads_brixos.cpp 2> "$work/cc.err" || fail "mlx-cc C++ pthread test: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" -I"$work/include" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/cthreadctl" tests/threads/libc_thread_control_brixos.c 2> "$work/cc.err" || fail "mlx-cc thread control test: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/cupcall" tests/threads/libc_upcall_plugin_brixos.c "$work/libupcallplugin.so" 2> "$work/cc.err" || fail "mlx-cc upcall plugin test: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/carena" tests/threads/libc_plugin_arena_brixos.c "$work/libarenaplugin.so" "$work/libswitchplugin.so" 2> "$work/cc.err" || fail "mlx-cc plugin arena test: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/cguard" tests/threads/libc_guard_brixos.c 2> "$work/cc.err" || fail "mlx-cc guard test: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" -I"$work/include" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/cguardreuse" tests/threads/libc_guard_reuse_brixos.c 2> "$work/cc.err" || fail "mlx-cc guard after reuse test: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" -I"$work/include" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/csignals" tests/threads/libc_signals_brixos.c 2> "$work/cc.err" || fail "mlx-cc signals test: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/csigcalls" tests/threads/libc_signal_calls_brixos.c 2> "$work/cc.err" || fail "mlx-cc signal calls test: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/cnonblock" tests/threads/libc_nonblocking_brixos.c 2> "$work/cc.err" || fail "mlx-cc non-blocking test: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/cdescriptors" tests/threads/libc_descriptors_brixos.c 2> "$work/cc.err" || fail "mlx-cc descriptors test: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/cprotect" tests/threads/libc_protection_brixos.c 2> "$work/cc.err" || fail "mlx-cc protection test: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/cvector" tests/threads/libc_vector_state_brixos.c 2> "$work/cc.err" || fail "mlx-cc vector state test: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/cclocks" compiler/cc/tests/clocks.c 2> "$work/cc.err" || fail "mlx-cc clocks test: $(head -3 "$work/cc.err")" "$work/cc.err"
{
    printf '#include <pthread.h>\n#include <errno.h>\n#include <stdint.h>\n#include <stdio.h>\n#include <unistd.h>\n'
    printf 'static void section(const char *name) { printf("== %%s\\n", name); }\n'
    awk '/^static pthread_mutex_t counter_lock / {copy=1} /^static volatile sig_atomic_t signaled/ {copy=0} copy {print}' tools/mlxlibc_check.c
    printf 'int main(void) { check_pthread(); return 0; }\n'
} > "$work/pthread-check.c"
"$cc" -I"$work/include" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/cpthreadcheck" "$work/pthread-check.c" 2> "$work/cc.err" || fail "mlx-cc pthread comparison: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" -I"$work/zlib" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/czlibmath" tests/brix_libraries/zlib_math.c -L"$work/lib" -l:libmlxz.so.1 -lm 2> "$work/cc.err" || fail "mlx-cc zlib and libm test: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" -I"$work/sqlite3" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/csqlite" tests/brix_libraries/sqlite_threads.c -L"$work/lib" -l:libmlxsqlite3.so.0 2> "$work/cc.err" || fail "mlx-cc sqlite3 test: $(head -3 "$work/cc.err")" "$work/cc.err"
# Thirty libraries of one function each, and a program that adds them up.
mkdir -p "$work/many"
many_images=()
{
    for k in $(seq 30); do printf 'int many%d(void);\n' "$k"; done
    printf '#include <stdio.h>\nint main(void) { int sum = 0;\n'
    for k in $(seq 30); do printf 'sum += many%d();\n' "$k"; done
    printf 'printf("thirty libraries add up to %%d\\n", sum); return 0; }\n'
} > "$work/many/main.c"
for k in $(seq 30); do
    printf 'pub export fn many%d() -> i32 { return %d }\n' "$k" "$k" > "$work/many/many$k.mlx"
    "$compiler" --quiet $brix --plugin --stack-arena --soname=libmany$k.so "$work/many/many$k.mlx" -o "$work/many/libmany$k.so"
    many_images+=("libmany$k.so=$work/many/libmany$k.so")
done
"$cc" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/cmany" "$work/many/main.c" "$work"/many/libmany*.so 2> "$work/cc.err" || fail "mlx-cc thirty libraries: $(head -3 "$work/cc.err")" "$work/cc.err"
"$cc" -fexceptions --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/cppruntime" tests/brix_libraries/cpp_runtime.cpp -lmlxcpp 2> "$work/cc.err" || fail "mlx-cc C++ runtime test: $(head -3 "$work/cc.err")" "$work/cc.err"
readelf -dW "$work/czlibmath" > "$work/czlibmath.dynamic"
needed=$(sed -n 's/.*(NEEDED) *Shared library: \[\(.*\)\]$/\1/p' "$work/czlibmath.dynamic" | tr '\n' ' ')
[[ "$needed" == "libc.so.6 libmlxz.so.1 libm.so.6 " ]] || fail "zlib_math.c's program needs $needed, not libc.so.6 libmlxz.so.1 libm.so.6 by soname" "$work/czlibmath.dynamic"
for library in libmlxz.so.1 libm.so.6 libmlxsqlite3.so.0; do
    readelf -dW "$work/lib/$library" > "$work/$library.dynamic"
    grep -q "Library soname: \[$library\]" "$work/$library.dynamic" || fail "$library for brixOS has another soname" "$work/$library.dynamic"
done
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "cat=$work/cat" "libmlxc.so.1=$work/libmlxc.so.1" "ctest=$work/ctest" "libcfutex=$work/libcfutex" "cpthread=$work/cpthread" "cguard=$work/cguard" "cguardreuse=$work/cguardreuse" "cpthreadcheck=$work/cpthreadcheck" "cppthread=$work/cppthread" "cthreadctl=$work/cthreadctl" "threadtest=$work/threadtest" "sysinfo=$work/sysinfo" \
    "libmlxz.so.1=$work/lib/libmlxz.so.1" "libm.so.6=$work/lib/libm.so.6" "czlibmath=$work/czlibmath" "cppruntime=$work/cppruntime" \
    "libmlxsqlite3.so.0=$work/lib/libmlxsqlite3.so.0" "csqlite=$work/csqlite" "cmany=$work/cmany" "${many_images[@]}" \
    "cupcall=$work/cupcall" "libupcallplugin.so=$work/libupcallplugin.so" "libupcalldl.so=$work/libupcalldl.so" "csignals=$work/csignals" "csigcalls=$work/csigcalls" "cnonblock=$work/cnonblock" "cdescriptors=$work/cdescriptors" "cprotect=$work/cprotect" "cvector=$work/cvector" "cclocks=$work/cclocks" \
    "carena=$work/carena" "libarenaplugin.so=$work/libarenaplugin.so" "libswitchplugin.so=$work/libswitchplugin.so"
echo "ok   the kernel, flux, mlxlibc for brixOS, a C program mlx-cc built on it, and a boot image build"

rm -f "$work/input"
mkfifo "$work/input"
: > "$work/serial.txt"
qemu-system-x86_64 -m 256M -smp "${BRIX_LIBC_SMP:-1}" -display none -monitor none -no-reboot -cpu max \
    -serial stdio -kernel "$work/brix.img" < "$work/input" > "$work/serial.txt" 2>&1 &
qemu_pid=$!
exec 3> "$work/input"

# The serial output with the line editor's redraws taken out.
output() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
# Waits (up to $3 tenths of a second, default 30 s) until the output has
# $2 (default 1) lines matching $1.
wait_for() {
    local tries=0 want=${2:-1} limit=${3:-300}
    while (( $(output | grep -c -- "$1" || true) < want )); do
        (( tries++ < limit )) || fail "no \"$1\" (x$want) on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}
prompts=0
# Runs the command line $2 at the next prompt as the case $1 (for up to
# $3 tenths of a second, default 30 s): what it printed goes to
# $work/$1.out (its exit status as the last line).
run() {
    prompts=$((prompts + 1))
    wait_for '^root@brix:[^#]*# $' "$prompts"
    printf '%s\r' "echo @@ $1; $2; echo exit \$?; echo @@ $1 ended" >&3
    wait_for "^@@ $1 ended\$" 1 "${3:-300}"
    output | sed -n "/^@@ $1\$/,/^@@ $1 ended/p" | sed '1d;$d' | grep -v '^$' | grep -v '^root@brix' > "$work/$1.out"
}
expected() { sed "s/^argc 2 arg\$/argc 2 $1/" compiler/cc/tests/libc.expected; }

wait_for '^brixOS: kernel at 0x200000'

# (Through a pipe, as on the host: stdout fully buffered, so the write(2)
# of "direct" comes before what printf kept.)
run interpreter "ctest one | cat"
expected one > "$work/interpreter.expected"
diff "$work/interpreter.expected" "$work/interpreter.out" > "$work/interpreter.diff" || fail "the program with libmlxc.so.1 as its interpreter prints otherwise (< expected, > brixOS): $(cat "$work/interpreter.diff")"
echo "ok   a C program naming /system/programs/libmlxc.so.1 as its interpreter starts on it (the kernel loads both) and prints what it does on the host"

run direct "libmlxc.so.1 /system/programs/ctest two | cat"
expected two > "$work/direct.expected"
diff "$work/direct.expected" "$work/direct.out" > "$work/direct.diff" || fail "libmlxc.so.1 PROGRAM prints otherwise (< expected, > brixOS): $(cat "$work/direct.diff")"
echo "ok   libmlxc.so.1 run as a program (a shared object the kernel loads) maps the C program itself and runs it"

run futex "libcfutex"
grep -qx 'exit 13' "$work/futex.out" || fail "libc futex wait/wake or timeout failed" "$work/futex.out"
echo "ok   libc futex waits and wakes on native brixOS, including deadlines and private flags"

run pthread "cpthread ${BRIX_LIBC_SMP:-1}"
grep -qx 'native pthreads ok' "$work/pthread.out" && grep -qx 'exit 0' "$work/pthread.out" || fail "native pthreads" "$work/pthread.out"
echo "ok   native pthreads: four threads, errno, mutexes, heap and files; gettid is the pid on the main thread, tgkill takes thread ids back, and the main thread's stack is the kernel's 8 MiB window; a mutex that inherits is held by the thread its word names and handed over by the kernel"

run exitgroup "cpthread exitgroup"
grep -qx 'exit 47' "$work/exitgroup.out" || fail "_exit from a pthread did not end the process" "$work/exitgroup.out"
echo "ok   pthread_exit ends one thread and _exit ends the process"

run cppthread "cppthread"
grep -qx 'C++ pthreads ok' "$work/cppthread.out" && grep -qx 'exit 0' "$work/cppthread.out" || fail "C++ pthreads" "$work/cppthread.out"
echo "ok   C++ calls pthreads through the C ABI"

run pthreadcheck "cpthreadcheck"
printf '== pthread\n20006 20026426 7 0\n9 1\n7 7 100\nserial 1\n0 1 0 1 | 0 0 1 0 | 1\nexit 0\n' > "$work/pthreadcheck.expected"
diff "$work/pthreadcheck.expected" "$work/pthreadcheck.out" > "$work/pthreadcheck.diff" || fail "pthread comparison differs: $(cat "$work/pthreadcheck.diff")" "$work/pthreadcheck.out"
echo "ok   mlxlibc_check.c pthread section matches the host"

run upcallsignal "cupcall signal"
printf 'C handler ran 2\nexit 0\n' > "$work/upcallsignal.expected"
diff "$work/upcallsignal.expected" "$work/upcallsignal.out" > "$work/upcallsignal.diff" || fail "a C SIGUSR1 handler beside a plugin of Mlx that installed std.crash: $(cat "$work/upcallsignal.diff")" "$work/upcallsignal.out"
echo "ok   a plugin of Mlx registers in mlxlibc's one table of upcall handlers: the C program's SIGUSR1 handler set after the plugin's init runs, and the plugin sees it"

# A crash report read whole: the reason ($3) once, then only its own
# lines (the registers, "while ...", the thread, the frames "  at ..."
# and "  from ...", and the C program's build id after them, once) up to
# flux's line of the signal and the exit status:
# nothing failed while it was made ("the report failed naming the
# frames ...": a fault in the handler), no line of another's in it.
whole_report() {
    local out=$1 what=$2
    ! grep -q 'failed' "$out" || fail "$what: the report failed: $(grep 'failed' "$out")" "$out"
    awk -v reason="$3" '
        found && /^(flux: ended by signal [0-9]+|exit [0-9]+)$/ { done = 1; next }
        found && !done && /^  [^ ]+ build-id [0-9a-f]+( \(its frames named from the twin with symbols: mlx-name-frames REPORT\))?$/ { ids++; next }
        found && !done && !/^  (at|from|registers|while|on thread) [^ ]/ { bad = bad $0 "\n" }
        $0 ~ reason { found++ }
        END { if (found != 1 || !done || bad != "" || ids != 1) { printf "%s", bad; if (ids != 1) print "(" (ids + 0) " build id lines, not the C program\047s one)"; exit 1 } }
    ' "$out" > "$work/report.bad" || fail "$what: the report is not its reason and its lines: $(cat "$work/report.bad")" "$out"
    grep -q '^  at ' "$out" || fail "$what: the report has no frame" "$out"
}

run upcallfault "cupcall fault"
grep -qx 'exit 139' "$work/upcallfault.out" || fail "a fault in the plugin did not end the program with 139" "$work/upcallfault.out"
[[ $(grep -c 'crashed: segmentation fault touching 0x0$' "$work/upcallfault.out" || true) == 1 ]] || fail "a fault in the plugin is not reported exactly once" "$work/upcallfault.out"
grep -q '^cupcall: crashed: segmentation fault touching 0x0$' "$work/upcallfault.out" || fail "the plugin's fault is not reported by the program's name" "$work/upcallfault.out"
grep -q '^  at tests/threads/libc_upcall_plugin_brixos\.mlx:[0-9]*:upcall_plugin_fault+0x' "$work/upcallfault.out" || fail "the plugin's fault is not placed in its function (the loader's libraries among the report's mappings)" "$work/upcallfault.out"
whole_report "$work/upcallfault.out" "a fault in the plugin" 'crashed: segmentation fault touching 0x0$'
grep -q '^  from main+0x[0-9a-f]*' "$work/upcallfault.out" || fail "a fault in the plugin: the report does not name the C program's main" "$work/upcallfault.out"
echo "ok   a store through address 0 in the plugin is reported once (its std.crash in mlxlibc's table), named in the plugin's function, the report whole, and ends the program with 139"

run upcallchain "cupcall chain"
grep -qx 'exit 139' "$work/upcallchain.out" || fail "a C fault handler that puts SIG_DFL back over the plugin's std.crash: the program did not end with 139" "$work/upcallchain.out"
[[ $(grep -c '^C fault handler ran$' "$work/upcallchain.out" || true) == 1 ]] || fail "the C fault handler did not run exactly once" "$work/upcallchain.out"
[[ $(grep -c 'crashed: segmentation fault touching 0x0$' "$work/upcallchain.out" || true) == 1 ]] || fail "the fault given back by the C handler's SIG_DFL is not reported exactly once (the plugin's std.crash)" "$work/upcallchain.out"
whole_report "$work/upcallchain.out" "a fault given back by a C handler" 'crashed: segmentation fault touching 0x0$'
echo "ok   SIG_DFL for a signal C never handled leaves the plugin's std.crash; a C fault handler that puts its SIG_DFL back and returns faults again into it, reported once and whole"

run upcalldl "cupcall dl"
printf 'C handlers first: wake 1 SIGUSR1 1 SIGUSR2 1\nclosed: wake 0 SIGUSR1 1\nclosed, SIG_DFL: user handled 0\nopened again: user handled 1\nplugin first: wake 1 SIGUSR1 1 SIGUSR2 1\nclosed again, SIG_DFL: user handled 0\nexit 0\n' > "$work/upcalldl.expected"
diff "$work/upcalldl.expected" "$work/upcalldl.out" > "$work/upcalldl.diff" || fail "a plugin registered for the user event as std.live's wake is, beside C's SIGUSR1 and SIGUSR2 handlers, and its dlclose: $(cat "$work/upcalldl.diff")" "$work/upcalldl.out"
echo "ok   a user event that is no signal (std.live's wake by the bus) reaches the plugin registered for it, SIGUSR1 and SIGUSR2 the C program's handlers, whichever came first; dlclose takes the plugin out of the table, dlopen puts it back"

# (Up to 2 minutes: 400 MiB of pages made and given back under TCG.)
run pluginarena "carena" 1200
printf 'plugin arenas ok\nexit 0\n' > "$work/pluginarena.expected"
diff "$work/pluginarena.expected" "$work/pluginarena.out" > "$work/pluginarena.diff" || fail "plugins of Mlx without --stack-arena (each export's arena mapped for its call): $(cat "$work/pluginarena.diff")" "$work/pluginarena.out"
echo "ok   plugins of Mlx without --stack-arena map each export's arena by memory_map and unmap it by memory_unmap: 400 calls writing 1 MiB of a fresh arena (more than the machine has) and 2000 of an export that switches inside its arena"

run threadcontrol "cthreadctl ${BRIX_LIBC_SMP:-1}"
printf 'sets ok\nthreads ok\nnames ok\nclocks ok\nthread control ok\nexit 0\n' > "$work/threadcontrol.expected"
diff "$work/threadcontrol.expected" "$work/threadcontrol.out" > "$work/threadcontrol.diff" || fail "a thread's control through the C library: $(cat "$work/threadcontrol.diff")" "$work/threadcontrol.out"
echo "ok   a thread's set of processors, its name and its clock through the C library, on thread_set and thread_get"

# threadtest starts the C program with three named threads, lists them
# (thread_list) and has sysinfo say them.
run threadlist "threadtest 100 clist"
grep -qx "ok   clist: the list has a C program's threads with their names" "$work/threadlist.out" && grep -qx 'threadtest: 0 failures' "$work/threadlist.out" || fail "the list of a C program's threads" "$work/threadlist.out"
grep -qx 'threads: 3' "$work/threadlist.out" || fail "sysinfo threads does not count the C program's three threads" "$work/threadlist.out"
grep -qE '^process [0-9]+ thread [0-9]+ "c-main": blocked on a word at 0x[0-9a-f]+, last on processor [0-9]+, [0-9]+\.[0-9]{3} s, [0-9]+ cycles in user mode, first thread, takes the events$' "$work/threadlist.out" || fail "sysinfo threads does not say the C program's first thread" "$work/threadlist.out"
for worker in c-worker-0 c-worker-1; do
    grep -qE "^process [0-9]+ thread [0-9]+ \"$worker\": blocked on a word at 0x[0-9a-f]+, last on processor [0-9]+, [0-9]+\\.[0-9]{3} s, [0-9]+ cycles in user mode\$" "$work/threadlist.out" || fail "sysinfo threads does not say the C program's thread $worker" "$work/threadlist.out"
done
echo "ok   the system's list of threads has a C program's threads with their names"

run guard "cguard"
grep -qx 'pthread stack guard ok' "$work/guard.out" && grep -qx 'exit 0' "$work/guard.out" || fail "pthread stack overflow and guard" "$work/guard.out"
echo "ok   a pthread stack overflow faults in its guard without writing below it"

run guardreuse "cguardreuse"
grep -qx 'pthread guards after reuse ok' "$work/guardreuse.out" && grep -qx 'exit 0' "$work/guardreuse.out" || fail "a pthread's guard after its process's addresses were handed out again" "$work/guardreuse.out"
grep -qE '^mappings placed where one had been: [1-9][0-9]* of 4500$' "$work/guardreuse.out" || fail "no mapping was placed where one had been" "$work/guardreuse.out"
grep -qE '^stacks placed where one had been: [1-9][0-9]* of 200$' "$work/guardreuse.out" || fail "no stack was placed where one had been" "$work/guardreuse.out"
echo "ok   after heavy reuse of addresses ($(sed -n 's/^mappings placed where one had been: //p' "$work/guardreuse.out") mappings, $(sed -n 's/^stacks placed where one had been: //p' "$work/guardreuse.out") stacks where one had been) a pthread stack overflow still faults in its guard, the thread beside it is intact, and MAP_FIXED alone replaces a guard"

run zlibmath "czlibmath"
printf 'zlib round trip: 2486 bytes, packed smaller: 1\ncrc32 7abd6fff\nsin(0.5) 0.479425538604 cos(0.5) 0.877582561890\nsin(2) 0.909297426826 cos(2) -0.416146836547\nsin^2 + cos^2 = 1.000000000000\nzlib and libm ok\nexit 0\n' > "$work/zlibmath.expected"
diff "$work/zlibmath.expected" "$work/zlibmath.out" > "$work/zlibmath.diff" || fail "a C program on libmlxz.so.1 and libm.so.6 for brixOS (< expected, > brixOS): $(cat "$work/zlibmath.diff")" "$work/zlibmath.out"
echo "ok   a C program linked by soname with libmlxz.so.1 and libm.so.6 for brixOS: zlib's round trip and crc32, libm's sin and cos as on the host"

run many "cmany"
printf 'thirty libraries add up to 465\nexit 0\n' > "$work/many.expected"
diff "$work/many.expected" "$work/many.out" > "$work/many.diff" || fail "a C program that needs thirty libraries (< expected, > brixOS): $(cat "$work/many.diff")" "$work/many.out"
echo "ok   a C program that needs thirty libraries starts: the loader opens them within its value arena"

run sqlite "csqlite"
printf 'shared connection failures 0\n0|50|1225\n1|50|1225\n2|50|1225\n3|50|1225\nok\nsqlite3 ok\nexit 0\n' > "$work/sqlite.expected"
diff "$work/sqlite.expected" "$work/sqlite.out" > "$work/sqlite.diff" || fail "a C program on libmlxsqlite3.so.0 for brixOS (< expected, > brixOS): $(cat "$work/sqlite.diff")" "$work/sqlite.out"
echo "ok   a C program linked by soname with libmlxsqlite3.so.0 for brixOS: one connection shared by four threads, SQLite's counts, the database intact"

run cppruntime "cppruntime"
printf 'caught deep 42\ncaught a string\nmain'"'"'s thread_local 5\nthe threads'"'"' sum 226\nC++ runtime ok\nexit 0\n' > "$work/cppruntime.expected"
diff "$work/cppruntime.expected" "$work/cppruntime.out" > "$work/cppruntime.diff" || fail "a C++ program with mlxlibcpp on brixOS (< expected, > brixOS): $(cat "$work/cppruntime.diff")" "$work/cppruntime.out"
echo "ok   C++ with mlxlibcpp on brixOS: exceptions through several frames and on threads, std::thread, a thread_local per thread"

# (Up to 10 minutes: thousands of cycles under TCG.)
run signals "csignals ${BRIX_LIBC_SIGNAL_CYCLES:-4000}" 6000
printf 'suspend and resume: busy thread ok\nSIGUSR1 and SIGUSR2 apart ok\nsuspend and resume: thread in a futex ok\na futex wait interrupted ok\nmasks per thread, sigpending and sigsuspend ok\nsuspend and resume: main thread ok\nsignals ok\nexit 0\n' > "$work/signals.expected"
diff "$work/signals.expected" "$work/signals.out" > "$work/signals.diff" || fail "signals to one thread: $(cat "$work/signals.diff")" "$work/signals.out"
echo "ok   signals to one thread: ${BRIX_LIBC_SIGNAL_CYCLES:-4000} suspend and resume cycles (WTF's) of a busy thread, $(( ${BRIX_LIBC_SIGNAL_CYCLES:-4000} / 2 )) of one in a futex and $(( ${BRIX_LIBC_SIGNAL_CYCLES:-4000} / 4 + 1 )) of the main thread, each handler on the target's stack; SIGUSR1 and SIGUSR2 apart; EINTR without SA_RESTART; masks, sigpending and sigsuspend per thread"

run signalcalls "csigcalls"
printf 'a blocked signal does not end a read ok\nan ignored signal does not end a read ok\nSA_RESTART makes a read anew ok\na blocked signal does not end a futex wait ok\nan ignored signal does not end a futex wait ok\nSA_RESTART makes a futex wait anew ok\nSA_RESTART makes a wait for a child anew ok\na wait for a child through a handler without SA_RESTART says EINTR ok\na handler that forks returns in the child ok\na child'"'"'s end by a signal says the signal ok\na processor'"'"'s fault comes to its own signal'"'"'s handler ok\nsignal calls ok\nexit 0\n' > "$work/signalcalls.expected"
diff "$work/signalcalls.expected" "$work/signalcalls.out" > "$work/signalcalls.diff" || fail "what a signal does to a call and a process: $(cat "$work/signalcalls.diff")" "$work/signalcalls.out"
echo "ok   a read and a futex wait go on through a blocked or ignored signal and after an SA_RESTART handler, a wait for a child after one (EINTR without SA_RESTART); a handler that forks returns in the child; a child ended by SIGUSR2, abort or SIGTERM is said ended by it; ud2, a division by zero and int3 reach the SIGILL, SIGFPE and SIGTRAP handlers, kill of SIGBUS its handler as a sent signal"

run segvreport "csigcalls fpe-segv"
grep -qx 'exit 139' "$work/segvreport.out" || fail "a store through address 0 beside a SIGFPE handler did not end the program with 139" "$work/segvreport.out"
[[ $(grep -c 'crashed: segmentation fault touching 0x0$' "$work/segvreport.out" || true) == 1 ]] || fail "a store through address 0 beside a SIGFPE handler (the fault event's) is not the C library's crash report, once" "$work/segvreport.out"
grep -q '^csigcalls: crashed: segmentation fault touching 0x0$' "$work/segvreport.out" || fail "the crash report beside a SIGFPE handler does not name the program" "$work/segvreport.out"
whole_report "$work/segvreport.out" "a fault beside a SIGFPE handler" 'crashed: segmentation fault touching 0x0$'
echo "ok   a SIGFPE handler takes the fault event, and a store through address 0 (SIGSEGV, no handler) is still the C library's crash report, whole"

run nonblocking "cnonblock"
printf 'F_SETFL O_NONBLOCK on a pipe: EAGAIN, the byte, EAGAIN, the end ok\npipe2 O_NONBLOCK: a full pipe says EAGAIN, its bytes read back ok\nF_SETFL without O_NONBLOCK: the read waits ok\ndup, FIONBIO, SOCK_NONBLOCK and MSG_DONTWAIT ok\na file opened O_NONBLOCK reads ok\nnon-blocking ok\nexit 0\n' > "$work/nonblocking.expected"
diff "$work/nonblocking.expected" "$work/nonblocking.out" > "$work/nonblocking.diff" || fail "non-blocking descriptors: $(cat "$work/nonblocking.diff")" "$work/nonblocking.out"
echo "ok   non-blocking descriptors: a pipe by F_SETFL and by pipe2, socketpair, FIONBIO, MSG_DONTWAIT and a copy say EAGAIN where a read or write would wait; F_SETFL 0 waits again; a file reads"

run descriptors "cdescriptors"
printf '500 opens, each a higher descriptor; a read through one past 255 ok\npipe2 O_NONBLOCK past descriptor 500: EAGAIN, a byte ok\ndup2 to descriptor 3000, to itself, past the table ok\na closed descriptor'"'"'s dup2, F_GETFD and F_GETFL, dup3 to itself ok\nF_DUPFD from 700, the copies below given back ok\npoll of 100 descriptors: none, the last, one that comes, a closed one ok\npoll with an entry of -1, a state nobody asked for ok\nselect of 99 descriptors past the first 500, of a closed one ok\nfopen, opendir and mmap past descriptor 500 ok\na program given descriptor 3000, its close_range ok\nRLIMIT_NOFILE, close_range over all of them ok\ndescriptors ok\nexit 0\n' > "$work/descriptors.expected"
diff "$work/descriptors.expected" "$work/descriptors.out" > "$work/descriptors.diff" || fail "descriptors beyond the first 64: $(cat "$work/descriptors.diff")" "$work/descriptors.out"
echo "ok   descriptors beyond the first 64: 500 opens, pipe2's O_NONBLOCK there, dup2 to descriptor 3000 and past the table, F_DUPFD from 700, RLIMIT_NOFILE, close_range (after an execve too); poll and select of 100 of them, with a closed one, an entry of -1 and a state nobody asked for; fopen, opendir and mmap there; EBADF for a closed one's dup2, F_GETFD and F_GETFL"

run protection "cprotect" 1200
printf 'mprotect PROT_NONE in a mapping: a touch faults at its address, the rest keeps its bytes ok
mmap PROT_NONE: a reservation, mprotect maps its pages, its end still faults ok
MADV_DONTNEED leaves a reserved range reserved, gives back an accessible one'"'"'s pages ok
a MAP_FIXED mapping inside a reservation keeps its bytes through mprotect ok
mprotect between other protections keeps a mapping'"'"'s bytes ok
fork while another thread changes protections: each child maps and protects ok
protection ok
exit 0
' > "$work/protection.expected"
diff "$work/protection.expected" "$work/protection.out" > "$work/protection.diff" || fail "PROT_NONE: $(cat "$work/protection.diff")" "$work/protection.out"
echo "ok   PROT_NONE: mmap's and mprotect's are reservations that fault at the address touched, mprotect maps them again, MADV_DONTNEED keeps them, MAP_FIXED and a JIT's protections keep their bytes, a fork's child maps while another thread protected"

run vector "cvector" 3000
grep -q '^brixOS: x87, SSE and AVX state by XSAVE, ' <(output) || fail "the kernel did not keep the vector state by XSAVE on -cpu max"
grep -qE '^XSAVE: XCR0 0x[0-9a-f]+, [0-9]+ bytes of state, UC_FP_XSTATE and the software bytes in fpregs$' "$work/vector.out" && grep -qE '^6 threads kept their YMM registers through 400 rounds each of spins and sleeps and [0-9]+ signals \([1-9][0-9]* inside the vector code' "$work/vector.out" && grep -qx 'vector state ok' "$work/vector.out" && grep -qx 'exit 0' "$work/vector.out" || fail "a C program's YMM registers through switches, sleeps and signals" "$work/vector.out"
echo "ok   a C program's six pthreads keep YMM0 to YMM15 through spins, sleeps and signals; fpregs is Linux's XSAVE fpstate ($(sed -n 's/^6 threads kept their YMM registers through 400 rounds each of spins and sleeps and //p' "$work/vector.out"))"

# compiler/cc/tests/clocks.c, which prints the same on the host.
run clocks "cclocks"
diff compiler/cc/tests/clocks.expected "$work/clocks.out" > "$work/clocks.diff" || fail "clocks by id and clock_nanosleep (< expected, > brixOS): $(cat "$work/clocks.diff")" "$work/clocks.out"
echo "ok   clocks by id: the wall clocks read the time of day, an unknown id is EINVAL; clock_nanosleep sleeps to a TIMER_ABSTIME deadline; as on the host"

run log "cat /devices/klog"
grep -E '^linux call: (ctest|libmlxc\.so\.1|libcfutex|cpthread|cguard|cguardreuse|cpthreadcheck|cppthread|cthreadctl|threadtest|sysinfo|czlibmath|csqlite|cppruntime|cupcall|carena|csignals|csigcalls|cnonblock|cdescriptors|cprotect|cvector|cclocks) ' "$work/log.out" > "$work/linux_calls" && fail "the C library or the program used the Linux layer: $(cat "$work/linux_calls")" "$work/log.out"
grep -q '^brixOS: kernel at 0x200000' "$work/log.out" || fail "the kernel's log was not read" "$work/log.out"
echo "ok   neither mlxlibc nor the program made a call of the Linux layer"

# A processor without XSAVE (qemu64): FXSAVE's 512 bytes in fpregs.
exec 3>&-
kill "$qemu_pid" 2> /dev/null || true
wait "$qemu_pid" 2> /dev/null || true
qemu_pid=
rm -f "$work/input"
mkfifo "$work/input"
: > "$work/serial.txt"
qemu-system-x86_64 -m 256M -smp 2 -display none -monitor none -no-reboot -cpu qemu64 \
    -serial stdio -kernel "$work/brix.img" < "$work/input" > "$work/serial.txt" 2>&1 &
qemu_pid=$!
exec 3> "$work/input"
prompts=0
wait_for '^brixOS: x87 and SSE state by FXSAVE (no XSAVE), 512 bytes a thread$' 1 600
run fxsave "cvector" 3000
grep -qx 'FXSAVE: 512 bytes of state in fpregs' "$work/fxsave.out" && grep -qE '^6 threads kept their XMM registers through 400 rounds each of spins and sleeps and [0-9]+ signals \([1-9][0-9]* inside the vector code' "$work/fxsave.out" && grep -qx 'vector state ok' "$work/fxsave.out" && grep -qx 'exit 0' "$work/fxsave.out" || fail "qemu64 (no XSAVE): a C program's XMM registers through switches, sleeps and signals" "$work/fxsave.out"
echo "ok   qemu64 (no XSAVE): the kernel keeps x87 and SSE by FXSAVE; a C program's pthreads keep XMM0 to XMM15, fpregs holds FXSAVE's 512 bytes"

printf 'exit\r' >&3
echo "PASS mlxlibc on brixOS: C programs on the native interface, through PT_INTERP and run directly"
