#!/usr/bin/env bash
# synapse's org.mlx.Live (projects/desktop/ipc/live.mlx) end to end: real
# programs (tests/support/live_program.mlx, on std.live's clock 100 times
# as fast, so they register 10 ms after they start) register their live
# segments with the bus, and a watcher (`mlx-ipc live`, on std.live_watch)
# lists them, takes a segment and wakes its program.
#
#   1. a program idle in a loop of std.turns is listed with its pid,
#      running, within 1 s;
#   2. dbus-monitor sees org.mlx.Live.Registered, and a call of that
#      interface to another peer than the bus, but not the watcher's List
#      to the bus;
#   3. `mlx-ipc live watch PID frames nowake`: FRAMES set, no Wake: the
#      program, idle in a wait nothing else ends, records no frame in 3 s;
#      then `mlx-ipc live watch PID frames`: Watch hands over the segment;
#      the watcher maps it, sets FRAMES and calls Wake: the program has
#      recorded frames when the first second is up (the ring head says
#      so); `mlx-ipc live wake` is answered;
#   4. what another client sends to the program's registration connection
#      (2000 no-reply calls, then one wanting a reply) is refused
#      (AccessDenied): only the bus wakes it; the program stays listed;
#   5. the program killed: Ended, listed as ended, gone once it lingered
#      out (synapse --live-linger 1);
#   6. a program forks a child that holds its connection, then exits: its
#      pid is ended within 1 s (the pidfd), and the child is listed under
#      its own pid once it looked; the same without the page a child sees
#      zeroed (as on brixOS: the fork's hook alone tells the child);
#   7. a child on its dead parent's connection registers the parent's pid:
#      refused (the parent's pidfd says it exited);
#   8. Register with a pid that is not the sender's: not listed, the
#      connection closed (it was the registration's);
#   9. a signature other than (hsu), two descriptors, none, a memfd that is
#      not sealed at its size, a program's name that is not UTF-8: refused
#      for good (counted, said in the log, the program told so by
#      org.mlx.Live.Error.Refused), not listed, the connection closed; a
#      long name kept to 63 bytes, cut on a character's boundary; a second
#      Register on one connection replaces the first and the bus closes
#      the first's descriptor;
#  10. a program of uid 65534 (setpriv): the root watcher is refused
#      (AccessDenied) until ipc.conf allows it (mlx-ipc) `use live.watch`;
#  11. the limits (--live-per-uid 4, then --live-max 4): of 5 running
#      registrations 4 are kept; a killed one, ended, gives its place up;
#      and across uids (--live-max 4): uid 65534's ended registrations
#      give their places up to root's;
#  12. registrations count against org.mlx.Live's limits, not the
#      connections': on a system bus (--system) allowing 2 connections a
#      user (--max-per-user 2) and 4 registrations a uid, uid 65534
#      (setpriv) and root each keep 4 of 5 (per uid), and uid 65534 still
#      connects; a uid holding its 2 ordinary connections (a third
#      refused) still registers a program (its Register sent to any of
#      the bus's names), and its connection admitted for that is dropped
#      when it sends a Register to another peer;
#  13. a bus out of descriptors (a hard limit of 40): 60 silent
#      connections, and it does not turn in a loop (under 0.2 s of
#      processor time in 1 s) while they wait in the backlog; once they
#      went, it accepts again;
#  14. `mlx-ipc live` on a bus without org.mlx.Live (dbus-daemon): the
#      bus's error said, a status that is not 0;
#  15. List in pages (synapse --live-page 2): `mlx-ipc live` (std.live_watch
#      .list, ListFrom) shows all 5 registrations;
#  16. a bus without SO_PEERPIDFD (--live-test-no-peer-pidfd: the
#      getsockopt fails as an older kernel's does): the registration is
#      held by pidfd_open of its pid, and its program's end seen within
#      1 s;
#  17. the descriptor limit synapse raised for itself is not handed down:
#      its --run program has the soft limit synapse was started with;
#  18. monitors on a system bus: one of uid 65534 (setpriv) sees nothing
#      of root's program (not its Register, Registered or Ended, nor the
#      List, Watch and Wake calls about it and the bus's answers), while
#      root's own monitor sees its Registered and Ended;
#  19. a Register whose descriptor is said and not there (what the kernel
#      does when the bus is out of descriptors): refused for now
#      (org.mlx.Live.Error.Busy), so the program tries again later;
#  20. a C program on mlxlibc (tests/support/live_sigio.c, built by mlx-cc,
#      which links against mlxlibc by default: the mlxlibc ./mlx build libc
#      makes current, its loader the program's PT_INTERP), registered, so its runtime
#      ignores SIGIO: an exec that failed leaves SIGIO as it was (ignored
#      by the runtime; a default set by a raw rt_sigaction stays the
#      default), its own SIGIO handler survives an exec that failed, and
#      its own SIG_IGN (signal()) is what the program it starts inherits
#      (skipped without mlx-cc, its headers, or mlxlibc beside it).
#
#   tools/check_live_bus.sh [compiler]
#
# A line whose tool is missing (dbus-monitor, setpriv) prints `skip` with
# the reason.
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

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

# Watching every message is no program's by its name (ipc.monitor): the
# buses are told that this dbus-monitor may.
monitor_grant=()
if command -v dbus-monitor > /dev/null; then monitor_grant=(--grant "$(readlink -f "$(command -v dbus-monitor)")"); fi

# start_bus LOG SOCKET ARGUMENTS...: synapse listening at SOCKET.
start_bus() {
    local log=$1 socket=$2
    shift 2
    "$work/synapse" --verbose --address "$socket" "${monitor_grant[@]}" "$@" > "$work/$log.log" 2>&1 &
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
listed() { listing | to_end grep -q "^$1 live_program [^ ]* $2 [0-9]*\$"; }
# listed_on ADDRESS PID STATE: the same on another bus.
listed_on() { DBUS_SESSION_BUS_ADDRESS="$1" timeout 5 "$ipc" live 2> /dev/null | to_end grep -q "^$2 live_program [^ ]* $3 [0-9]*\$"; }
unlisted() { ! listing | to_end grep -q "^$1 "; }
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
    # What the bus takes itself (the watcher's List) it withholds; a call
    # with the same interface to another peer is that peer's, and seen.
    # (The List made and answered: it lists the program.)
    listing | to_end grep -q "^$serve live_program " || fail "2: the watcher's List did not list live_program ($serve)"
    if command -v dbus-send > /dev/null; then
        dbus-send --session --type=method_call --dest=org.mlx.Nobody /org/mlx/Live org.mlx.Live.Ping > /dev/null 2>&1 || true
        # (Seen in order: once the Ping is there, a List before it would be too.)
        within 2 grep -q "member=Ping" "$work/monitor.out" || fail "2: dbus-monitor did not see org.mlx.Live.Ping sent to another peer than the bus"
        ! grep -q "member=List" "$work/monitor.out" || fail "2: dbus-monitor saw the watcher's List to the bus"
        ok "2: dbus-monitor sees org.mlx.Live.Registered and a call of that interface to another peer, not the watcher's List to the bus"
    else
        ok "2: dbus-monitor sees org.mlx.Live.Registered"
        skip "2: dbus-send is not installed: whether a monitor sees a call to another peer and not the watcher's List is not checked"
    fi
else
    skip "2: dbus-monitor is not installed"
fi

# 3. Watch, the bits, Wake: no frames without the Wake, frames within 1 s
# with it.
answer=$(timeout 10 "$ipc" live watch "$serve" frames nowake 2>&1) || fail "3: mlx-ipc live watch nowake: $answer"
[[ $(tail -n 1 <<< "$answer") =~ ^frames\ 0\ samples\ 0\ allocations\ 0$ ]] || fail "3: frames without a Wake: $answer"
answer=$(timeout 10 "$ipc" live watch "$serve" frames 2>&1) || fail "3: mlx-ipc live watch: $answer"
first=$(head -n 1 <<< "$answer")
frames=0
if [[ "$first" =~ ^frames\ ([0-9]+)\ samples\ 0\ allocations\ 0$ ]]; then frames=${BASH_REMATCH[1]}; fi
[[ $frames -gt 0 ]] || fail "3: mlx-ipc live watch said: $answer"
[[ $(wc -l <<< "$answer") -eq 3 ]] || fail "3: mlx-ipc live watch did not say three lines: $answer"
wake=$(timeout 10 "$ipc" live wake "$serve" 2>&1) || fail "3: mlx-ipc live wake: $wake"
ok "3: mlx-ipc live watch: no frames in 3 s without a Wake; Watch hands over the segment; FRAMES set and Wake: $frames frames a second later; live wake answered"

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
MLX_LIVE_TEST_CLOCK=100 "$program" fork_after_register nopage > "$work/fork_nopage.out" 2>&1 &
parent=$!
status=0
wait "$parent" || status=$?
[[ $status -eq 13 ]] || fail "6: fork_after_register nopage exited $status"
child=$(awk '/^child /{ print $2 }' "$work/fork_nopage.out")
[[ -n "$child" ]] || fail "6: no child pid said (nopage)"
started+=($child)
within 1 not_running "$parent" || fail "6: the parent ($parent, nopage) still listed as running 1 s after it exited"
within 4 listed "$child" running || fail "6: the child ($child) without the child page not listed under its own pid"
kill "$child" 2> /dev/null || true
ok "6: a forked child holds the connection: the parent's pid ends within 1 s, the child registers itself (with the page a child sees zeroed, and by the fork's hook without it)"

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
ok "8: Register with another pid: not listed, the connection closed"

# 9. Malformed Registers, and one replacing another.
status=0
timeout 30 "$program" register_bad > "$work/bad.out" 2>&1 || status=$?
[[ $status -eq 13 ]] || fail "9: register_bad exited $status"
grep -q "a Register refused (not a memfd sealed at its size), for good; its connection closed" "$work/bus.log" || fail "9: the bus did not say it refused the unsealed memfd"
grep -q "a Register refused (a program's name that is not UTF-8)" "$work/bus.log" || grep -q "cannot be carried to D-Bus form" "$work/bus.log" || fail "9: the bus did not say it refused the name"
ok "9: Register not (hsu), with two descriptors or none, an unsealed memfd, a name not UTF-8: refused, the connection closed; a long name cut on a character; a second on one connection replaces the first, its descriptor closed"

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
if ! command -v setpriv > /dev/null; then
    skip "11: across uids: setpriv is not installed"
elif [[ $(id -u) -ne 0 ]]; then
    skip "11: across uids: not root (setpriv needs it to run a program as uid 65534)"
else
    chmod 711 "$work"
    mkdir -p -m 777 "$work/cross"
    start_bus cross "$work/cross/bus" --live-max 4
    chmod 666 "$work/cross/bus"
    cross="unix:path=$work/cross/bus"
    if ! setpriv --reuid=65534 --regid=65534 --clear-groups env DBUS_SESSION_BUS_ADDRESS="$cross" HOME="$work/cross" timeout 5 "$ipc" live > /dev/null 2>&1; then
        skip "11: across uids: uid 65534 cannot reach a bus here (the socket out of its reach)"
    else
        status=0
        answer=$(setpriv --reuid=65534 --regid=65534 --clear-groups env DBUS_SESSION_BUS_ADDRESS="$cross" HOME="$work/cross" XDG_STATE_HOME="$work/cross" timeout 60 "$program" register_many 4 4 2>&1) || status=$?
        [[ $status -eq 13 ]] || fail "11: register_many 4 4 as uid 65534 (--live-max 4) exited $status: $answer"
        # Its children went with it: 5 registrations of uid 65534 ended,
        # lingering a minute, holding every place.
        ended_all() { [[ $(grep -c "^ipc: live: .*ended" "$work/cross.log") -ge 5 ]]; }
        within 2 ended_all || sleep 1
        status=0
        root_answer=$(DBUS_SESSION_BUS_ADDRESS="$cross" timeout 60 "$program" register_many 4 4 2>&1) || status=$?
        [[ $status -eq 13 ]] || fail "11: register_many 4 4 as root after uid 65534's ended ones exited $status: $root_answer"
        ok "11: across uids (--live-max 4): uid 65534's ended registrations give their places up to root's ($root_answer)"
    fi
fi

# 12. Registration connections are not the connections' limits: a system
# bus allowing a user 2 connections, 4 registrations a uid.
if ! command -v setpriv > /dev/null; then
    skip "12: setpriv is not installed"
elif [[ $(id -u) -ne 0 ]]; then
    skip "12: not root (setpriv needs it to run a program as uid 65534)"
else
    chmod 711 "$work"
    mkdir -p -m 777 "$work/system"
    : > "$work/system/ipc.conf"
    start_bus system "$work/system/bus" --system --max-per-user 2 --live-per-uid 4 --policy "$work/system/ipc.conf"
    system="unix:path=$work/system/bus"
    if ! setpriv --reuid=65534 --regid=65534 --clear-groups env DBUS_SESSION_BUS_ADDRESS="$system" HOME="$work/system" timeout 5 "$ipc" live > /dev/null 2>&1; then
        skip "12: uid 65534 cannot reach a bus here (the socket out of its reach)"
    else
        status=0
        answer=$(setpriv --reuid=65534 --regid=65534 --clear-groups env DBUS_SESSION_BUS_ADDRESS="$system" HOME="$work/system" XDG_STATE_HOME="$work/system" timeout 60 "$program" register_many 5 4 2>&1) || status=$?
        [[ $status -eq 13 ]] || fail "12: register_many 5 4 as uid 65534 (2 connections a user) exited $status: $answer"
        status=0
        root_answer=$(DBUS_SESSION_BUS_ADDRESS="$system" timeout 60 "$program" register_many 5 4 2>&1) || status=$?
        [[ $status -eq 13 ]] || fail "12: register_many 5 4 as root exited $status: $root_answer"
        setpriv --reuid=65534 --regid=65534 --clear-groups env DBUS_SESSION_BUS_ADDRESS="$system" HOME="$work/system" timeout 5 "$ipc" live > /dev/null 2>&1 || fail "12: uid 65534 cannot connect after its registrations"
        ok "12: registrations count per uid against org.mlx.Live's limits, not a user's 2 connections: uid 65534 and root each keep 4 of 5 ($answer; $root_answer)"
        # A uid at its ordinary limit (2 connections held): a third
        # ordinary one is refused, a program's registration is not.
        setpriv --reuid=65534 --regid=65534 --clear-groups env DBUS_SESSION_BUS_ADDRESS="$system" HOME="$work/system" "$program" hold_connections 2 8000 > "$work/system_hold.out" 2>&1 &
        holder=$!
        started+=($holder)
        sleep 0.3
        if setpriv --reuid=65534 --regid=65534 --clear-groups env DBUS_SESSION_BUS_ADDRESS="$system" HOME="$work/system" timeout 2 "$ipc" live > /dev/null 2>&1; then
            fail "12: a third ordinary connection of uid 65534 taken while it holds 2 (--max-per-user 2)"
        fi
        setpriv --reuid=65534 --regid=65534 --clear-groups env DBUS_SESSION_BUS_ADDRESS="$system" HOME="$work/system" XDG_STATE_HOME="$work/system" MLX_LIVE_TEST_CLOCK=100 "$program" serve_live > "$work/system_serve.out" 2>&1 &
        held=$!
        started+=($held)
        within 2 grep -q "live_program ($held) registered" "$work/system.log" || fail "12: uid 65534 at its 2 ordinary connections: its program did not register"
        # A connection admitted that way may send nothing but Hello and a
        # Register to the bus: a Register to another peer drops it.
        status=0
        setpriv --reuid=65534 --regid=65534 --clear-groups env DBUS_SESSION_BUS_ADDRESS="$system" HOME="$work/system" "$program" register_elsewhere > "$work/system_elsewhere.out" 2>&1 || status=$?
        [[ $status -eq 13 ]] || fail "12: a connection over its user's limit sent a Register elsewhere and was kept (register_elsewhere exited $status)"
        # The bus under its other names (org.mlx.Live, org.mlx.IPC) is the
        # bus: a Register sent to either is the one such a connection may
        # send.
        for name in org.mlx.Live org.mlx.IPC; do
            setpriv --reuid=65534 --regid=65534 --clear-groups env DBUS_SESSION_BUS_ADDRESS="$system" HOME="$work/system" "$program" register_to "$name" > "$work/system_to.out" 2>&1 &
            to=$!
            started+=($to)
            within 2 grep -q "live: to_bus ($to) registered" "$work/system.log" || fail "12: a connection over its user's limit: its Register sent to $name was not taken"
            kill "$to" 2> /dev/null || true
            wait "$to" 2> /dev/null || true
        done
        kill "$held" 2> /dev/null || true
        wait "$holder" 2> /dev/null || true
        ok "12: a uid at its ordinary limit (a third connection refused): its program still registers (Register sent to org.freedesktop.DBus, org.mlx.Live or org.mlx.IPC); such a connection sending a Register to another peer is dropped"
    fi
fi

# 13. Out of descriptors: the bus pauses accepting, does not spin, and
# accepts again once descriptors are free.
if ! command -v prlimit > /dev/null; then
    skip "13: prlimit is not installed"
else
    socket13="$work/full.sock"
    prlimit --nofile=40:40 "$work/synapse" --verbose --address "$socket13" > "$work/full.log" 2>&1 &
    full=$!
    started+=($full)
    tries=0
    while [[ ! -S "$socket13" ]]; do
        tries=$((tries + 1))
        [[ $tries -lt 200 ]] || fail "13: synapse did not listen at $socket13"
        sleep 0.01
    done
    DBUS_SESSION_BUS_ADDRESS="unix:path=$socket13" "$program" hold_connections 60 2500 > "$work/hold.out" 2>&1 &
    holder=$!
    started+=($holder)
    sleep 0.5
    grep -q "out of descriptors" "$work/full.log" || fail "13: the bus did not run out of descriptors ($(cat "$work/hold.out"))"
    ticks() { awk '{ print $14 + $15 }' "/proc/$full/stat"; }
    before=$(ticks)
    sleep 1
    after=$(ticks)
    # (Clock ticks, 100 a second.)
    [[ $((after - before)) -lt 20 ]] || fail "13: the bus spent $((after - before)) ticks of 100 in 1 s out of descriptors"
    status=0
    wait "$holder" || status=$?
    [[ $status -eq 13 ]] || fail "13: hold_connections exited $status: $(cat "$work/hold.out")"
    within 3 env DBUS_SESSION_BUS_ADDRESS="unix:path=$socket13" timeout 2 "$ipc" live || fail "13: the bus does not accept again once descriptors are free"
    ok "13: out of descriptors, the bus stops accepting without spinning ($((after - before)) ticks in 1 s) and accepts again once they are free"
fi

# 14. mlx-ipc live on a D-Bus daemon: its error, and a failing status.
if ! command -v dbus-daemon > /dev/null; then
    skip "14: dbus-daemon is not installed"
else
    dbusd="$work/dbusd.sock"
    dbus-daemon --session --nofork --address="unix:path=$dbusd" > "$work/dbusd.log" 2>&1 &
    started+=($!)
    tries=0
    while [[ ! -S "$dbusd" && $tries -lt 200 ]]; do tries=$((tries + 1)); sleep 0.01; done
    if [[ ! -S "$dbusd" ]]; then
        skip "14: dbus-daemon did not start"
    else
        status=0
        answer=$(DBUS_SESSION_BUS_ADDRESS="unix:path=$dbusd" timeout 10 "$ipc" live 2>&1) || status=$?
        [[ $status -ne 0 && "$answer" == *"org.freedesktop.DBus.Error."* ]] || fail "14: mlx-ipc live on dbus-daemon exited $status: $answer"
        ok "14: mlx-ipc live on a bus without org.mlx.Live: $(head -n 1 <<< "$answer" | cut -c1-80) (status $status)"
    fi
fi

# 15. List in pages of 2: all 5 shown.
start_bus paged "$work/paged.sock" --live-page 2
paged="unix:path=$work/paged.sock"
pages=()
for _ in 1 2 3 4 5; do
    DBUS_SESSION_BUS_ADDRESS="$paged" MLX_LIVE_TEST_CLOCK=100 "$program" serve_live > /dev/null 2>&1 &
    pages+=($!)
    started+=($!)
done
all_paged() {
    local pid
    local shown
    shown=$(DBUS_SESSION_BUS_ADDRESS="$paged" timeout 5 "$ipc" live 2> /dev/null || true)
    for pid in "${pages[@]}"; do grep -q "^$pid live_program [^ ]* running " <<< "$shown" || return 1; done
}
within 2 all_paged || fail "15: of 5 registrations listed in pages of 2, not all shown: $(DBUS_SESSION_BUS_ADDRESS="$paged" timeout 5 "$ipc" live 2>&1)"
for pid in "${pages[@]}"; do kill "$pid" 2> /dev/null || true; done
ok "15: List in pages of 2 (ListFrom): mlx-ipc live shows all 5 registrations"

# 16. No SO_PEERPIDFD: pidfd_open of the registered pid.
start_bus nopidfd "$work/nopidfd.sock" --live-test-no-peer-pidfd --live-linger 1
nopidfd="unix:path=$work/nopidfd.sock"
DBUS_SESSION_BUS_ADDRESS="$nopidfd" MLX_LIVE_TEST_CLOCK=100 "$program" serve_live > "$work/nopidfd_serve.out" 2>&1 &
held=$!
started+=($held)
within 1 listed_on "$nopidfd" "$held" running || fail "16: without SO_PEERPIDFD the program ($held) not listed as running"
kill "$held"
wait "$held" 2> /dev/null || true
within 1 listed_on "$nopidfd" "$held" ended || fail "16: without SO_PEERPIDFD the killed program not ended within 1 s"
grep -q "live_program ($held) registered" "$work/nopidfd.log" || fail "16: the bus did not say it took the registration"
ok "16: without SO_PEERPIDFD (ENOPROTOOPT): held by pidfd_open of its pid, its end seen within 1 s"

# 17. synapse's raised descriptor limit stays its own.
if ! command -v prlimit > /dev/null; then
    skip "17: prlimit is not installed"
else
    status=0
    prlimit --nofile=1000:4000 "$work/synapse" --address "$work/limit.sock" --run sh -c "ulimit -Sn > '$work/limit.out'; ulimit -Hn >> '$work/limit.out'" > "$work/limit.log" 2>&1 || status=$?
    [[ $status -eq 0 ]] || fail "17: synapse --run exited $status"
    [[ "$(tr '\n' ' ' < "$work/limit.out")" == "1000 4000 " ]] || fail "17: the --run program's descriptor limits: $(tr '\n' ' ' < "$work/limit.out") (1000 4000 wanted)"
    ok "17: the --run program has the descriptor limit synapse was started with (1000, not the 4000 it raised itself to)"
fi

# 18. Monitors of another uid see nothing of a program they may not watch.
if ! command -v dbus-monitor > /dev/null; then
    skip "18: dbus-monitor is not installed"
elif ! command -v setpriv > /dev/null; then
    skip "18: setpriv is not installed"
elif [[ $(id -u) -ne 0 ]]; then
    skip "18: not root (setpriv needs it to run a monitor as uid 65534)"
else
    chmod 711 "$work"
    mkdir -p -m 777 "$work/monitored"
    : > "$work/monitored/ipc.conf"
    start_bus monitored "$work/monitored/bus" --system --policy "$work/monitored/ipc.conf"
    monitored="unix:path=$work/monitored/bus"
    setpriv --reuid=65534 --regid=65534 --clear-groups env HOME="$work/monitored" dbus-monitor --address "$monitored" > "$work/monitor_other.out" 2>&1 &
    other_monitor=$!
    started+=($other_monitor)
    dbus-monitor --address "$monitored" > "$work/monitor_root.out" 2>&1 &
    started+=($!)
    sleep 0.3
    if ! kill -0 "$other_monitor" 2> /dev/null || ! grep -q "" "$work/monitor_other.out"; then
        skip "18: uid 65534's dbus-monitor did not stay on the bus ($(head -n 1 "$work/monitor_other.out"))"
    else
        DBUS_SESSION_BUS_ADDRESS="$monitored" MLX_LIVE_TEST_CLOCK=100 "$program" serve_live > "$work/monitored_serve.out" 2>&1 &
        held=$!
        started+=($held)
        within 1 listed_on "$monitored" "$held" running || fail "18: root's program ($held) not listed on the system bus"
        answer=$(DBUS_SESSION_BUS_ADDRESS="$monitored" timeout 10 "$ipc" live watch "$held" frames 2>&1) || fail "18: mlx-ipc live watch: $answer"
        kill "$held"
        wait "$held" 2> /dev/null || true
        within 1 listed_on "$monitored" "$held" ended || fail "18: root's killed program not ended"
        sleep 0.3
        within 2 grep -q "member=Ended" "$work/monitor_root.out" || fail "18: root's monitor did not see Ended"
        grep -q "member=Registered" "$work/monitor_root.out" || fail "18: root's monitor did not see Registered"
        for seen in "org.mlx.Live" "live_program" "member=Wake" "member=Registered" "member=Ended"; do
            ! grep -q "$seen" "$work/monitor_other.out" || fail "18: uid 65534's monitor saw $seen: $(grep -m 3 "$seen" "$work/monitor_other.out")"
        done
        # (And it saw the bus all the while: the program's own connection.)
        grep -q "member=Hello" "$work/monitor_other.out" || fail "18: uid 65534's monitor saw nothing at all"
        ok "18: a monitor of uid 65534 sees nothing of root's program (Register, Registered, Ended, List, Watch, Wake and their answers); root's own monitor sees Registered and Ended"
    fi
    kill "$other_monitor" 2> /dev/null || true
fi

# 19. A descriptor lost on the way: refused for now, not for good.
status=0
answer=$(timeout 10 "$program" register_lost_descriptor 2>&1) || status=$?
[[ $status -eq 13 ]] || fail "19: register_lost_descriptor exited $status (165: no refusal said, 166: refused for good): $answer"
grep -q "a Register refused (its descriptor lost on the way), for now" "$work/bus.log" || fail "19: the bus did not say it refused the Register for now"
ok "19: a Register whose descriptor the kernel dropped: refused for now (org.mlx.Live.Error.Busy), not for good"

# 20. mlxlibc: what the C program chooses for SIGIO is what holds. Every
# way out says FAIL 20 or skip 20 (set -e never ends the script here).
check_c_sigio() {
    local cc_tool=mlx-out/bin/mlx-cc status=0 answer
    if [[ ! -x "$cc_tool" ]]; then
        skip "20: no $cc_tool (./mlx build cc)"
        return
    fi
    # mlxlibc as the tree has it (std.live_bus and std.live are in it):
    # built now when anything changed, at once when nothing did.
    if ! ./mlx build libc > "$work/live_sigio_libc.log" 2>&1; then
        fail "20: ./mlx build libc: $(tail -n 5 "$work/live_sigio_libc.log")"
        return
    fi
    if ! "$cc_tool" tests/support/live_sigio.c -o "$work/live_sigio" > "$work/live_sigio_cc.log" 2>&1; then
        if grep -qE "cannot find [^ ]+\.h|cannot run the linker|libmlxc\.so\.1 is nowhere" "$work/live_sigio_cc.log"; then
            skip "20: mlx-cc has no C headers, linker or mlxlibc here (./mlx build cc): $(head -n 2 "$work/live_sigio_cc.log" | tr '\n' ' ')"
            return
        fi
        fail "20: mlx-cc: $(head -n 5 "$work/live_sigio_cc.log")"
    fi
    # Its interpreter (PT_INTERP, the string at the start of the file)
    # is the mlxlibc just built, by default.
    local interpreter="$PWD/mlx-out/libc/libmlxc.so.1" start
    start=$(head -c 4096 "$work/live_sigio" | tr '\0' '\n')
    if ! grep -qxF "$interpreter" <<< "$start"; then
        fail "20: live_sigio's interpreter is not $interpreter: $(grep -a 'ld-\|libmlxc' <<< "$start" | to_end head -n 2 | tr '\n' ' ')"
        return
    fi
    answer=$(MLX_FRAMES=1 MLX_LIVE_TEST_CLOCK=100 timeout 20 "$work/live_sigio" 2>&1) || status=$?
    [[ $status -eq 0 ]] || fail "20: live_sigio exited $status (10: SIGIO never ignored by the runtime, 20: not ignored again after a failed exec, 21-23: a default set past sigaction ignored again after a failed exec, 11-14: its own handler lost after a failed exec, 15-18: its own SIG_IGN not inherited): $answer"
    ok "20: a C program on mlxlibc: SIGIO as it was after a failed exec (ignored by the runtime, or a default set past sigaction), its own handler kept, its own SIG_IGN inherited"
}
check_c_sigio
