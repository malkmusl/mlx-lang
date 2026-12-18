#!/usr/bin/env bash
# The live bus (synapse's org.mlx.Live, std.live_bus, std.live_watch,
# `mlx-ipc live`) on brixOS's native interface, in QEMU: the host's
# tools/check_live_bus.sh for what brixOS does its own way. synapse
# listens on a listener node (/temporary/bus), a program
# (tests/support/live_brix.mlx) registers its live segment (a memory
# object, its handle moved in a channel message) and mlx-ipc watches it:
#
#   1. a program idle in a wait registers: registered() turns true at the
#      bus's reply to its Register (std.live_bus's looks each 100 ms while
#      a try is answered), and `mlx-ipc live` lists it, running;
#   2. `mlx-ipc live watch PID frames nowake`: the program, idle in a wait
#      nothing else ends, records no frame in 3 s; `mlx-ipc live watch PID
#      frames`: Watch hands over the memory object, the watcher maps it,
#      sets FRAMES and calls Wake: the bus's USER event cuts the wait
#      short, the wait runs std.live's check point and restarts, the
#      toggle ends it: frames recorded within the first second; `mlx-ipc
#      live wake PID` answered;
#   3. a Register whose pid is not the sender's (channel_peer names the
#      sender's process): refused (org.mlx.Live.Error.Refused), not listed;
#   4. a program of another identity (uid 65534, identity_set) registers,
#      and the root watcher may not watch it (AccessDenied: live.watch);
#   5. `kill -USR1` of another registered program: a USER event from the
#      shell, not the bus, is not a wake: the program left it at its
#      default, so it ends (std.live_bus lets the claim go and sends the
#      event again), listed as ended;
#   6. the program killed: listed as ended (its channel's end), then gone
#      once it lingered out (synapse --live-linger 5);
#   7. neither synapse, the program nor mlx-ipc made a call of the Linux
#      layer (the kernel's log names each: "linux call: PROGRAM ...").
#
#   tools/check_brix_live.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}

if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip brixOS: no qemu-system-x86_64"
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
# (The serial line's last 40 lines, the line editor's redraws taken out.)
fail() {
    echo "FAIL $1" >&2
    if [[ -n "${2:-}" && -f "$2" ]]; then tail -n 40 "$2" >&2
    elif [[ -f "$work/serial.txt" ]]; then sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n' | grep -v '^root@brix' | grep -v '^$' | tail -n 40 >&2
    fi
    exit 1
}

brix=--target=x86_64-brixos
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix projects/coreutils/cat/main.mlx -o "$work/cat"
"$compiler" --quiet $brix projects/desktop/ipc/main.mlx -o "$work/synapse"
"$compiler" --quiet $brix projects/desktop/ipc/tool.mlx -o "$work/mlx-ipc"
"$compiler" --quiet $brix tests/support/live_brix.mlx -o "$work/live_brix"
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "cat=$work/cat" \
    "synapse=$work/synapse" "mlx-ipc=$work/mlx-ipc" "live_brix=$work/live_brix"
echo "ok   the kernel, flux, synapse, mlx-ipc, a live program and a boot image build"

rm -f "$work/input"
mkfifo "$work/input"
: > "$work/serial.txt"
qemu-system-x86_64 -m 512M -smp 1 -display none -monitor none -no-reboot -cpu max \
    -serial stdio -kernel "$work/brix.img" < "$work/input" > "$work/serial.txt" 2>&1 &
qemu_pid=$!
exec 3> "$work/input"

# The serial output with the line editor's redraws taken out.
output() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
# Waits (up to 60 s) until the output has $2 (default 1) lines matching $1.
wait_for() {
    local tries=0 want=${2:-1}
    while (( $(output | grep -c -- "$1" || true) < want )); do
        (( tries++ < 600 )) || fail "no \"$1\" (x$want) on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}
prompts=0
cases=0
# Runs the command line $1 at the next prompt: what it printed goes to
# $work/out (its exit status as the last line, "exit N").
run() {
    prompts=$((prompts + 1))
    cases=$((cases + 1))
    wait_for '^root@brix:[^#]*# $' "$prompts"
    # (A command put in the background ends with its "&", not a ";".)
    local separator=";"
    [[ $1 == *"&" ]] && separator=""
    printf '%s\r' "echo @@ $cases; $1$separator echo exit \$?; echo @@ $cases ended" >&3
    wait_for "^@@ $cases ended\$"
    output | sed -n "/^@@ $cases\$/,/^@@ $cases ended/p" | sed '1d;$d' | grep -v '^$' | grep -v '^root@brix' > "$work/out" || true
}
# Runs $1 until its output has a line matching $2, up to $3 (20) times
# about a second apart (the guest's own `sleep`-less pause: a wait in
# mlx-ipc's call is enough of one).
until_seen() {
    local tries=0 most=${3:-20}
    while true; do
        run "$1"
        grep -q -- "$2" "$work/out" && return 0
        (( ++tries < most )) || return 1
        sleep 1
    done
}

# synapse's log (--verbose), for a failure's message.
bus_log() {
    run "cat /temporary/bus.log"
    cp "$work/out" "$work/bus.log"
    echo "$work/bus.log"
}

wait_for '^brixOS: kernel at 0x200000'

run "export DBUS_SESSION_BUS_ADDRESS=unix:path=/temporary/bus"
# (The listener node made as 0666 takes the shell's umask: 0 for it, so
# that a program of another user may open it, as the system bus's is
# under impulse.)
run "umask 0"
run "synapse --verbose --address /temporary/bus --live-linger 5 > /temporary/bus.log 2>&1 &"
run "umask 022"
until_seen "mlx-ipc names" '^org.freedesktop.DBus' || fail "synapse does not answer at /temporary/bus: $(cat "$work/out")"
echo "ok   synapse listens at the listener node /temporary/bus and answers mlx-ipc on the native wire"

# 1. Registered at the bus's reply; listed, running.
run "live_brix serve 600 > /temporary/serve.out 2>&1 &"
until_seen "cat /temporary/serve.out" '^registered [0-9][0-9]*$' 30 || fail "1: live_brix serve did not say it registered: $(cat "$work/out")" "$(bus_log)"
serve=$(awk '/^registered /{ print $2 }' "$work/out")
until_seen "mlx-ipc live" "^$serve live_brix [^ ]* running [0-9]*\$" 5 || fail "1: mlx-ipc live does not list $serve running: $(cat "$work/out")"
echo "ok   1: a program idle in a wait registers (registered() at the bus's reply) and mlx-ipc live lists it, running"

# 2. Watch without a wake: no frames; with it: frames; Wake answered.
run "mlx-ipc live watch $serve frames nowake"
grep -qx 'exit 0' "$work/out" || fail "2: mlx-ipc live watch nowake: $(cat "$work/out")"
grep -v '^exit' "$work/out" | tail -n 1 | to_end grep -qx 'frames 0 samples 0 allocations 0' || fail "2: frames without a wake: $(cat "$work/out")"
run "mlx-ipc live watch $serve frames"
grep -qx 'exit 0' "$work/out" || fail "2: mlx-ipc live watch: $(cat "$work/out")"
first=$(head -n 1 "$work/out")
frames=0
if [[ "$first" =~ ^frames\ ([0-9]+)\ samples\ 0\ allocations\ 0$ ]]; then frames=${BASH_REMATCH[1]}; fi
[[ $frames -gt 0 ]] || fail "2: no frames after the wake: $(cat "$work/out")"
run "mlx-ipc live wake $serve"
grep -qx 'exit 0' "$work/out" || fail "2: mlx-ipc live wake: $(cat "$work/out")"
echo "ok   2: watch maps the memory object; no frames in 3 s without a wake; the USER event wakes the program in its wait: $frames frames in the first second; live wake answered"

# 3. A Register of another pid: refused, not listed.
run "live_brix register_lies"
grep -qx 'refused' "$work/out" || fail "3: a Register of another pid: $(cat "$work/out")"
lie=$(awk '/^pid /{ print $2 }' "$work/out")
run "mlx-ipc live"
! grep -q "^$lie " "$work/out" || fail "3: the lied pid $lie is listed: $(cat "$work/out")"
echo "ok   3: a Register whose pid is not the sender's is refused (org.mlx.Live.Error.Refused) and not listed"

# 4. Another identity's program: registered, not root's to watch.
run "live_brix serve_as 65534 600 > /temporary/other.out 2>&1 &"
until_seen "cat /temporary/other.out" '^registered [0-9][0-9]*$' 30 || fail "4: live_brix serve_as 65534 did not register: $(cat "$work/out")" "$(bus_log)"
other=$(awk '/^registered /{ print $2 }' "$work/out")
run "mlx-ipc live watch $other frames"
! grep -qx 'exit 0' "$work/out" || fail "4: root watched uid 65534's program: $(cat "$work/out")"
grep -q 'AccessDenied' "$work/out" || fail "4: the refusal is not AccessDenied: $(cat "$work/out")"
echo "ok   4: a program of uid 65534 registers; the root watcher may not watch it (AccessDenied)"

# 5. USER from someone else: the program's default, not a wake.
run "live_brix serve 600 > /temporary/usr1.out 2>&1 &"
until_seen "cat /temporary/usr1.out" '^registered [0-9][0-9]*$' 30 || fail "5: a second live_brix serve did not register: $(cat "$work/out")" "$(bus_log)"
usr1=$(awk '/^registered /{ print $2 }' "$work/out")
run "kill -USR1 $usr1"
until_seen "mlx-ipc live" "^$usr1 live_brix [^ ]* ended [0-9]*\$" 10 || fail "5: kill -USR1 did not end the registered program (taken as a wake?): $(cat "$work/out")"
echo "ok   5: a USER event from the shell (kill -USR1) is not taken as the bus's wake: the registered program ends, as by default"

# 6. Killed: ended, then gone.
run "kill $serve"
until_seen "mlx-ipc live" "^$serve live_brix [^ ]* ended [0-9]*\$" 10 || fail "6: the killed program not listed as ended: $(cat "$work/out")"
gone() {
    local tries=0
    while (( tries++ < 20 )); do
        run "mlx-ipc live"
        grep -qx 'exit 0' "$work/out" && ! grep -q "^$serve " "$work/out" && return 0
        sleep 1
    done
    return 1
}
gone || fail "6: the ended program still listed after --live-linger 5: $(cat "$work/out")"
echo "ok   6: the killed program is listed as ended, then gone once it lingered out"

# 7. No call of the Linux layer.
run "cat /devices/klog"
grep -q '^brixOS: kernel at 0x200000' "$work/out" || fail "7: the kernel's log was not read" "$work/out"
if grep -E '^linux call: (synapse|mlx-ipc|live_brix) ' "$work/out" > "$work/linux_calls"; then
    fail "7: the bus, the program or the watcher used the Linux layer: $(sort -u "$work/linux_calls" | to_end head -n 20)" "$work/out"
fi
echo "ok   7: neither synapse, the program nor mlx-ipc made a call of the Linux layer"

printf 'exit\r' >&3
echo "PASS the live bus on brixOS: registered over a channel, listed, watched (a memory object), woken by a USER event (the bus's alone), refusals, ended"
