#!/usr/bin/env bash
# Runs the foreign-function (extern "c" / export fn) tests with the
# self-hosted compiler. They produce dynamically linked executables and need
# the system's glibc dynamic linker.
#
#   tests/run_foreign.sh [compiler]     (default: mlx-out/bin/compiler/mlx4,
#                                        then zig-out/bin/mlx1)
#
# Every test exits 13 on success. Run from any directory.
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-}}
if [[ -z "$compiler" ]]; then
    for candidate in mlx-out/bin/compiler/mlx4 zig-out/bin/mlx1; do
        if [[ -x "$candidate" ]]; then compiler=$candidate; break; fi
    done
fi
if [[ -z "$compiler" || ! -x "$compiler" ]]; then
    echo "run_foreign.sh: no Mlx compiler found (./mlx makes one)" >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0
for test in tests/247_*.mlx; do
    if ! "$compiler" --quiet "$test" -o "$work/test" 2> "$work/errors"; then
        echo "FAIL (compile) $test"
        cat "$work/errors"
        failures=$((failures + 1))
        continue
    fi
    set +e
    timeout 20 "$work/test" > "$work/output" 2>&1
    status=$?
    set -e
    if [[ $status -ne 13 ]]; then
        echo "FAIL (exit $status) $test"
        cat "$work/output"
        failures=$((failures + 1))
    else
        echo "ok   $test"
    fi
done

# A shared object (--shared): ET_DYN, loaded twice (two copies) by the test.
if "$compiler" --quiet --shared tests/support/shared_object_library.mlx -o "$work/libshared.so" 2> "$work/errors" \
    && "$compiler" --quiet tests/271_shared_object_runtime.mlx -o "$work/test" 2>> "$work/errors"; then
    cp "$work/libshared.so" "$work/libshared-copy.so"
    set +e
    timeout 20 "$work/test" "$work/libshared.so" "$work/libshared-copy.so" > "$work/output" 2>&1
    status=$?
    set -e
    if [[ "$(od -An -tx1 -j16 -N2 "$work/libshared.so" | tr -d ' ')" != "0300" ]]; then
        echo "FAIL --shared did not write an ET_DYN object"
        failures=$((failures + 1))
    elif [[ $status -ne 13 ]]; then
        echo "FAIL (exit $status) tests/271_shared_object_runtime.mlx"
        cat "$work/output"
        failures=$((failures + 1))
    else
        echo "ok   tests/271_shared_object_runtime.mlx"
    fi
else
    echo "FAIL (compile) tests/271_shared_object_runtime.mlx"
    cat "$work/errors"
    failures=$((failures + 1))
fi

# A plugin (--plugin): a shared object a C host loads (python3's ctypes),
# called on four threads at once, many times: each call has an arena of its
# own, given back on return (the process does not grow).
if ! command -v python3 > /dev/null; then
    echo "skip --plugin (no python3)"
elif "$compiler" --quiet --plugin tests/support/plugin_library.mlx -o "$work/libplugin.so" 2> "$work/errors"; then
    if python3 - "$work/libplugin.so" > "$work/output" 2>&1 <<'PY'
import ctypes, sys, threading
library = ctypes.CDLL(sys.argv[1])
library.mlx_plugin_sum.restype = ctypes.c_int64
library.mlx_plugin_sum.argtypes = [ctypes.c_int64]
library.mlx_plugin_twice.restype = ctypes.c_int64
library.mlx_plugin_twice.argtypes = [ctypes.c_int64]
def resident():
    return int(open('/proc/self/statm').read().split()[1])
failures = []
def work():
    for _ in range(2000):
        if library.mlx_plugin_sum(1000) != 4 * 999 * 1000 // 2:
            failures.append('sum')
        if library.mlx_plugin_twice(21) != 42:
            failures.append('twice')
before = resident()
threads = [threading.Thread(target=work) for _ in range(4)]
for thread in threads: thread.start()
for thread in threads: thread.join()
grown = resident() - before
assert not failures, failures[:3]
assert grown < 4096, grown
# An exported constant is a data symbol: read where C reads a global, and
# writable (the plugin reads the word back through the dynamic linker).
level = ctypes.c_uint32.in_dll(library, "mlx_plugin_level")
assert level.value == 7, level.value
library.mlx_plugin_level_now.restype = ctypes.c_uint32
library.mlx_plugin_level_now.argtypes = []
assert library.mlx_plugin_level_now() == 7
level.value = 9
assert library.mlx_plugin_level_now() == 9, library.mlx_plugin_level_now()
# An exported global (`export var`): one word, read and written by the
# plugin's own code and by the host.
library.mlx_plugin_count.restype = ctypes.c_uint64
library.mlx_plugin_count.argtypes = []
library.mlx_plugin_private_calls.restype = ctypes.c_uint64
library.mlx_plugin_private_calls.argtypes = []
calls = ctypes.c_uint64.in_dll(library, "mlx_plugin_calls")
assert calls.value == 0, calls.value
assert library.mlx_plugin_count() == 1
assert calls.value == 1, calls.value
calls.value = 40
assert library.mlx_plugin_count() == 41
assert calls.value == 41, calls.value
assert library.mlx_plugin_private_calls() == 2
PY
    then
        if command -v readelf > /dev/null && ! readelf --dyn-syms "$work/libplugin.so" | to_end grep -q "OBJECT.*mlx_plugin_level"; then
            echo "FAIL --plugin: mlx_plugin_level is not an OBJECT symbol"
            readelf --dyn-syms "$work/libplugin.so"
            failures=$((failures + 1))
        fi
        if command -v readelf > /dev/null && ! readelf --dyn-syms "$work/libplugin.so" | to_end grep -q " 8 OBJECT.*mlx_plugin_calls"; then
            echo "FAIL --plugin: mlx_plugin_calls is not an 8-byte OBJECT symbol"
            readelf --dyn-syms "$work/libplugin.so"
            failures=$((failures + 1))
        fi
        echo "ok   --plugin: a C host calls its exports on four threads, each call on its own arena; export const and export var are its data symbols"
    else
        echo "FAIL --plugin"
        cat "$work/output"
        failures=$((failures + 1))
    fi
else
    echo "FAIL (compile) tests/support/plugin_library.mlx"
    cat "$work/errors"
    failures=$((failures + 1))
fi

# Which exports of a plugin make an arena: with --stack-arena it is 64 KiB
# of the export's frame, so --report=frames (the frames above 32 KiB) names
# exactly the exports `needs_*` of the fixture and none of its `free_*`; a
# C host calls them all on four threads, there and in a plugin whose arenas
# are mapped, and with words of its own in r14 and r15, which stay.
if ! command -v python3 > /dev/null; then
    echo "skip plugin_own_arena (no python3)"
elif output=$("$compiler" --quiet --plugin --stack-arena --report=frames tests/support/plugin_own_arena.mlx -o "$work/libownarena.so" 2>&1 \
    && "$compiler" --quiet --plugin tests/support/plugin_own_arena.mlx -o "$work/libownmapped.so" 2>&1); then
    made=$(grep -o 'plugin_own_arena.mlx:[0-9]*:[a-z_]*' <<< "$output" | sed 's/.*://' | sort | tr '\n' ' ')
    if [[ "$made" == "needs_deep needs_end needs_order needs_pointer needs_recursion needs_register needs_text_call needs_value " ]] && python3 - "$work/libownarena.so" "$work/libownmapped.so" > "$work/output" 2>&1 <<'PY'
import ctypes, mmap, os, sys, threading
# call(function, value, page): the function with `page` in r14 and page + 8
# in r15, as a C function may have them; -1 when they came back otherwise.
#   push r14; push r15; push rbx; mov rax, rdi; mov rdi, rsi; mov r14, rdx;
#   lea r15, [rdx + 8]; mov rbx, rdx; call rax; cmp r14, rbx; jne 1f;
#   add rbx, 8; cmp r15, rbx; jne 1f; 2: pop rbx; pop r15; pop r14; ret;
#   1: mov rax, -1; (as 2)
code = mmap.mmap(-1, 4096, prot=mmap.PROT_READ | mmap.PROT_WRITE | mmap.PROT_EXEC)
code.write(bytes.fromhex('41564157534889f84889f74989d64c8d7a084889d3ffd04939de750f4883c3084939df75065b415f415ec348c7c0ffffffff5b415f415ec3'))
call = ctypes.CFUNCTYPE(ctypes.c_int64, ctypes.c_void_p, ctypes.c_int64, ctypes.c_void_p)(ctypes.addressof(ctypes.c_char.from_buffer(code)))
page = ctypes.addressof(ctypes.c_char.from_buffer(mmap.mmap(-1, 4096)))
expected = {
    'free_leaf': lambda n: n + 7,
    'free_calls': lambda n: 2 * n + 1 + 3,
    'free_through_export': lambda n: 4 * n + 1,
    'free_text': lambda n: 3 * n,
    'free_value': lambda n: 6 * n,
    'needs_value': lambda n: 4 * n,
    'needs_deep': lambda n: 4 * n + 1,
    'needs_order': lambda n: 4 * n + 3,
    'needs_recursion': lambda n: 1 if n % 2 == 0 else 4,
    'needs_pointer': lambda n: 4 * n + n % 2,
    'needs_register': lambda n: 2 * n,
    'needs_text_call': lambda n: 4 * n,
}
for path in sys.argv[1:]:
    library = ctypes.CDLL(path)
    def function(name, *arguments):
        made = getattr(library, name)
        made.restype, made.argtypes = ctypes.c_int64, list(arguments) or [ctypes.c_int64]
        return made
    functions = {name: function(name) for name in expected}
    loop = function('free_loop', ctypes.c_char_p, ctypes.c_size_t)
    narrow = function('free_narrow', *[ctypes.c_uint64] * 4)
    above = 0x5a5a5a5a5a5a5a5a
    failures = []
    def work():
        for n in range(500):
            for name, value in expected.items():
                # (One word chooses the function needs_pointer calls: the
                # threads share it.)
                if name == 'needs_pointer' and threading.active_count() > 1:
                    continue
                if functions[name](n) != value(n):
                    failures.append((name, n))
            if loop(bytes([n % 256]) * 9, 9) != 9 * (n % 256):
                failures.append(('free_loop', n))
            # (Words with something above the arguments' own bits.)
            given = (n & 0xff | above << 8, -n & 0xffff | above << 16, n | above << 32, n & 1 | above << 8)
            if narrow(*[word & (1 << 64) - 1 for word in given]) != (n & 0xff) - n * 1000 + n * 100000000 + ((n & 1) << 60):
                failures.append(('free_narrow', n))
    work()
    for name, value in expected.items():
        if call(ctypes.cast(functions[name], ctypes.c_void_p), 7, page) != value(7):
            failures.append((name, 'r14 and r15'))
    threads = [threading.Thread(target=work) for _ in range(4)]
    for thread in threads: thread.start()
    for thread in threads: thread.join()
    assert not failures, failures[:3]
    child = os.fork()
    if child == 0:
        function('needs_end')(5)
        os._exit(1)
    assert os.waitpid(child, 0)[1] == 20 << 8, 'needs_end'
PY
    then
        echo "ok   --plugin: an export makes an arena when it needs one, and only then"
    else
        echo "FAIL plugin_own_arena: arenas made by: $made"
        cat "$work/output"
        failures=$((failures + 1))
    fi
else
    echo "FAIL (compile) tests/support/plugin_own_arena.mlx"
    echo "$output"
    failures=$((failures + 1))
fi

# A plugin with a soname and a symbol version (--soname, --symbol-version):
# what a library standing in for another needs (compiler/libc/pulse,
# libpulse.so.0 with PULSE_0), since glibc's loader insists that a program
# linked against a versioned library find that version. The host asks for
# the export at its version (dlvsym).
if ! command -v python3 > /dev/null; then
    echo "skip --symbol-version (no python3)"
elif "$compiler" --quiet --plugin --soname=libmlxprobe.so.1 --symbol-version=MLXPROBE_1 tests/support/plugin_library.mlx -o "$work/libmlxprobe.so.1" 2> "$work/errors"; then
    if python3 - "$work/libmlxprobe.so.1" > "$work/output" 2>&1 <<'PY'
import ctypes, sys
library = ctypes.CDLL(sys.argv[1])
libc = ctypes.CDLL(None)
libc.dlvsym.restype = ctypes.c_void_p
libc.dlvsym.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
address = libc.dlvsym(library._handle, b"mlx_plugin_twice", b"MLXPROBE_1")
assert address, "no mlx_plugin_twice@MLXPROBE_1"
assert not libc.dlvsym(library._handle, b"mlx_plugin_twice", b"OTHER_1"), "found under another version"
twice = ctypes.CFUNCTYPE(ctypes.c_int64, ctypes.c_int64)(address)
assert twice(21) == 42
PY
    then
        if command -v readelf > /dev/null && ! readelf -d "$work/libmlxprobe.so.1" | to_end grep -q "Library soname: \[libmlxprobe.so.1\]"; then
            echo "FAIL --soname: no DT_SONAME libmlxprobe.so.1"
            readelf -d "$work/libmlxprobe.so.1"
            failures=$((failures + 1))
        else
            echo "ok   --soname, --symbol-version: the exports found at their version (dlvsym)"
        fi
    else
        echo "FAIL --symbol-version"
        cat "$work/output"
        failures=$((failures + 1))
    fi
else
    echo "FAIL (compile) tests/support/plugin_library.mlx --soname --symbol-version"
    cat "$work/errors"
    failures=$((failures + 1))
fi

# std.turns.locate in a plugin's export: the export's own arena is not
# the program's (it is unmapped when the call returns), so none is found
# and none kept, by /proc/self/maps and, where a mount namespace can hide
# /proc (unshare), by mincore alone.
if ! command -v python3 > /dev/null; then
    echo "skip std.turns in a plugin (no python3)"
elif "$compiler" --quiet --plugin tests/support/plugin_locate.mlx -o "$work/liblocate.so" 2> "$work/errors"; then
    cat > "$work/locate.py" <<'PY'
import ctypes, sys
library = ctypes.CDLL(sys.argv[1])
library.mlx_plugin_locate.restype = ctypes.c_uint64
found = [library.mlx_plugin_locate() for _ in range(2)]
assert found == [0, 0], [hex(address) for address in found]
PY
    if ! python3 -I "$work/locate.py" "$work/liblocate.so" > "$work/output" 2>&1; then
        echo "FAIL std.turns in a plugin: an export's arena located (/proc/self/maps)"
        cat "$work/output"
        failures=$((failures + 1))
    elif ! command -v unshare > /dev/null || ! unshare -rm --propagation private sh -c 'mount -t tmpfs none /proc' 2> /dev/null; then
        echo "ok   std.turns in a plugin: an export's arena is not the program's (/proc/self/maps; no mount namespace to hide /proc)"
    elif ! unshare -rm --propagation private sh -c 'mount -t tmpfs none /proc && exec python3 -I "$1" "$2"' locate "$work/locate.py" "$work/liblocate.so" > "$work/output" 2>&1; then
        echo "FAIL std.turns in a plugin: an export's arena located (no /proc: mincore)"
        cat "$work/output"
        failures=$((failures + 1))
    else
        echo "ok   std.turns in a plugin: an export's arena is not the program's, by /proc/self/maps and by mincore"
    fi
else
    echo "FAIL (compile) tests/support/plugin_locate.mlx"
    cat "$work/errors"
    failures=$((failures + 1))
fi

# A plugin without a C library (--plugin --stack-arena --no-libc): no
# DT_NEEDED at all, and its exports take their arena from their own stack,
# so a call makes no system call (strace sees no arena mapping, where it
# is installed). The host calls it on four threads at once as above.
if ! command -v python3 > /dev/null; then
    echo "skip --stack-arena --no-libc (no python3)"
elif "$compiler" --quiet --plugin --stack-arena --no-libc tests/support/plugin_freestanding.mlx -o "$work/libfree.so" 2> "$work/errors"; then
    if python3 - "$work/libfree.so" > "$work/output" 2>&1 <<'PY'
import ctypes, sys, threading
library = ctypes.CDLL(sys.argv[1])
library.mlx_free_sum.restype = ctypes.c_int64
library.mlx_free_sum.argtypes = [ctypes.c_int64]
library.mlx_free_count.restype = ctypes.c_uint64
library.mlx_free_count.argtypes = []
def resident():
    return int(open('/proc/self/statm').read().split()[1])
failures = []
def work():
    for _ in range(2000):
        if library.mlx_free_sum(1000) != 4 * 999 * 1000 // 2:
            failures.append('sum')
before = resident()
threads = [threading.Thread(target=work) for _ in range(4)]
for thread in threads: thread.start()
for thread in threads: thread.join()
grown = resident() - before
assert not failures, failures[:3]
assert grown < 4096, grown
calls = ctypes.c_uint64.in_dll(library, "mlx_free_calls")
assert library.mlx_free_count() == 1 and calls.value == 1, calls.value
calls.value = 10
assert library.mlx_free_count() == 11
PY
    then
        # (readelf's output first, in a command of its own: that it could
        # not read the plugin is not taken for "no NEEDED".)
        if command -v readelf > /dev/null; then readelf -d "$work/libfree.so" > "$work/libfree.dynamic"; else : > "$work/libfree.dynamic"; fi
        if grep -q "NEEDED" "$work/libfree.dynamic"; then
            echo "FAIL --no-libc: the plugin still needs a library"
            cat "$work/libfree.dynamic"
            failures=$((failures + 1))
        elif command -v strace > /dev/null && strace -f -e trace=mmap,munmap -o "$work/strace" python3 -c "
import ctypes, sys
library = ctypes.CDLL(sys.argv[1])
library.mlx_free_sum.restype = ctypes.c_int64
library.mlx_free_sum.argtypes = [ctypes.c_int64]
for _ in range(200): library.mlx_free_sum(100)
" "$work/libfree.so" > "$work/output" 2>&1 && grep -q "268435464" "$work/strace"; then
            echo "FAIL --stack-arena: the exports still map an arena per call"
            grep "268435464" "$work/strace" | to_end head -3
            failures=$((failures + 1))
        else
            echo "ok   --stack-arena --no-libc: a plugin without libc, its exports on stack arenas (no system call per call)"
        fi
    else
        echo "FAIL --stack-arena --no-libc"
        cat "$work/output"
        failures=$((failures + 1))
    fi
else
    echo "FAIL (compile) tests/support/plugin_freestanding.mlx"
    cat "$work/errors"
    failures=$((failures + 1))
fi

# A plugin with --entry and --init (tests/support/plugin_entry.mlx): run as
# a program it starts at its entry (no PT_INTERP: the kernel enters it
# directly) and exits with argc + 6; loaded by the dynamic linker, its
# DT_INIT has run before the host's first call.
if "$compiler" --quiet --plugin --stack-arena --no-libc --entry=mlx_entry_start --init=mlx_entry_init tests/support/plugin_entry.mlx -o "$work/libentry.so" 2> "$work/errors"; then
    chmod +x "$work/libentry.so"
    status=0
    "$work/libentry.so" || status=$?
    status_two=0
    "$work/libentry.so" one two || status_two=$?
    if command -v readelf > /dev/null; then readelf -l "$work/libentry.so" > "$work/libentry.program"; else : > "$work/libentry.program"; fi
    if [[ $status -ne 7 || $status_two -ne 9 ]]; then
        echo "FAIL --entry: the plugin run as a program exited $status and $status_two (7 and 9 expected)"
        failures=$((failures + 1))
    elif grep -q "INTERP" "$work/libentry.program"; then
        echo "FAIL --entry: the shared object still names an interpreter"
        failures=$((failures + 1))
    elif command -v python3 > /dev/null && ! python3 -c "
import ctypes, sys
library = ctypes.CDLL(sys.argv[1])
library.mlx_entry_ready_now.restype = ctypes.c_uint64
assert library.mlx_entry_ready_now() == 7, library.mlx_entry_ready_now()
assert ctypes.c_uint64.in_dll(library, 'mlx_entry_ready').value == 7
" "$work/libentry.so" > "$work/output" 2>&1; then
        echo "FAIL --init: the initializer did not run when the dynamic linker loaded the plugin"
        cat "$work/output"
        failures=$((failures + 1))
    else
        echo "ok   --entry --init: a plugin runs as a program from its entry, and its initializer runs when loaded"
    fi
else
    echo "FAIL (compile) tests/support/plugin_entry.mlx"
    cat "$work/errors"
    failures=$((failures + 1))
fi

# A program without foreign functions stays a static executable, also with
# exported ones (std.crash's signal handler): nothing loads glibc.
"$compiler" --quiet tests/07_functions.mlx -o "$work/static"
"$compiler" --quiet tests/support/crash_report.mlx -o "$work/static-exports"
if [[ "$(head -c 20 "$work/static" | to_end od -An -tx1 -j16 -N2 | tr -d ' ')" != "0200" ]] || grep -q "ld-linux" "$work/static"; then
    echo "FAIL static output changed for programs without foreign functions"
    failures=$((failures + 1))
elif [[ "$(od -An -tx1 -j16 -N2 "$work/static-exports" | tr -d ' ')" != "0200" ]] || grep -q "ld-linux" "$work/static-exports"; then
    echo "FAIL a program with exports but no imports is linked dynamically"
    failures=$((failures + 1))
else
    echo "ok   static executables stay static (with exports too)"
fi

if [[ $failures -ne 0 ]]; then
    echo "$failures failure(s)"
    exit 1
fi
