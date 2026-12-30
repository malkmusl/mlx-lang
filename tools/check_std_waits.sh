#!/usr/bin/env bash
# Every function of std that waits says who ends its wait (`blocking(K) fn`:
# spec/00-language/unsafe.xml, "Blocking"; the kinds: spec/00-language/
# threads.xml, "Deadlocks"). In a program it compiles the compiler finds
# the function that calls a raw wait and declares nothing (MLX-E7018). It
# does not see one that no program uses, nor a call straight into the
# system: those modules (std/bootstrap/os) are of the compiler's own
# closure and declare nothing. So this check asks the code graph
# (mlx-codemap) for every caller in std of a `blocking(raw) fn` and of a
# function of theirs that may sleep, and reads std for the numbers of the
# system calls that may: each such function has a kind, or stands below
# with why its call does not wait.
#
# Not asked about: reads and writes of files (they end by themselves), the
# closure's modules (thread_table.closureModule: their locks are held
# across no call out), and a program's own code.
#
# The check is tried on a small tree of its own first: a function that
# waits and says nothing is found there, one that says it is not.
#
#   tools/check_std_waits.sh
set -euo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
work=$(mktemp -d "${TMPDIR:-/tmp}/check_std_waits.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
compiler=$(tools/ensure_compiler.sh)
"$compiler" --quiet tools/codemap/main.mlx -o "$work/mlx-codemap"

# The functions of the system's modules that may sleep.
waits=(
    os/wait.mlx:wait os/wait.brixos.mlx:wait
    os/linux/thread.mlx:futexWait os/linux/thread.mlx:futex
    os/linux/event.mlx:poll os/linux/event.mlx:pollRestarting
    os/linux/event.mlx:epollWait os/linux/event.mlx:waitReady os/linux/event.mlx:waitEvents
    os/linux/process.mlx:waitProcess
    os/linux/socket.mlx:connect os/linux/socket.mlx:connectUnix
    os/linux/socket.mlx:accept os/linux/socket.mlx:accept4
    os/linux/socket.mlx:send os/linux/socket.mlx:sendTo os/linux/socket.mlx:sendMessage os/linux/socket.mlx:sendWithDescriptors
    os/linux/socket.mlx:receive os/linux/socket.mlx:receiveFrom os/linux/socket.mlx:receiveMessage os/linux/socket.mlx:receiveWithDescriptors
    os/linux.mlx:sleepMilliseconds
    os/host.mlx:sleep os/host.brixos.mlx:sleep os/host.mlx:lock os/host.brixos.mlx:lock
    os/host.mlx:readable os/host.brixos.mlx:readable
    os/brix.mlx:wait os/brix.mlx:memoryWait os/brix.mlx:memoryWaitWide
)

# The Linux calls of the same, by the names of their numbers.
numbers='SYS_(futex|futex_wait|nanosleep|clock_nanosleep|poll|ppoll|select|pselect6|epoll_wait|epoll_pwait|wait4|waitid|flock|connect|accept|accept4|sendto|sendmsg|recvfrom|recvmsg|pause|rt_sigtimedwait|rt_sigsuspend)'

# FILE:FUNCTION and why its call does not wait.
exceptions=(
    "std/src/sync/pi_os.mlx:give|it unlocks (FUTEX_UNLOCK_PI)"
    "std/src/sync/move.mlx:move|it moves sleepers (FUTEX_CMP_REQUEUE)"
    "std/src/net.mlx:connectBegin|the socket does not block"
    "std/src/net.mlx:sendNow|MSG_DONTWAIT"
    "std/src/net.mlx:receiveNow|MSG_DONTWAIT"
    "std/src/x11.mlx:fill|MSG_DONTWAIT"
    "std/src/wayland/transport/backend.mlx:lockPath|LOCK_NB"
)

# The raw waits of std under the tree $1: "FILE:FUNCTION".
raws() { (cd "$1" && grep -rnE --include='*.mlx' '^ *(pub |export |inline |noinline |unsafe )*blocking\(raw\) fn ' std/src || true) | sed -E 's/^([^:]*):[0-9]+:.*blocking\(raw\) fn ([A-Za-z0-9_]*).*/\1:\2/' | sort -u; }

# Every caller of those functions in std under the tree $1, and every line
# of it that writes such a number: "FILE LINE".
places() {
    local tree=$1 wait
    for wait in "${waits[@]/#/std/bootstrap/}" $(raws "$1"); do
        [[ -f $tree/${wait%%:*} ]] || continue
        "$work/mlx-codemap" -C "$tree" callers "$wait" > "$work/callers"
        sed -nE 's/^(std\/src\/[^:]*):([0-9]+):[0-9]+: .*/\1 \2/p' "$work/callers"
    done
    (cd "$tree" && grep -rnE --include='*.mlx' "syscall[0-9]\([^/]*\b$numbers\b" std/src || true) | sed -E 's/^([^:]*):([0-9]+):.*/\1 \2/'
}

# The function each place of the tree $1 (read from the standard input)
# stands in, once: "FILE:FUNCTION KIND", KIND `none` where it has none.
functions() {
    local tree=$1 file line
    sort -u | while read -r file line; do
        awk -v line="$line" -v file="$file" '
            NR > line { exit }
            /^[ \t]*(pub |export |inline |noinline |unsafe |extern(\("[a-z]*"\))? |blocking\([a-z]*\) )*fn [A-Za-z_]/ {
                kind = "none"
                if (match($0, /blocking\([a-z]*\)/)) kind = substr($0, RSTART + 9, RLENGTH - 10)
                name = $0
                sub(/^.*[ \t]fn |^fn /, "", name)
                sub(/[^A-Za-z0-9_].*/, "", name)
            }
            END { print file ":" name, kind }' "$tree/$file"
    done | sort -u
}

closure='^std/src/(crash|crash_os|demangle|diagnostics|heap|io|ipc_wire|leaks|live|live_bus|live_bus_message|live_os|live_profile|live_read|live_sampler|turns)(\.brixos)?\.mlx:'

# The check on itself.
mkdir -p "$work/tree/std/bootstrap/os/linux" "$work/tree/std/src"
printf '%s\n' 'pub fn wait(word: *u32, expected: u32) -> isize { return 0 }' > "$work/tree/std/bootstrap/os/wait.mlx"
cat > "$work/tree/std/src/late.mlx" <<'MLX'
const waits = @import("../bootstrap/os/wait.mlx")
const linux = @import("./numbers.mlx")

pub fn silent(word: *u32) -> void {
    const answer = waits.wait(word, 0)
}

pub blocking(sibling) fn says(word: *u32) -> void { _ = waits.wait(word, 0) }

pub fn sleeps() -> void {
    const answer = unsafe { linux.syscall2(linux.SYS_nanosleep, 0, 0) }
}

pub unsafe blocking(raw) fn bare(word: *u32) -> void { _ = waits.wait(word, 0) }

pub fn passesOn(word: *u32) -> void { unsafe { bare(word) } }
MLX
places "$work/tree" | functions "$work/tree" > "$work/own"
if [[ "$(cat "$work/own")" != "std/src/late.mlx:bare raw
std/src/late.mlx:passesOn none
std/src/late.mlx:says sibling
std/src/late.mlx:silent none
std/src/late.mlx:sleeps none" ]]; then
    echo "FAIL the check does not find a function that waits and says nothing:" >&2
    cat "$work/own" >&2
    exit 1
fi

# (std alone: the whole repository's index would be read for each.)
mkdir "$work/std-alone"
find std/bootstrap std/src -name '*.mlx' -print0 | xargs -0 cp --parents -t "$work/std-alone"
places "$work/std-alone" | functions "$work/std-alone" > "$work/all"
status=0
: > "$work/used"
while read -r function kind; do
    [[ $function =~ $closure || $kind != none ]] && continue
    why=
    for exception in "${exceptions[@]}"; do
        if [[ ${exception%%|*} == "$function" ]]; then why=${exception#*|}; fi
    done
    if [[ -n $why ]]; then
        echo "$function" >> "$work/used"
    else
        status=1
        echo "FAIL $function waits and does not say how: declare it \`blocking(K) fn\` (kernel: the system ends the wait; sibling: another thread; bounded: the holder of a lock)"
    fi
done < "$work/all"
for exception in "${exceptions[@]}"; do
    if ! grep -qxF "${exception%%|*}" "$work/used"; then
        status=1
        echo "FAIL ${exception%%|*} is among this check's exceptions and calls nothing that waits, or declares a kind: take it out"
    fi
done
if [[ $status -eq 0 ]]; then
    echo "ok   every function of std that waits says how: $(awk '$2 != "none"' "$work/all" | wc -l) declare a kind, ${#exceptions[@]} do not wait"
fi
exit $status
