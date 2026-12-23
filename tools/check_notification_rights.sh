#!/usr/bin/env bash
# Whose the kept notifications are (projects/desktop/notifications,
# beacon): in a session as mlx-session starts it (synapse runs the
# compositor and starts beacon from its service file), with real
# connections.
#
#   - org.mlx.Notifications (List: every program's notifications with
#     their texts; SetDoNotDisturb, Dismiss, ClearHistory, MarkRead) gets
#     AccessDenied for an ordinary program (gdbus) and for a program
#     called horizon that is not beside the bus, and the notification is
#     still there afterwards;
#   - the top bar's program beside the bus (a copy of gdbus under its
#     name: the bus knows a program by its file) lists them, with the
#     text, and may close one;
#   - CloseNotification of another program's notification is refused;
#   - Notify with another program's id in replaces_id makes a
#     notification of its own instead of overwriting that one;
#   - an ordinary program still notifies, and reads the capabilities.
#
#   tools/check_notification_rights.sh [compiler]
#
# Needs gdbus and xkbcli. No Vulkan: the compositor and beacon draw on
# the CPU.
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
for tool in gdbus xkbcli; do
    command -v "$tool" > /dev/null || { echo "check_notification_rights.sh: $tool is not installed" >&2; exit 2; }
done

work=$(mktemp -d)
runtime=$(mktemp -d)
trap 'rm -rf -- "$work" "$runtime"' EXIT
fail() { echo "FAIL $1" >&2; [[ -n "${2:-}" && -f "$2" ]] && tail -n 40 "$2" >&2; exit 1; }

mkdir -p "$work/bin" "$work/elsewhere" "$work/config/mlx" "$work/home" "$work/services" "$work/out"
"$compiler" --quiet projects/desktop/compositor/main.mlx -o "$work/bin/kepler"
"$compiler" --quiet projects/desktop/terminal/main.mlx -o "$work/bin/vector"
"$compiler" --quiet tools/wayland-test-host/main.mlx -o "$work/bin/test-host"
"$compiler" --quiet projects/desktop/ipc/main.mlx -o "$work/bin/synapse"
"$compiler" --quiet projects/desktop/notifications/main.mlx -o "$work/bin/beacon"
"$compiler" --quiet projects/desktop/notifications/notify.mlx -o "$work/bin/mlx-notify"
cp "$(command -v gdbus)" "$work/bin/horizon"
cp "$(command -v gdbus)" "$work/elsewhere/horizon"
xkbcli compile-keymap --layout us > "$work/us.xkb"
cat > "$work/services/org.freedesktop.Notifications.service" <<SERVICE
[D-BUS Service]
Name=org.freedesktop.Notifications
Exec=$work/bin/beacon --verbose
SERVICE

# What runs in the session: each call's answer into a file of its own.
cat > "$work/session.sh" <<SCRIPT
#!/bin/sh
out="$work/out"
own() { "\$1" call --session --timeout 10 --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method "org.mlx.Notifications.\$2" \$3 > "\$out/\$4" 2>&1; echo "status \$?" >> "\$out/\$4"; }
std() { "\$1" call --session --timeout 10 --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method "org.freedesktop.Notifications.\$2" \$3 > "\$out/\$4" 2>&1; echo "status \$?" >> "\$out/\$4"; }
sleep 2
"$work/bin/mlx-notify" -p -a Bank -t 0 "Anmeldecode" "Ihr Code ist 271828" > "\$out/first-id" 2>&1
own gdbus List "" list-gdbus
own "$work/elsewhere/horizon" List "" list-elsewhere
own gdbus SetDoNotDisturb true dnd-gdbus
own gdbus Dismiss 1 dismiss-gdbus
own gdbus ClearHistory "" clear-gdbus
own gdbus MarkRead "" read-gdbus
std gdbus CloseNotification 1 close-gdbus
std gdbus GetCapabilities "" capabilities-gdbus
"$work/bin/mlx-notify" -p -r 1 -a Fremd -t 0 "Ersetzt" "von einem anderen Programm" > "\$out/replace-id" 2>&1
own "$work/bin/horizon" List "" list-bar
std "$work/bin/horizon" CloseNotification 1 close-bar
own "$work/bin/horizon" SetDoNotDisturb true dnd-bar
own "$work/bin/horizon" ClearHistory "" clear-bar
own "$work/bin/horizon" List "" list-bar-after
exec "$work/bin/vector"
SCRIPT
chmod +x "$work/session.sh"
printf 'wait 14000\nclose\n' > "$work/host.script"
XDG_RUNTIME_DIR=$runtime "$work/bin/test-host" host-nr "$work/us.xkb" "$work/host.script" > "$work/host.log" 2>&1 &
host_pid=$!
for _ in $(seq 1 50); do [[ -S "$runtime/host-nr" ]] && break; sleep 0.1; done
status=0
env -i PATH="$PATH" HOME="$work/home" XDG_RUNTIME_DIR="$runtime" XDG_CONFIG_HOME="$work/config" XDG_DATA_HOME="$work/none" XDG_DATA_DIRS="$work/none" \
    WAYLAND_DISPLAY=host-nr MLX_CANVAS=cpu LANG=de_DE.UTF-8 \
    timeout 90 "$work/bin/synapse" --verbose --address "$runtime/bus" --services "$work/services" --run \
    "$work/bin/kepler" --backend nested --session --verbose --no-fps --renderer cpu --socket nested-nr \
    --terminal "$work/bin/vector" --launcher none --dock none --topbar none --run "$work/session.sh" > "$work/session.log" 2>&1 || status=$?
wait "$host_pid" || fail "the test host failed" "$work/host.log"
log="$work/session.log"
[[ $status -eq 0 ]] || fail "the session ended with status $status" "$log"
grep -q '^notifyd: notification 1 "Anmeldecode"$' "$log" || fail "beacon did not take the first notification" "$log"
[[ "$(head -n 1 "$work/out/first-id")" == 1 ]] || fail "the first notification is not id 1" "$work/out/first-id"

for answer in list-gdbus list-elsewhere dnd-gdbus dismiss-gdbus clear-gdbus read-gdbus; do
    grep -q "AccessDenied" "$work/out/$answer" || fail "$answer: no AccessDenied" "$work/out/$answer"
    grep -q "271828\|Anmeldecode" "$work/out/$answer" && fail "$answer: the notification's text went to a program that is not the top bar" "$work/out/$answer"
done
grep -q "^notifyd: do not disturb on$" "$log" && [[ "$(grep -c '^notifyd: do not disturb on$' "$log")" -gt 1 ]] && fail "Do Not Disturb was switched by an ordinary program" "$log"
echo "ok   org.mlx.Notifications is refused to an ordinary program and to a horizon that is not beside the bus: no list, no Do Not Disturb, no dismissing, no clearing"
grep -q "AccessDenied" "$work/out/close-gdbus" || fail "CloseNotification of another program's notification was not refused" "$work/out/close-gdbus"
echo "ok   CloseNotification of another program's notification is refused"
grep -q "'body'" "$work/out/capabilities-gdbus" || fail "an ordinary program could not read the capabilities" "$work/out/capabilities-gdbus"
[[ "$(head -n 1 "$work/out/replace-id")" == 2 ]] || fail "Notify with another program's id in replaces_id did not get an id of its own ($(head -n 1 "$work/out/replace-id"))" "$log"
echo "ok   an ordinary program notifies and reads the capabilities; replaces_id with another program's id makes a notification of its own"
grep -q "Anmeldecode" "$work/out/list-bar" && grep -q "271828" "$work/out/list-bar" && grep -q "Ersetzt" "$work/out/list-bar" || fail "the top bar did not get the list with both notifications: so the first was still there after the refused calls" "$work/out/list-bar"
grep -q "^status 0$" "$work/out/close-bar" || fail "the top bar could not close a notification" "$work/out/close-bar"
grep -q "^status 0$" "$work/out/dnd-bar" && grep -q "^status 0$" "$work/out/clear-bar" || fail "the top bar could not switch Do Not Disturb or clear the list" "$work/out/clear-bar"
[[ "$(grep -c '^notifyd: do not disturb on$' "$log")" == 1 ]] || fail "Do Not Disturb was not switched exactly once (by the bar)" "$log"
grep -q "Anmeldecode" "$work/out/list-bar-after" && fail "the list was not cleared by the top bar" "$work/out/list-bar-after"
grep -q "^(true, " "$work/out/list-bar-after" || fail "the bar's list after its changes does not say Do Not Disturb is on" "$work/out/list-bar-after"
echo "ok   the top bar's program beside the bus lists them with their texts, closes one, switches Do Not Disturb and clears the list"
grep -q "^ipc: horizon may use notifications.manage$" "$log" || fail "the bus did not decide notifications.manage for the top bar" "$log"
grep -q "^ipc: gdbus may not use notifications.manage$" "$log" || fail "the bus did not refuse gdbus notifications.manage" "$log"
echo "ok   the bus decided it: horizon may use notifications.manage, gdbus may not"
echo "check_notification_rights: all passed"
