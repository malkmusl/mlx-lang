#!/usr/bin/env bash
# synapse's org.mlx.Live (projects/desktop/ipc/live.mlx) end to end: real
# programs (tests/support/live_program.mlx, on std.live's clock 100 times
# as fast, so they register 10 ms after they start) register their live
# segments with the bus, and a watcher (`mlx-ipc live`, on std.live_watch)
# lists them, takes a segment and wakes its program.
#
#   1. a program idle in a loop of std.turns is listed with its pid,
#      running, within 1 s;
#   2. dbus-monitor sees org.mlx.Live.Registered;
#   3. `mlx-ipc live watch PID frames`: Watch hands over the segment; the
#      watcher maps it, sets FRAMES and calls Wake: the program, idle in a
#      wait nothing else ends, has recorded frames when the first second
#      is up (the ring head says so); `mlx-ipc live wake` is answered;
#   4. what another client sends to the program's registration connection
#      (2000 no-reply calls, then one wanting a reply) is refused
#      (AccessDenied): only the bus wakes it; the program stays listed;
#   5. the program killed: Ended, listed as ended, gone once it lingered
#      out (synapse --live-linger 1);
#   6. a program forks a child that holds its connection, then exits: its
#      pid is ended within 1 s (the pidfd), and the child is listed under
#      its own pid once it looked;
#   7. a child on its dead parent's connection registers the parent's pid:
#      refused (the parent's pidfd says it exited);
#   8. Register with a pid that is not the sender's: not listed, the
#      connection kept;
#   9. a signature other than (hsu), two descriptors, none: refused, not
#      listed; a second Register on one connection replaces the first and
#      the bus closes the first's descriptor;
#  10. a program of uid 65534 (setpriv): the root watcher is refused
#      (AccessDenied) until ipc.conf allows it (mlx-ipc) `use live.watch`;
#  11. the limits (--live-per-uid 4, then --live-max 4): of 5 running
#      registrations 4 are kept; a killed one, ended, gives its place up.
#
#   tools/check_live_bus.sh [compiler]
#
# A line whose tool is missing (dbus-monitor, setpriv) prints `skip` with
# the reason.
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}

work=$(mktemp -d)
started=()
cleanup() {
    local pid
    for pid in "${started[@]}"; do kill "$pid" 2> /dev/null || true; done
    pkill -P $$ 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
export XDG_RUNTIME_DIR="$work/runtime"
export XDG_CONFIG_HOME="$work/config"
export XDG_STATE_HOME="$work/state"
mkdir -m 700 "$XDG_RUNTIME_DIR"
mkdir -p "$XDG_CONFIG_HOME/mlx" "$XDG_STATE_HOME"

"$compiler" --quiet projects/desktop/ipc/main.mlx -o "$work/synapse"
"$compiler" --quiet projects/desktop/ipc/tool.mlx -o "$work/mlx-ipc"
"$compiler" --quiet tests/support/live_program.mlx -o "$work/live_program"
ipc="$work/mlx-ipc"
program="$work/live_program"

fail() {
    echo "FAIL live bus: $1" >&2
    local log
    for log in "$work"/*.log "$work"/*.out; do
        [[ -f "$log" ]] || continue
        echo "--- $(basename "$log")" >&2
        tail -n 40 "$log" >&2
    done
    exit 1
}
ok() { echo "ok   live bus: $1"; }
skip() { echo "skip live bus: $1"; }

# start_bus LOG SOCKET ARGUMENTS...: synapse listening at SOCKET.
start_bus() {
    local log=$1 socket=$2
    shift 2
    "$work/synapse" --verbose --address "$socket" "$@" > "$work/$log.log" 2>&1 &
    started+=($!)
    local tries=0
    while [[ ! -S "$socket" ]]; do
        tries=$((tries + 1))
        [[ $tries -lt 200 ]] || fail "synapse did not listen at $socket"
        sleep 0.01
    done
}

# within SECONDS COMMAND...: the command succeeds within SECONDS (tried
# every 50 ms).
within() {
    local deadline=$(( $(date +%s%N) + ${1%.*} * 1000000000 ))
    shift
    while true; do
        if "$@"; then return 0; fi
        [[ $(date +%s%N) -lt $deadline ]] || return 1
        sleep 0.05
    done
}

bus="$XDG_RUNTIME_DIR/bus"
start_bus bus "$bus" --live-linger 1 --policy "$XDG_CONFIG_HOME/mlx/ipc.conf"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$bus"

# listed PID STATE: the watcher lists PID as live_program, STATE (running
# or ended).
listing() { timeout 5 "$ipc" live 2> /dev/null || true; }
listed() { listing | grep -q "^$1 live_program [^ ]* $2 [0-9]*\$"; }
unlisted() { ! listing | grep -q "^$1 "; }
not_running() { ! listed "$1" running; }

monitor=
if command -v dbus-monitor > /dev/null; then
    dbus-monitor --address "$DBUS_SESSION_BUS_ADDRESS" "interface='org.mlx.Live'" > "$work/monitor.out" 2>&1 &
    monitor=$!
    started+=($monitor)
    sleep 0.3
fi

# 1. Listed, running.
MLX_LIVE_TEST_CLOCK=100 "$program" serve_live > "$work/serve.out" 2>&1 &
serve=$!
started+=($serve)
within 1 listed "$serve" running || fail "1: live_program ($serve) not listed as running within 1 s"
ok "1: a program idle in std.turns is listed with its pid, running, within 1 s"

# 2. The Registered signal.
if [[ -n "$monitor" ]]; then
    within 2 grep -q "member=Registered" "$work/monitor.out" || fail "2: dbus-monitor saw no org.mlx.Live.Registered"
    ok "2: dbus-monitor sees org.mlx.Live.Registered"
else
    skip "2: dbus-monitor is not installed"
fi

# 3. Watch, the bits, Wake: frames within 1 s.
answer=$(timeout 10 "$ipc" live watch "$serve" frames 2>&1) || fail "3: mlx-ipc live watch: $answer"
first=$(head -n 1 <<< "$answer")
[[ "$first" =~ ^frames\ ([0-9]+)\ samples\ 0\ allocations\ 0$ && ${BASH_REMATCH[1]} -gt 0 ]] || fail "3: mlx-ipc live watch said: $answer"
[[ $(wc -l <<< "$answer") -eq 3 ]] || fail "3: mlx-ipc live watch did not say three lines: $answer"
wake=$(timeout 10 "$ipc" live wake "$serve" 2>&1) || fail "3: mlx-ipc live wake: $wake"
ok "3: mlx-ipc live watch: Watch hands over the segment; FRAMES set and Wake: ${BASH_REMATCH[1]} frames a second later; live wake answered"

# 4. Only the bus sends to a registration connection.
answer=$(timeout 30 "$program" watch_client poke "$serve" 2>&1) || fail "4: poke: $answer"
[[ "$answer" == refused* ]] || fail "4: poke said: $answer"
listed "$serve" running || fail "4: the program not listed as running after the pokes"
! grep -q "stopped reading" "$work/bus.log" || fail "4: the bus dropped a client that stopped reading"
ok "4: anyone's messages to a registration connection are refused; the program stays listed"

# 5. Killed: Ended, listed as ended, then gone.
kill "$serve"
wait "$serve" 2> /dev/null || true
within 1 listed "$serve" ended || fail "5: the killed program not listed as ended"
if [[ -n "$monitor" ]]; then
    within 2 grep -q "member=Ended" "$work/monitor.out" || fail "5: dbus-monitor saw no org.mlx.Live.Ended"
fi
within 3 unlisted "$serve" || fail "5: the ended program still listed after --live-linger 1"
ok "5: a killed program: Ended, listed as ended, gone once it lingered out"

# 6. A child holds the connection; the parent's exit ends its pid.
MLX_LIVE_TEST_CLOCK=100 "$program" fork_after_register > "$work/fork.out" 2>&1 &
parent=$!
status=0
wait "$parent" || status=$?
[[ $status -eq 13 ]] || fail "6: fork_after_register exited $status"
child=$(awk '/^child /{ print $2 }' "$work/fork.out")
[[ -n "$child" ]] || fail "6: no child pid said"
started+=($child)
within 1 not_running "$parent" || fail "6: the parent ($parent) still listed as running 1 s after it exited"
within 4 listed "$child" running || fail "6: the child ($child) not listed under its own pid"
kill "$child" 2> /dev/null || true
ok "6: a forked child holds the connection: the parent's pid ends within 1 s, the child registers itself"

# 7. A dead parent's pid, registered by its child on the inherited
# connection.
"$program" register_dead > "$work/dead.out" 2>&1 &
parent=$!
wait "$parent" || true
within 6 grep -q "^dead pid listed" "$work/dead.out" || fail "7: register_dead's child said nothing"
grep -q "^dead pid listed 0$" "$work/dead.out" || fail "7: $(grep '^dead' "$work/dead.out")"
ok "7: a child registering its dead parent's pid on the inherited connection: refused"

# 8. A lie about the pid.
status=0
timeout 10 "$program" register_lies > "$work/lies.out" 2>&1 || status=$?
[[ $status -eq 13 ]] || fail "8: register_lies exited $status"
ok "8: Register with another pid: not listed, the connection kept"

# 9. Malformed Registers, and one replacing another.
status=0
timeout 20 "$program" register_bad > "$work/bad.out" 2>&1 || status=$?
[[ $status -eq 13 ]] || fail "9: register_bad exited $status"
ok "9: Register not (hsu), with two descriptors or none: refused; a second on one connection replaces the first, its descriptor closed"

# 10. Another uid: refused until ipc.conf grants live.watch.
if ! command -v setpriv > /dev/null; then
    skip "10: setpriv is not installed"
elif [[ $(id -u) -ne 0 ]]; then
    skip "10: not root (setpriv needs it to run a program as uid 65534)"
else
    chmod 711 "$work"
    mkdir -m 777 "$work/public"
    conf="$work/public/ipc.conf"
    : > "$conf"
    start_bus public "$work/public/bus" --policy "$conf"
    chmod 666 "$work/public/bus"
    public="unix:path=$work/public/bus"
    setpriv --reuid=65534 --regid=65534 --clear-groups env DBUS_SESSION_BUS_ADDRESS="$public" XDG_STATE_HOME="$work/public" HOME="$work/public" MLX_LIVE_TEST_CLOCK=100 "$program" serve_live > "$work/other.out" 2>&1 &
    other=$!
    started+=($other)
    # Whether uid 65534 reaches the bus at all is asked apart (a list
    # call); when it does, its program must register.
    if ! setpriv --reuid=65534 --regid=65534 --clear-groups env DBUS_SESSION_BUS_ADDRESS="$public" HOME="$work/public" timeout 5 "$ipc" live > /dev/null 2>&1; then
        skip "10: uid 65534 cannot reach a bus here (the socket out of its reach)"
    else
        # The root watcher does not list it (another uid): the bus says it
        # took it.
        within 2 grep -q "live_program ($other) registered" "$work/public.log" || fail "10: uid 65534's program reaches the bus but did not register"
        answer=$(DBUS_SESSION_BUS_ADDRESS="$public" timeout 10 "$ipc" live watch "$other" 2>&1 || true)
        [[ "$answer" == *"org.freedesktop.DBus.Error.AccessDenied"* ]] || fail "10: Watch of uid 65534's program by root: $answer"
        echo "allow mlx-ipc use live.watch" > "$conf"
        # (The bus reads it again by itself as well: it watches the file's
        # directory.)
        DBUS_SESSION_BUS_ADDRESS="$public" timeout 5 dbus-send --session --dest=org.freedesktop.DBus --print-reply /org/freedesktop/DBus org.freedesktop.DBus.ReloadConfig > /dev/null 2>&1 || sleep 0.3
        answer=$(DBUS_SESSION_BUS_ADDRESS="$public" timeout 10 "$ipc" live watch "$other" frames 2>&1) || fail "10: with the grant: $answer"
        [[ "$answer" == frames* ]] || fail "10: with the grant the watcher said: $answer"
        ok "10: uid 65534's program: AccessDenied for root until ipc.conf allows live.watch, then watched"
    fi
    kill "$other" 2> /dev/null || true
fi

# 11. The limits, each on a bus of its own (ended registrations linger a
# minute there, and count until a place is wanted).
start_bus per_uid "$work/per_uid.sock" --live-per-uid 4
status=0
answer=$(DBUS_SESSION_BUS_ADDRESS="unix:path=$work/per_uid.sock" timeout 60 "$program" register_many 5 4 2>&1) || status=$?
[[ $status -eq 13 ]] || fail "11: register_many 5 4 (--live-per-uid 4) exited $status: $answer"
start_bus total "$work/total.sock" --live-max 4
status=0
answer=$(DBUS_SESSION_BUS_ADDRESS="unix:path=$work/total.sock" timeout 60 "$program" register_many 5 4 2>&1) || status=$?
[[ $status -eq 13 ]] || fail "11: register_many 5 4 (--live-max 4) exited $status: $answer"
ok "11: the limits per uid and in all: 4 of 5 running kept, an ended one gives its place up ($answer)"
