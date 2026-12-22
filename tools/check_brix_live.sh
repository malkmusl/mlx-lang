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
#   6. where a program's USER events go (live_brix routes: std's upcalls,
#      std.events' handlers, the program's own queue and a handler beneath
#      them, std.live_bus's kind);
#   7. a flux that traps USR1 (it takes USER itself), busy in a loop and
#      registered:
#      the bus's wake (`mlx-ipc live wake`) is std.live's, not the trap's
#      (std.live.wakeFrom); `kill -USR1` runs the trap, once; a flux that
#      ignores USR1 (`trap ''`) outlives a wake, a watch and `kill -USR1`;
#   8. synapse ended and started again: the program registers again (the
#      bus a new process: its pid learnt again from the channel) and the
#      new bus's wake wakes it (frames after the wake);
#   9. the program killed: listed as ended (its channel's end), then gone
#      once it lingered out (synapse --live-linger 5);
#  10. std.live in a plugin of Mlx beside a C program's SIGUSR1 and
#      SIGUSR2 handlers, as in Voyager (clive: tests/threads/
#      libc_live_plugin_brixos.c and .mlx, on mlxlibc), the handlers set
#      before std.live registers and after: the bus's wake (a USER event
#      with no signal in its detail) gives frames and runs neither C
#      handler, kill -USR1 and kill -USR2 (their numbers in the detail)
#      each its own handler once, and the program goes on, woken again;
#  11. channel_peer (live_brix peer_kept): a copy of a channel's end sent
#      to another process (handle_duplicate, then channel_send to a
#      branch) leaves the other end naming the maker (pid and user); a
#      listener made by one process and taken from by another (a branch
#      of uid 65534) names the taker at the opener's end (pid and user).
#  12. neither synapse, the programs nor mlx-ipc made a call of the Linux
#      layer (the kernel's log names each: "linux call: PROGRAM ..."); with
#      a compiler that still maps a brixOS plugin export's arena by mmap
#      and munmap (probed), clive's mmap and munmap are let through.
#
# BRIX_LIVE_SMP=N runs the system on N processors (1 by default).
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
"$compiler" --quiet $brix projects/coreutils/sleep/main.mlx -o "$work/sleep"
"$compiler" --quiet $brix projects/desktop/ipc/main.mlx -o "$work/synapse"
"$compiler" --quiet $brix projects/desktop/ipc/tool.mlx -o "$work/mlx-ipc"
"$compiler" --quiet $brix tests/support/live_brix.mlx -o "$work/live_brix"
# Case 10's C program on mlxlibc and its plugin, built as libvoyager.so is
# (--plugin: each export's arena mapped for its call, none on the stack,
# which the upcall's entry is one of too).
"$compiler" --quiet $brix --plugin --stack-arena --no-libc --soname=libmlxc.so.1 --entry=__mlx_start --init=__mlx_init \
    compiler/libc/libc.mlx -o "$work/libmlxc.so.1"
"$compiler" --quiet $brix --plugin --soname=libliveplugin.so \
    tests/threads/libc_live_plugin_brixos.mlx -o "$work/libliveplugin.so"
"$cc" --dynamic-linker=/system/programs/libmlxc.so.1 -o "$work/clive" tests/threads/libc_live_plugin_brixos.c \
    "$work/libliveplugin.so" -lpthread 2> "$work/cc.err" || fail "mlx-cc clive: $(head -n 3 "$work/cc.err")" "$work/cc.err"
# Whether this compiler maps a brixOS plugin export's arena by the Linux
# layer's mmap and munmap (flags MAP_NORESERVE: mov r10d, 0x4022), as mlx4
# did before its plugin arenas came from memory_map and memory_unmap: then
# case 12 lets clive's mmap (9) and munmap (11) through, and says why.
linux_plugin_arenas=0
printf 'export fn probe_plugin_arena(value: u64) -> u64 { return value + 1 }\n' > "$work/probe.mlx"
"$compiler" --quiet $brix --plugin "$work/probe.mlx" -o "$work/probe.so"
if od -An -v -tx1 "$work/probe.so" | tr -s ' \n' ' ' | to_end grep -q ' 41 ba 22 40 00 00 '; then linux_plugin_arenas=1; fi
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "cat=$work/cat" "sleep=$work/sleep" \
    "synapse=$work/synapse" "mlx-ipc=$work/mlx-ipc" "live_brix=$work/live_brix" \
    "libmlxc.so.1=$work/libmlxc.so.1" "libliveplugin.so=$work/libliveplugin.so" "clive=$work/clive"
echo "ok   the kernel, flux, synapse, mlx-ipc, live programs (one a C program's plugin) and a boot image build"

rm -f "$work/input"
mkfifo "$work/input"
: > "$work/serial.txt"
smp=${BRIX_LIVE_SMP:-1}
qemu-system-x86_64 -m 512M -smp "$smp" -display none -monitor none -no-reboot -cpu max \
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
run 'echo synapse $!'
synapse=$(awk '/^synapse /{ print $2 }' "$work/out")
[[ -n $synapse ]] || fail "synapse's pid: $(cat "$work/out")"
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

# 6. Where the USER events go.
run "live_brix routes"
grep -qx 'routes ok' "$work/out" && grep -qx 'exit 0' "$work/out" || fail "6: live_brix routes: $(cat "$work/out")"
echo "ok   6: USER's routes: a handler set after the queue wins, released the program's own again; a handler beneath steps aside for the queue, takes what it owns under the program's handler, stays when that goes"

# 11. A copy of one's end sent on: the peer is still its maker.
run "live_brix peer_kept"
grep -qx 'peer kept' "$work/out" && grep -qx 'exit 0' "$work/out" || fail "11: channel_peer did not name the maker (a copy sent on) or the taker (a listener taken from): $(cat "$work/out")"
echo "ok   11: a copy of a channel's end sent to another process leaves channel_peer naming its maker; a listener taken from by another process names the taker (pid and uid)"

# 7. A flux that takes USER itself (trap) and is registered: the bus's
# wake is no trap. (Busy in a loop: std.live's check points register it,
# and flux runs its traps between commands.)
run "flux -c 'trap \"echo trapped\" USR1; echo flux \$\$; while true; do :; done' > /temporary/trap.out 2>&1 &"
until_seen "cat /temporary/trap.out" '^flux [0-9][0-9]*$' 10 || fail "7: the trapping flux did not start: $(cat "$work/out")"
trapping=$(awk '/^flux /{ print $2 }' "$work/out")
until_seen "mlx-ipc live" "^$trapping flux [^ ]* running" 20 || fail "7: the trapping flux $trapping is not registered: $(cat "$work/out")"
run "mlx-ipc live wake $trapping"
grep -qx 'exit 0' "$work/out" || fail "7: mlx-ipc live wake $trapping: $(cat "$work/out")"
sleep 2
run "kill -USR1 $trapping"
until_seen "cat /temporary/trap.out" '^trapped$' 20 || fail "7: kill -USR1 did not run the trap: $(cat "$work/out")"
sleep 2
run "cat /temporary/trap.out"
traps=$(grep -cx 'trapped' "$work/out" || true)
[[ $traps == 1 ]] || fail "7: the trap ran $traps times (the bus's wake once and kill -USR1 once: once): $(cat "$work/out")"
run "kill $trapping"
# A flux that ignores USR1 (trap ''): a handler drops the others' USER
# events, the bus's go beneath it to std.live; neither ends the flux.
run "flux -c 'trap \"\" USR1; echo flux \$\$; while true; do :; done' > /temporary/ignore.out 2>&1 &"
until_seen "cat /temporary/ignore.out" '^flux [0-9][0-9]*$' 10 || fail "7: the ignoring flux did not start: $(cat "$work/out")"
ignoring=$(awk '/^flux /{ print $2 }' "$work/out")
until_seen "mlx-ipc live" "^$ignoring flux [^ ]* running" 20 || fail "7: the ignoring flux $ignoring is not registered: $(cat "$work/out")"
run "mlx-ipc live wake $ignoring"
grep -qx 'exit 0' "$work/out" || fail "7: mlx-ipc live wake $ignoring: $(cat "$work/out")"
run "kill -USR1 $ignoring"
sleep 2
run "mlx-ipc live watch $ignoring profile"
grep -qx 'exit 0' "$work/out" || fail "7: mlx-ipc live watch of the ignoring flux: $(cat "$work/out")"
run "mlx-ipc live"
grep -q "^$ignoring flux [^ ]* running" "$work/out" || fail "7: the flux that ignores USR1 ended (a wake or kill -USR1): $(cat "$work/out")"
run "kill $ignoring"
echo "ok   7: a registered flux that traps USR1 takes the bus's wake as std.live's (wakeFrom), and kill -USR1 as its trap, once; one that ignores USR1 outlives both"

# 8. synapse ended and started again: registered again, woken by the new
# bus.
run "kill $synapse"
run "umask 0"
run "synapse --verbose --address /temporary/bus --live-linger 5 > /temporary/bus2.log 2>&1 &"
run 'echo synapse $!'
restarted=$(awk '/^synapse /{ print $2 }' "$work/out")
run "umask 022"
[[ -n $restarted && $restarted != "$synapse" ]] || fail "8: synapse's new pid: $(cat "$work/out")"
until_seen "mlx-ipc live" "^$serve live_brix [^ ]* running [0-9]*\$" 40 || fail "8: $serve did not register again with the new bus: $(cat "$work/out")"
run "mlx-ipc live watch $serve frames"
grep -qx 'exit 0' "$work/out" || fail "8: mlx-ipc live watch after the restart: $(cat "$work/out")"
first=$(head -n 1 "$work/out")
frames=0
if [[ "$first" =~ ^frames\ ([0-9]+)\ samples\ 0\ allocations\ 0$ ]]; then frames=${BASH_REMATCH[1]}; fi
[[ $frames -gt 0 ]] || fail "8: no frames after the new bus's wake: $(cat "$work/out")"
echo "ok   8: synapse ended and started again ($synapse, then $restarted): the program registered again, and the new bus's wake woke it: $frames frames"

# 9. Killed: ended, then gone.
run "kill $serve"
until_seen "mlx-ipc live" "^$serve live_brix [^ ]* ended [0-9]*\$" 10 || fail "9: the killed program not listed as ended: $(cat "$work/out")"
gone() {
    local tries=0
    while (( tries++ < 20 )); do
        run "mlx-ipc live"
        grep -qx 'exit 0' "$work/out" && ! grep -q "^$serve " "$work/out" && return 0
        sleep 1
    done
    return 1
}
gone || fail "9: the ended program still listed after --live-linger 5: $(cat "$work/out")"
echo "ok   9: the killed program is listed as ended, then gone once it lingered out"

# 10. std.live in a C program's plugin beside its SIGUSR1 and SIGUSR2
# handlers, set before std.live registers and after.
for order in before after; do
    run "clive $order 600 > /temporary/clive-$order.out 2>&1 &"
    until_seen "cat /temporary/clive-$order.out" '^registered [0-9][0-9]*$' 30 || fail "10 ($order): clive did not register: $(cat "$work/out")" "$(bus_log)"
    clive=$(awk '/^registered /{ print $2 }' "$work/out")
    if [[ $order == after ]]; then
        until_seen "cat /temporary/clive-$order.out" '^C handlers set$' 10 || fail "10 ($order): clive's handlers were not set: $(cat "$work/out")"
    fi
    run "mlx-ipc live watch $clive frames"
    grep -qx 'exit 0' "$work/out" || fail "10 ($order): mlx-ipc live watch: $(cat "$work/out")"
    first=$(head -n 1 "$work/out")
    frames=0
    if [[ "$first" =~ ^frames\ ([0-9]+)\ samples\ 0\ allocations\ 0$ ]]; then frames=${BASH_REMATCH[1]}; fi
    [[ $frames -gt 0 ]] || fail "10 ($order): no frames after the bus's wake: $(cat "$work/out")"
    run "cat /temporary/clive-$order.out"
    ! grep -q '^C SIGUSR' "$work/out" || fail "10 ($order): the bus's wake ran a C signal handler: $(cat "$work/out")"
    run "kill -USR1 $clive"
    until_seen "cat /temporary/clive-$order.out" '^C SIGUSR1$' 10 || fail "10 ($order): kill -USR1 did not run the C SIGUSR1 handler: $(cat "$work/out")"
    run "kill -USR2 $clive"
    until_seen "cat /temporary/clive-$order.out" '^C SIGUSR2$' 10 || fail "10 ($order): kill -USR2 did not run the C SIGUSR2 handler: $(cat "$work/out")"
    [[ $(grep -c '^C SIGUSR1$' "$work/out") == 1 && $(grep -c '^C SIGUSR2$' "$work/out") == 1 ]] || fail "10 ($order): each C handler is not run once: $(cat "$work/out")"
    run "mlx-ipc live"
    grep -q "^$clive clive [^ ]* running [0-9]*\$" "$work/out" || fail "10 ($order): clive is not running after its signals: $(cat "$work/out")"
    run "mlx-ipc live watch $clive frames"
    first=$(head -n 1 "$work/out")
    frames=0
    if [[ "$first" =~ ^frames\ ([0-9]+)\ samples\ 0\ allocations\ 0$ ]]; then frames=${BASH_REMATCH[1]}; fi
    [[ $frames -gt 0 ]] || fail "10 ($order): no frames after a second wake: $(cat "$work/out")"
    run "cat /temporary/clive-$order.out"
    [[ $(grep -c '^C SIGUSR' "$work/out") == 2 ]] || fail "10 ($order): the second wake ran a C signal handler: $(cat "$work/out")"
    run "kill $clive"
done
echo "ok   10: std.live in a C program's plugin, beside its SIGUSR1 and SIGUSR2 handlers (set before it registered and after): the bus's wake gives frames and no C handler, kill -USR1 and kill -USR2 each their own once, the program goes on"

# 12. No call of the Linux layer (case 11, peer_kept, ran after case 6).
run "cat /devices/klog"
grep -q '^brixOS: kernel at 0x200000' "$work/out" || fail "12: the kernel's log was not read" "$work/out"
arenas_note=""
if [[ $linux_plugin_arenas == 1 ]]; then
    grep -v -E '^linux call: clive [0-9]+ (9|11) ' "$work/out" > "$work/out.calls" || true
    arenas_note=" (but clive's mmap and munmap: this compiler maps a brixOS plugin export's arena by the Linux layer)"
else
    cp "$work/out" "$work/out.calls"
fi
if grep -E '^linux call: (synapse|mlx-ipc|live_brix|clive) ' "$work/out.calls" > "$work/linux_calls"; then
    fail "12: the bus, a program or the watcher used the Linux layer: $(sort -u "$work/linux_calls" | to_end head -n 20)" "$work/out"
fi
echo "ok   12: neither synapse, the programs nor mlx-ipc made a call of the Linux layer$arenas_note"

printf 'exit\r' >&3
echo "PASS the live bus on brixOS ($smp processors): registered over a channel, listed, watched (a memory object), woken by a USER event (the bus's alone, past a trap, beside a C program's signal handlers too), refusals, a restarted bus, ended"
