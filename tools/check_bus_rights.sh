#!/usr/bin/env bash
# What only the system's own programs have on MLXIPC (projects/desktop/ipc
# README, "The system's own"; policy.mlx): the names of the desktop's own
# services and the permissions that read other programs' data or act for
# the user on the whole session. On Linux a system program is one whose
# file is beside the bus's own (std.appid.systemProgram, the rule the
# compositor asks of its Wayland clients); the stand-ins here are copies
# of mlx-ipc under the programs' names, beside the bus and elsewhere.
#
#   - a name of a service (org.freedesktop.Notifications, the permission
#     agent's, the tray's, the portal's, MLX Audio's) is refused to a
#     program of that name elsewhere and to any other program, and given
#     to the program beside the bus;
#   - notifications.manage: the top bar beside the bus, not one elsewhere,
#     not gdbus; login.power: the compositor and the greeter; ipc.manage
#     (SetPermission): Settings;
#   - the session's own ipc.conf (any program of the user may write it)
#     cannot give one of these, and can take it away; a policy the
#     command line names can give it;
#   - watching every message (BecomeMonitor) is no program's by its name:
#     dbus-monitor reads no call between two other programs unless the
#     bus's command line grants it;
#   - --grant FILE gives the program that runs FILE all of them;
#   - --rights off: all as it was before there was a gate;
#   - what is everybody's stays everybody's: another name, audio.play.
#
#   tools/check_bus_rights.sh [compiler]
#
# Needs gdbus.
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
command -v gdbus > /dev/null || { echo "check_bus_rights.sh: gdbus is not installed" >&2; exit 2; }

work=$(mktemp -d)
pids=()
cleanup() {
    for pid in "${pids[@]}"; do kill "$pid" 2> /dev/null || true; done
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -n "${2:-}" && -f "$2" ]] && tail -n 30 "$2" >&2; exit 1; }

mkdir -p "$work/bin" "$work/elsewhere" "$work/config/mlx" "$work/state"
mkdir -m 700 "$work/runtime"
"$compiler" --quiet projects/desktop/ipc/main.mlx -o "$work/bin/synapse"
"$compiler" --quiet projects/desktop/ipc/tool.mlx -o "$work/bin/mlx-ipc"
for name in beacon horizon scope resonance mlx-capture kepler aurora control; do
    cp "$work/bin/mlx-ipc" "$work/bin/$name"
    cp "$work/bin/mlx-ipc" "$work/elsewhere/$name"
done
cp "$work/bin/mlx-ipc" "$work/elsewhere/standin"
export XDG_RUNTIME_DIR="$work/runtime" XDG_CONFIG_HOME="$work/config" XDG_STATE_HOME="$work/state"
export XDG_DATA_HOME="$work/none" XDG_DATA_DIRS="$work/none"

bus_pid=
start_bus() {
    local log=$1
    shift
    rm -f "$XDG_RUNTIME_DIR/bus"
    "$work/bin/synapse" --verbose "$@" > "$work/$log" 2>&1 &
    bus_pid=$!
    pids+=("$bus_pid")
    for _ in $(seq 1 100); do [[ -S "$XDG_RUNTIME_DIR/bus" ]] && break; sleep 0.1; done
    [[ -S "$XDG_RUNTIME_DIR/bus" ]] || fail "the bus does not listen" "$work/$log"
    export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
}
stop_bus() {
    kill "$bus_pid" 2> /dev/null || true
    wait "$bus_pid" 2> /dev/null || true
}

# Whether PROGRAM serving NAME gets the name ("serving" in its log).
serve_pids=()
serves() {
    local program=$1 name=$2 log
    log="$work/serve-$(basename "$program")-$RANDOM.log"
    "$program" --dbus serve "$name" > "$log" 2>&1 &
    local pid=$!
    pids+=("$pid")
    serve_pids+=("$pid")
    for _ in $(seq 1 50); do
        grep -q serving "$log" 2> /dev/null && return 0
        kill -0 "$pid" 2> /dev/null || return 1
        sleep 0.1
    done
    return 1
}
stop_serving() {
    for pid in "${serve_pids[@]}"; do kill "$pid" 2> /dev/null || true; wait "$pid" 2> /dev/null || true; done
    serve_pids=()
}
# org.mlx.IPC.Check(NAME, PERMISSION): "true" or "false".
check() {
    local out
    out=$(gdbus call --session --dest org.freedesktop.DBus --object-path /org/mlx/IPC --method org.mlx.IPC.Check "$1" "$2" 2>&1) || { echo "error: $out"; return 0; }
    [[ "$out" == "(true,)" ]] && echo true || echo false
}
expect() { [[ "$2" == "$3" ]] || fail "$1: $2, not $3" "$work/bus.log"; }

# --- The gate as a session has it (the user's own ipc.conf).
start_bus bus.log
names=(org.freedesktop.Notifications:beacon org.mlx.Notifications:beacon org.mlx.PermissionAgent:scope org.kde.StatusNotifierWatcher:horizon org.freedesktop.portal.Desktop:mlx-capture org.mlx.Audio:resonance)
for entry in "${names[@]}"; do
    name=${entry%%:*}
    program=${entry##*:}
    serves "$work/elsewhere/$program" "$name" && fail "$name was given to a program called $program that is not beside the bus" "$work/bus.log"
    serves "$work/elsewhere/standin" "$name" && fail "$name was given to an ordinary program" "$work/bus.log"
    serves "$work/bin/horizon" "$name" && [[ "$program" != horizon ]] && fail "$name was given to another system program (horizon)" "$work/bus.log"
    stop_serving
    serves "$work/bin/$program" "$name" || fail "$name was refused to $program beside the bus" "$work/bus.log"
    stop_serving
done
echo "ok   the names of the desktop's services are their programs' alone: refused to a program of that name elsewhere, to an ordinary one and to another system program"
grep -q "^rights: beacon (process [0-9]*) is refused org.freedesktop.Notifications: it is not the program of that name beside the bus's own file$" "$work/bus.log" || fail "the log does not say why a beacon from elsewhere was refused" "$work/bus.log"
echo "ok   the bus's log says which of ours was refused what, and why"
serves "$work/elsewhere/standin" org.example.Anything || fail "an ordinary name was refused to an ordinary program" "$work/bus.log"
echo "ok   an ordinary program owns an ordinary name as before"

serves "$work/bin/horizon" org.example.Bar || fail "horizon could not serve" "$work/bus.log"
serves "$work/elsewhere/horizon" org.example.FalseBar || fail "the other horizon could not serve" "$work/bus.log"
serves "$work/bin/kepler" org.example.Compositor || fail "kepler could not serve" "$work/bus.log"
serves "$work/bin/aurora" org.example.Greeter || fail "aurora could not serve" "$work/bus.log"
serves "$work/bin/control" org.example.Settings || fail "control could not serve" "$work/bus.log"
expect "notifications.manage for the top bar" "$(check org.example.Bar notifications.manage)" true
expect "notifications.manage for a horizon from elsewhere" "$(check org.example.FalseBar notifications.manage)" false
expect "notifications.manage for an ordinary program" "$(check org.example.Anything notifications.manage)" false
expect "notifications.manage for Settings" "$(check org.example.Settings notifications.manage)" false
echo "ok   notifications.manage: the top bar beside the bus, nobody else"
expect "login.power for the compositor" "$(check org.example.Compositor login.power)" true
expect "login.power for the greeter" "$(check org.example.Greeter login.power)" true
expect "login.power for the top bar" "$(check org.example.Bar login.power)" false
expect "login.power for an ordinary program" "$(check org.example.Anything login.power)" false
echo "ok   login.power: the compositor and the greeter, nobody else"
expect "ipc.manage for Settings" "$(check org.example.Settings ipc.manage)" true
expect "ipc.manage for an ordinary program" "$(check org.example.Anything ipc.manage)" false
"$work/elsewhere/standin" --dbus permit standin audio.record allow > "$work/permit.log" 2>&1 && fail "an ordinary program changed an app's permission (SetPermission)" "$work/permit.log"
grep -q "AccessDenied" "$work/permit.log" || fail "SetPermission from an ordinary program was not refused with AccessDenied" "$work/permit.log"
grep -q "allow standin use audio.record" "$XDG_CONFIG_HOME/mlx/ipc.conf" 2> /dev/null && fail "the refused SetPermission wrote its rule"
"$work/bin/control" --dbus permit standin audio.play deny > "$work/permit.log" 2>&1 || fail "Settings could not change an app's permission" "$work/permit.log"
grep -q "^deny standin use audio.play$" "$XDG_CONFIG_HOME/mlx/ipc.conf" || fail "Settings' SetPermission wrote no rule"
echo "ok   ipc.manage: Settings changes the apps' permissions, an ordinary program gets AccessDenied"
if command -v dbus-monitor > /dev/null; then
    timeout 3 dbus-monitor --session --monitor > "$work/monitor.out" 2>&1 &
    monitor_pid=$!
    sleep 1
    "$work/bin/horizon" --dbus call org.example.Settings "ein Geheimnis" > /dev/null 2>&1 || fail "a call between two programs failed" "$work/bus.log"
    wait "$monitor_pid" 2> /dev/null || true
    grep -q "ein Geheimnis" "$work/monitor.out" && fail "a monitor nobody granted read a call between two other programs" "$work/monitor.out"
    echo "ok   an ordinary program does not become a monitor of every message"
else
    echo "skip dbus-monitor is not installed"
fi
expect "audio.play for an ordinary program" "$(check org.example.Bar audio.play)" true
echo "ok   an ordinary permission is an unsandboxed program's as before"

# The user's own file: it cannot give, it can take away.
printf 'allow standin use notifications.manage\nallow @all use login.power\nallow standin own org.freedesktop.Notifications\n' > "$XDG_CONFIG_HOME/mlx/ipc.conf"
sleep 0.5
gdbus call --session --dest org.freedesktop.DBus --object-path /org/mlx/IPC --method org.mlx.IPC.Reload > /dev/null 2>&1 || true
expect "notifications.manage by a rule of the user's file" "$(check org.example.Anything notifications.manage)" false
expect "login.power by a rule of the user's file" "$(check org.example.Anything login.power)" false
serves "$work/elsewhere/standin" org.freedesktop.Notifications && fail "a rule of the user's ipc.conf gave the notification service's name away" "$work/bus.log"
printf 'deny horizon use notifications.manage\n' > "$XDG_CONFIG_HOME/mlx/ipc.conf"
sleep 0.5
gdbus call --session --dest org.freedesktop.DBus --object-path /org/mlx/IPC --method org.mlx.IPC.Reload > /dev/null 2>&1 || true
expect "notifications.manage denied by the user's file" "$(check org.example.Bar notifications.manage)" false
: > "$XDG_CONFIG_HOME/mlx/ipc.conf"
echo "ok   the session's own ipc.conf cannot give what is the system's, and can take it away"
stop_serving
stop_bus

# A policy the command line names is not a file of the session's making.
printf 'allow standin use notifications.manage\n' > "$work/named.conf"
start_bus named.log --policy "$work/named.conf"
serves "$work/elsewhere/standin" org.example.Anything || fail "the stand-in could not serve" "$work/named.log"
expect "notifications.manage by a rule of --policy's file" "$(check org.example.Anything notifications.manage)" true
echo "ok   a policy named on the bus's command line can give it"
stop_serving
stop_bus

# --grant FILE.
start_bus grant.log --grant "$work/elsewhere/standin"
serves "$work/elsewhere/standin" org.freedesktop.Notifications || fail "--grant did not give the stand-in the notification service's name" "$work/grant.log"
expect "notifications.manage with --grant" "$(check org.freedesktop.Notifications notifications.manage)" true
serves "$work/elsewhere/horizon" org.kde.StatusNotifierWatcher && fail "--grant for one file gave another its rights" "$work/grant.log"
stop_serving
stop_bus
if command -v dbus-monitor > /dev/null; then
    start_bus monitor.log --grant "$(readlink -f "$(command -v dbus-monitor)")"
    serves "$work/bin/control" org.example.Settings || fail "control could not serve" "$work/monitor.log"
    timeout 3 dbus-monitor --session --monitor > "$work/monitor.out" 2>&1 &
    monitor_pid=$!
    sleep 1
    "$work/bin/horizon" --dbus call org.example.Settings "ein Geheimnis" > /dev/null 2>&1 || fail "a call between two programs failed" "$work/monitor.log"
    wait "$monitor_pid" 2> /dev/null || true
    grep -q "ein Geheimnis" "$work/monitor.out" || fail "a granted dbus-monitor did not see a call" "$work/monitor.out"
    echo "ok   a dbus-monitor the bus's command line grants sees the calls"
fi
echo "ok   --grant FILE gives the program that runs FILE what a system program has, and nobody else"
stop_serving
stop_bus

# --rights off: as before the gate.
start_bus off.log --rights off
grep -q "^rights: off (--rights off)" "$work/off.log" || fail "--rights off is not said in the log" "$work/off.log"
serves "$work/elsewhere/standin" org.freedesktop.Notifications || fail "--rights off still keeps the notification service's name" "$work/off.log"
expect "notifications.manage with --rights off" "$(check org.freedesktop.Notifications notifications.manage)" true
expect "login.power with --rights off" "$(check org.freedesktop.Notifications login.power)" true
echo "ok   --rights off: every program has them, as before, and the log says so"
stop_serving
stop_bus
echo "check_bus_rights: all passed"
