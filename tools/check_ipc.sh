#!/usr/bin/env bash
# MLXIPC (projects/desktop/ipc) end to end: synapse as the session bus for
# real D-Bus programs (dbus-send, gdbus, busctl, dbus-monitor) and for
# mlx-ipc (native by default, --dbus for std.dbus's client), its
# permissions per app, activation and direct channels.
#
#   - the bus answers org.freedesktop.DBus (ListNames, GetNameOwner,
#     credentials, Introspect, ListActivatableNames) to dbus-send, gdbus and
#     busctl, and dbus-monitor sees the traffic (BecomeMonitor);
#   - `mlx-ipc --dbus serve` owns a name on the D-Bus client; dbus-send,
#     gdbus and mlx-ipc call it, and `mlx-ipc --dbus connect` gets a direct
#     channel to it (org.mlx.IPC.Connect);
#   - MLXIPC's native wire format (std.ipc, tests/343_ipc_wire_runtime.mlx)
#     is mlx-ipc's default on the same socket: `mlx-ipc` with no flag lists
#     names, calls a D-Bus service and serves a name that dbus-send, gdbus
#     and `mlx-ipc --dbus` call; two native programs get a direct channel;
#     dbus-monitor sees a native signal; GetProtocol says what each
#     connection speaks;
#   - hostile clients (tools/check_ipc_hostile.py): invalid names, paths,
#     strings, booleans, descriptor indexes, signatures and framing in
#     either format drop the sender and nobody else; a connection that
#     does not say Hello within --auth-timeout is dropped;
#   - a call to an unowned name starts its service from a .service file
#     (activation) and is answered once the service owns it;
#   - the policy (ipc.conf, read again when it changes): deny rules,
#     groups, and owning;
#   - a sandboxed app (bwrap with a .flatpak-info, as Flatpak runs apps)
#     may own only its own names, talk to the portals but not to others
#     until a rule allows it, and sees only what it may talk to;
#   - --run: the bus ends with its program and passes on its exit status;
#   - under systemd (Type=notify) READY=1 goes to NOTIFY_SOCKET once the
#     socket listens (tools/check_ipc_notify.py).
#
#   tools/check_ipc.sh [compiler]
#
# Needs dbus-send and gdbus (busctl, dbus-monitor and bwrap are used when
# they are there).
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
for tool in dbus-send gdbus; do
    command -v "$tool" > /dev/null || { echo "check_ipc.sh: $tool is not installed" >&2; exit 2; }
done

work=$(mktemp -d)
bus_pid=
cleanup() {
    [[ -n "$bus_pid" ]] && kill "$bus_pid" 2> /dev/null || true
    pkill -P $$ 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
export XDG_RUNTIME_DIR="$work/runtime"
export XDG_CONFIG_HOME="$work/config"
# Which apps asked for which permission (MLXIPC keeps it there).
export XDG_STATE_HOME="$work/state"
mkdir -m 700 "$XDG_RUNTIME_DIR"
mkdir -p "$XDG_CONFIG_HOME/mlx" "$work/services"

"$compiler" --quiet projects/desktop/ipc/main.mlx -o "$work/synapse"
"$compiler" --quiet projects/desktop/ipc/tool.mlx -o "$work/mlx-ipc"
"$compiler" --quiet tests/343_ipc_wire_runtime.mlx -o "$work/wire"
ipc="$work/mlx-ipc"

fail() {
    echo "FAIL $1" >&2
    echo "--- bus log" >&2
    cat "$work/bus.log" >&2
    exit 1
}
expect() {
    # expect NAME WANTED COMMAND...: the command's output contains WANTED.
    local name=$1 wanted=$2
    shift 2
    local output
    output=$(timeout 10 "$@" 2>&1 || true)
    [[ "$output" == *"$wanted"* ]] || fail "$name: wanted \"$wanted\", got: $output"
    echo "ok   $name"
}

# Activation: a service file whose Exec serves the name.
cat > "$work/services/org.example.Started.service" <<SERVICE
[D-BUS Service]
Name=org.example.Started
Exec=$ipc --dbus serve org.example.Started
SERVICE

# Watching every message is no program's by its name (ipc.monitor): the
# bus is told that this dbus-monitor may.
monitor_grant=()
if command -v dbus-monitor > /dev/null; then monitor_grant=(--grant "$(readlink -f "$(command -v dbus-monitor)")"); fi
"$work/synapse" --verbose --auth-timeout 2 --services "$work/services" "${monitor_grant[@]}" > "$work/bus.log" 2>&1 &
bus_pid=$!
for _ in $(seq 1 50); do [[ -S "$XDG_RUNTIME_DIR/bus" ]] && break; sleep 0.1; done
[[ -S "$XDG_RUNTIME_DIR/bus" ]] || fail "the bus does not listen"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"

# D-Bus programs on the bus.
expect "dbus-send ListNames" 'string "org.freedesktop.DBus"' dbus-send --session --print-reply --dest=org.freedesktop.DBus / org.freedesktop.DBus.ListNames
expect "gdbus GetNameOwner" "('org.freedesktop.DBus',)" gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus --method org.freedesktop.DBus.GetNameOwner org.freedesktop.DBus
expect "gdbus introspects the bus" "BecomeMonitor" gdbus introspect --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus
expect "credentials" '"ProcessID"' dbus-send --session --print-reply --dest=org.freedesktop.DBus / org.freedesktop.DBus.GetConnectionCredentials string:org.freedesktop.DBus
expect "activatable names" 'string "org.example.Started"' dbus-send --session --print-reply --dest=org.freedesktop.DBus / org.freedesktop.DBus.ListActivatableNames
if command -v busctl > /dev/null; then
    expect "busctl list" "org.example.Started" busctl --user list
fi
if command -v dbus-monitor > /dev/null; then
    timeout 6 dbus-monitor --session > "$work/monitor.txt" 2>&1 &
    sleep 0.5
fi

# Starting or unlocking a login session is denied to ordinary apps by
# default, as is obtaining seat devices. A system policy may name other
# trusted components explicitly.
expect "login.session is denied by default" "(false,)" gdbus call --session --dest org.freedesktop.DBus --object-path /org/mlx/IPC --method org.mlx.IPC.CheckProcess "$$" login.session
expect "login.device is denied by default" "(false,)" gdbus call --session --dest org.freedesktop.DBus --object-path /org/mlx/IPC --method org.mlx.IPC.CheckProcess "$$" login.device
printf 'allow bash use login.session\nallow bash use login.device\n' > "$XDG_CONFIG_HOME/mlx/ipc.conf"
sleep 0.3
expect "login.session can be delegated explicitly" "(true,)" gdbus call --session --dest org.freedesktop.DBus --object-path /org/mlx/IPC --method org.mlx.IPC.CheckProcess "$$" login.session
expect "login.device can be delegated explicitly" "(true,)" gdbus call --session --dest org.freedesktop.DBus --object-path /org/mlx/IPC --method org.mlx.IPC.CheckProcess "$$" login.device
: > "$XDG_CONFIG_HOME/mlx/ipc.conf"
sleep 0.3

# A service of ours on the D-Bus client (--dbus), called by everyone.
"$ipc" --dbus serve org.example.Echo > "$work/serve.log" 2>&1 &
for _ in $(seq 1 50); do grep -q serving "$work/serve.log" 2> /dev/null && break; sleep 0.1; done
expect "mlx-ipc call" "hallo welt" "$ipc" --dbus call org.example.Echo "hallo welt"
expect "dbus-send calls it" 'string "von dbus-send"' dbus-send --session --print-reply --dest=org.example.Echo / org.mlx.Echo.Echo "string:von dbus-send"
expect "gdbus calls it" "('von gdbus',)" gdbus call --session --dest org.example.Echo --object-path / --method org.mlx.Echo.Echo "von gdbus"
expect "a direct channel" "hello from org.example.Echo" "$ipc" --dbus connect org.example.Echo
expect "an unknown name" "ServiceUnknown" "$ipc" --dbus call org.example.Nobody x
expect "apps" "mlx-ipc" "$ipc" --dbus apps
expect "activation" "gestartet" "$ipc" --dbus call org.example.Started gestartet
grep -q "starting org.example.Started" "$work/bus.log" || fail "the service was not started by the bus"

# The native wire format (std.ipc), the default, on the same socket as
# D-Bus. mlx-ipc speaks it with no flag; --dbus is the compatibility path.
set +e
"$work/wire"
status=$?
set -e
[[ $status -eq 13 ]] || fail "tests/343_ipc_wire_runtime.mlx: exit $status (wanted 13)"
echo "ok   std.ipc: values, messages and conversions (tests/343_ipc_wire_runtime.mlx)"
expect "native: ListNames" "org.freedesktop.DBus" "$ipc" names
expect "native: calls a D-Bus service" "nativ zu dbus" "$ipc" call org.example.Echo "nativ zu dbus"
expect "native: a D-Bus service's protocol" "org.example.Echo: dbus" "$ipc" protocol org.example.Echo
expect "native: an unknown name" "ServiceUnknown" "$ipc" call org.example.Nobody x
"$ipc" serve org.example.Native > "$work/native.log" 2>&1 &
for _ in $(seq 1 50); do grep -q serving "$work/native.log" 2> /dev/null && break; sleep 0.1; done
grep -q "(mlx)" "$work/native.log" || fail "native serve: $(cat "$work/native.log")"
expect "native: served and called natively" "beide nativ" "$ipc" call org.example.Native "beide nativ"
expect "native: served, called by mlx-ipc on D-Bus" "dbus zu nativ" "$ipc" --dbus call org.example.Native "dbus zu nativ"
expect "native: served, called by dbus-send" 'string "von dbus-send"' dbus-send --session --print-reply --dest=org.example.Native / org.mlx.Echo.Echo "string:von dbus-send"
expect "native: served, called by gdbus" "('von gdbus',)" gdbus call --session --dest org.example.Native --object-path / --method org.mlx.Echo.Echo "von gdbus"
expect "native: an unknown method" "UnknownMethod" gdbus call --session --dest org.example.Native --object-path / --method org.mlx.Echo.Nothing
expect "native: its protocol" "org.example.Native: mlx" "$ipc" --dbus protocol org.example.Native
expect "native: a direct channel, native at both ends" "org.mlx.Echo.Hello: hello from org.example.Native (mlx)" "$ipc" connect org.example.Native
expect "native: apps" "mlx-ipc" "$ipc" apps
expect "native: a signal" "sent org.mlx.Echo.Said" "$ipc" emit "signal nativ"
expect "GetProtocol is introspected" "GetProtocol" gdbus introspect --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus
grep -q "is mlx-ipc (mlx)" "$work/bus.log" || fail "the bus did not log a native connection"
python3 -I tools/check_ipc_hostile.py "$XDG_RUNTIME_DIR/bus" 2 || fail "a hostile client was not dropped"
expect "the bus serves on after the hostile clients" "nach dem Sturm" "$ipc" call org.example.Echo "nach dem Sturm"
grep -q "did not say Hello in time" "$work/bus.log" || fail "no connection was dropped for its missing Hello"
if command -v dbus-monitor > /dev/null; then
    sleep 0.3
    grep -q "member=Echo" "$work/monitor.txt" || fail "dbus-monitor saw no Echo: $(cat "$work/monitor.txt")"
    grep -q "signal nativ" "$work/monitor.txt" || fail "dbus-monitor saw no native signal: $(cat "$work/monitor.txt")"
    echo "ok   dbus-monitor sees the bus, the native signal too"
fi

# The policy, read again as it changes.
cat > "$XDG_CONFIG_HOME/mlx/ipc.conf" <<'CONF'
# tests
group tools gdbus
deny mlx-ipc talk org.example.Echo
deny @tools talk org.example.*
deny dbus-send own org.example.*
allow dbus-send own org.example.Owned
CONF
sleep 0.3
expect "deny by app, on the D-Bus client" "AccessDenied" "$ipc" --dbus call org.example.Echo x
expect "deny by app, natively" "AccessDenied" "$ipc" call org.example.Echo x
expect "deny by group" "AccessDenied" gdbus call --session --dest org.example.Echo --object-path / --method org.mlx.Echo.Echo x
expect "others still may" 'string "ok"' dbus-send --session --print-reply --dest=org.example.Echo / org.mlx.Echo.Echo string:ok
expect "own denied" "AccessDenied" dbus-send --session --print-reply --dest=org.freedesktop.DBus / org.freedesktop.DBus.RequestName string:org.example.Other uint32:0
expect "own allowed (the later rule)" "uint32 1" dbus-send --session --print-reply --dest=org.freedesktop.DBus / org.freedesktop.DBus.RequestName string:org.example.Owned uint32:0
: > "$XDG_CONFIG_HOME/mlx/ipc.conf"
sleep 0.3
expect "the rules are gone again" "x" "$ipc" --dbus call org.example.Echo x

# A sandboxed app.
if command -v bwrap > /dev/null && bwrap --bind / / true 2> /dev/null; then
    printf '[Application]\nname=org.example.Sandboxed\n' > "$work/flatpak-info"
    sandboxed=(bwrap --bind / / --ro-bind "$work/flatpak-info" /.flatpak-info)
    "$ipc" serve org.freedesktop.portal.Test > "$work/portal.log" 2>&1 &
    for _ in $(seq 1 50); do grep -q serving "$work/portal.log" 2> /dev/null && break; sleep 0.1; done
    expect "sandboxed: who it is" "org.example.Sandboxed  sandboxed" "${sandboxed[@]}" "$ipc" apps
    expect "sandboxed: no talking to others" "AccessDenied" "${sandboxed[@]}" "$ipc" call org.example.Echo x
    expect "sandboxed: the portals" "portal" "${sandboxed[@]}" "$ipc" call org.freedesktop.portal.Test portal
    expect "sandboxed: no channel to others" "NameHasNoOwner" "${sandboxed[@]}" "$ipc" connect org.example.Echo
    expect "sandboxed: owns its own names" "serving org.example.Sandboxed.Player" timeout 2 "${sandboxed[@]}" "$ipc" serve org.example.Sandboxed.Player
    expect "sandboxed: no other names" "AccessDenied" "${sandboxed[@]}" "$ipc" serve org.example.Taken
    names=$(timeout 5 "${sandboxed[@]}" "$ipc" names)
    [[ "$names" != *org.example.Echo* && "$names" == *org.freedesktop.portal.Test* ]] || fail "sandboxed: it sees $names"
    echo "ok   sandboxed: sees only what it may talk to"
    echo "allow org.example.Sandboxed talk,see org.example.Echo" > "$XDG_CONFIG_HOME/mlx/ipc.conf"
    sleep 0.3
    expect "sandboxed: a rule allows it" "erlaubt" "${sandboxed[@]}" "$ipc" call org.example.Echo erlaubt
    expect "sandboxed: and a channel" "hello from org.example.Echo" "${sandboxed[@]}" "$ipc" connect org.example.Echo
else
    echo "skip the sandboxed app (no working bwrap)"
fi

kill "$bus_pid"
wait "$bus_pid" 2> /dev/null || true
bus_pid=
[[ ! -e "$XDG_RUNTIME_DIR/bus" ]] || fail "the socket stayed"
echo "ok   the bus ends on SIGTERM and removes its socket"

# --run: a session on its own bus.
set +e
"$work/synapse" --address "$work/run.sock" --run sh -c 'case "$DBUS_SESSION_BUS_ADDRESS" in *run.sock) "$0" names | grep -q org.freedesktop.DBus && exit 7;; esac; exit 1' "$ipc"
status=$?
set -e
[[ $status -eq 7 ]] || fail "--run: exit status $status (wanted 7)"
echo "ok   --run: the program on the bus, its exit status"
# A program that cannot be started: there is no session, so the bus ends
# too (who started it, the login, would wait for it for ever).
printf 'no program\n' > "$work/no-program"
for program in "$work/not-there" "$work/no-program"; do
    status=0
    timeout 5 "$work/synapse" --address "$work/run.sock" --run "$program" > "$work/run.txt" 2>&1 || status=$?
    [[ $status -ne 0 && $status -ne 124 ]] || fail "--run $program: exit status $status (wanted one that is not 0, at once): $(cat "$work/run.txt")"
    [[ ! -e $work/run.sock ]] || fail "--run $program: the socket stays"
done
echo "ok   --run: a program that cannot be started ends the bus"

mkdir -p "$work/notify-empty"
python3 -I tools/check_ipc_notify.py "$work/synapse" "$work" "$work/notify-empty" || fail "no READY=1 for systemd"

# Native first, D-Bus as the fallback for a foreign host bus. On a real
# dbus-daemon (not synapse) the native handshake fails and std.ipc's
# client falls back to D-Bus, so mlx-ipc still works there: our programs
# speak native on brixOS and fall back to the host's D-Bus until brixOS
# has its own services.
if command -v dbus-run-session > /dev/null; then
    cat > "$work/fallback.sh" <<FALLBACK
set -e
ipc="$ipc"
# Over a real dbus-daemon the native handshake fails and the client falls
# back; names still come back.
"\$ipc" names | grep -q org.freedesktop.DBus || { echo "fallback: no names"; exit 1; }
# A service of ours on the fallback, serving over D-Bus (not "(mlx)").
"\$ipc" serve org.example.Fallback > "$work/fallback-serve.log" 2>&1 &
sp=\$!
for _ in \$(seq 1 50); do grep -q serving "$work/fallback-serve.log" 2> /dev/null && break; sleep 0.1; done
grep -q "(dbus)" "$work/fallback-serve.log" || { echo "fallback serve: \$(cat "$work/fallback-serve.log")"; kill \$sp 2>/dev/null; exit 1; }
# mlx-ipc (fallback) calls it, and dbus-send (native D-Bus) calls it too.
[ "\$("\$ipc" call org.example.Fallback hallo)" = hallo ] || { echo "fallback call"; kill \$sp 2>/dev/null; exit 1; }
dbus-send --session --print-reply --dest=org.example.Fallback / org.mlx.Echo.Echo string:ok | grep -q '"ok"' || { echo "fallback dbus-send"; kill \$sp 2>/dev/null; exit 1; }
kill \$sp 2>/dev/null || true
exit 0
FALLBACK
    if dbus-run-session -- bash "$work/fallback.sh" > "$work/fallback.out" 2>&1; then
        echo "ok   native first, D-Bus fallback: mlx-ipc works over a foreign dbus-daemon too"
    else
        grep -v 'fd limit' "$work/fallback.out" >&2 || true
        fail "the D-Bus fallback did not work over a real dbus-daemon"
    fi
else
    echo "skip the D-Bus fallback (no dbus-run-session)"
fi
echo "all MLXIPC checks passed"
