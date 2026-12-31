#!/usr/bin/env bash
# Checks aurora's account/session model without a real password or
# the host's account database. The UI itself is compiled here; the
# compositor check exercises it as a Wayland client.
#
# Then the window against a stand-in login service
# (tools/lock-login-test, which holds a refusal back two seconds as
# sentinel does), in the nested compositor under tools/wayland-test-host:
# aurora asks for the accounts and for the login without waiting on its
# window's thread, so the longest time its loop did not look at its events
# (MLX_LOOP_SAY) stays under half a second, the card says that the
# password is being checked, a key typed meanwhile does not reach the next
# password, and the right password ends the greeter. Needs an xkb keymap
# for the host (xkbcli's, or brix-keymap's from the host's XKB data);
# without one that part is skipped, and said so.
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (head), and after it the
# rest of the pipe: its writer writes all it has (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-$(tools/ensure_compiler.sh)}
work=$(mktemp -d)
bus_pid=
login_pid=
host_pid=
cleanup() {
    [[ -z "$host_pid" ]] || kill "$host_pid" 2> /dev/null || true
    [[ -z "$login_pid" ]] || kill "$login_pid" 2> /dev/null || true
    [[ -z "$bus_pid" ]] || kill "$bus_pid" 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT

"$compiler" --quiet projects/desktop/greeter/main.mlx -o "$work/aurora"
"$compiler" --quiet tools/greeter-test/model.mlx -o "$work/model"

mkdir -p "$work/home/wayland-sessions" "$work/system/wayland-sessions"
cat > "$work/home/wayland-sessions/mlx.desktop" <<'ENTRY'
[Desktop Entry]
Name=Mlx Desktop
Name[de]=Mlx Arbeitsfläche
Exec=/opt/mlx/bin/mlx-session
Type=Application
ENTRY
cat > "$work/system/wayland-sessions/other.desktop" <<'ENTRY'
[Desktop Entry]
Name=Other Desktop
Exec=/opt/other/session
Type=Application
ENTRY
cat > "$work/system/wayland-sessions/mlx.desktop" <<'ENTRY'
[Desktop Entry]
Name=Duplicate must lose
Exec=/wrong/session
Type=Application
ENTRY
cat > "$work/system/wayland-sessions/unsafe.desktop" <<'ENTRY'
[Desktop Entry]
Name=Has arguments
Exec=/bin/sh -c something
Type=Application
ENTRY
cat > "$work/system/wayland-sessions/hidden.desktop" <<'ENTRY'
[Desktop Entry]
Name=Hidden
Exec=/hidden/session
Type=Application
Hidden=true
ENTRY

model=$(env -i HOME="$work/empty-home" XDG_DATA_HOME="$work/home" XDG_DATA_DIRS="$work/system" LANG=de_DE.UTF-8 "$work/model")
expected=$(printf 'session Mlx Arbeitsfläche /opt/mlx/bin/mlx-session\nsession Other Desktop /opt/other/session\nselected Mlx Arbeitsfläche /opt/mlx/bin/mlx-session\nselected-next Other Desktop /opt/other/session\nselected-wrap Mlx Arbeitsfläche /opt/mlx/bin/mlx-session\nusers alice Alice Example /home/alice /bin/flux\nsecret ******\nwiped yes')
[[ "$model" == "$expected" ]] || {
    echo "FAIL greeter model:" >&2
    printf '%s\n' "$model" >&2
    exit 1
}
echo "ok   greeter discovers localized sessions, ignores duplicates and unsafe commands"
echo "ok   greeter selects the preferred session and cycles through every discovered session"
echo "ok   greeter parses ListUsers data and masks then wipes its password field"

if ! command -v xkbcli > /dev/null && [[ ! -f /usr/share/X11/xkb/rules/evdev ]]; then
    echo "skip the greeter's window against a login service: no xkb keymap for the test host"
    echo "all aurora checks passed"
    exit 0
fi

"$compiler" --quiet projects/desktop/compositor/main.mlx -o "$work/kepler"
"$compiler" --quiet projects/desktop/ipc/main.mlx -o "$work/synapse"
"$compiler" --quiet tools/lock-login-test/main.mlx -o "$work/lock-login-test"
"$compiler" --quiet tools/wayland-test-host/main.mlx -o "$work/test-host"
if command -v xkbcli > /dev/null; then
    xkbcli compile-keymap --layout us > "$work/us.xkb"
else
    "$compiler" --quiet projects/brix/tools/keymap/main.mlx -o "$work/brix-keymap"
    "$work/brix-keymap" us "$work/us.xkb"
fi

export XDG_RUNTIME_DIR="$work/runtime"
export XDG_CONFIG_HOME="$work/config"
mkdir -m 700 "$XDG_RUNTIME_DIR"
mkdir -p "$XDG_CONFIG_HOME/mlx"

"$work/synapse" --verbose --address "$work/system-bus" > "$work/ipc.log" 2>&1 &
bus_pid=$!
for _ in $(seq 1 50); do [[ -S "$work/system-bus" ]] && break; sleep 0.1; done
[[ -S "$work/system-bus" ]] || { echo "FAIL synapse did not open its socket" >&2; exit 1; }
LOCK_LOGIN_TEST_DELAY=2000 DBUS_SYSTEM_BUS_ADDRESS="unix:path=$work/system-bus" "$work/lock-login-test" > "$work/login.log" 2>&1 &
login_pid=$!
for _ in $(seq 1 50); do grep -q '^lock-login-test: ready$' "$work/login.log" 2> /dev/null && break; sleep 0.1; done
grep -q '^lock-login-test: ready$' "$work/login.log" || { cat "$work/login.log" >&2; exit 1; }

# A wrong password, a key while it is checked, then the right password.
cat > "$work/greeter.script" <<SCRIPT
wait 3000
type wrong
enter
wait 1000
shot $work/checking.ppm
type x
wait 1800
shot $work/denied.ppm
type right-pass
enter
wait 1500
close
SCRIPT
"$work/test-host" host-greeter "$work/us.xkb" "$work/greeter.script" > "$work/host.log" 2>&1 &
host_pid=$!
for _ in $(seq 1 50); do [[ -S "$XDG_RUNTIME_DIR/host-greeter" ]] && break; sleep 0.1; done

MLX_LOOP_SAY=1 LANG=en_US.UTF-8 XDG_DATA_HOME="$work/home" XDG_DATA_DIRS="$work/system" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$work/system-bus" \
    WAYLAND_DISPLAY=host-greeter timeout 30 "$work/kepler" --verbose --renderer cpu \
    --socket nested-greeter --no-fps --run "$work/aurora" > "$work/compositor.log" 2>&1 || true
wait "$host_pid" || true
host_pid=

grep -qx 'login tester 5 bytes: denied' "$work/login.log" || { echo "FAIL the wrong password did not reach the login service:" >&2; cat "$work/login.log" "$work/compositor.log" >&2; exit 1; }
# (11 bytes here would be the key typed while the first one was checked.)
grep -qx 'login tester 10 bytes: allowed' "$work/login.log" || { echo "FAIL the right password after a refusal was not the one sent:" >&2; cat "$work/login.log" >&2; exit 1; }
grep -Eqx 'ipc: :1\.[0-9]+ is aurora \(mlx\)' "$work/ipc.log" || { echo "FAIL aurora did not speak the native wire to the bus" >&2; cat "$work/ipc.log" >&2; exit 1; }
! grep -Fq 'right-pass' "$work/login.log" "$work/compositor.log" "$work/ipc.log" || { echo "FAIL a password reached a log" >&2; exit 1; }
away=$(sed -n 's/^loop: longest away from its events \([0-9]*\) us.*/\1/p' "$work/compositor.log" | to_end head -1)
[[ -n "$away" ]] || { echo "FAIL aurora did not end by itself after the login (or did not say how long its loop was away)" >&2; cat "$work/compositor.log" >&2; exit 1; }
(( away < 500000 )) || { echo "FAIL aurora's loop was away from its events for $away us while the login service answered" >&2; exit 1; }
cmp -s "$work/checking.ppm" "$work/denied.ppm" && { echo "FAIL the card did not change between the checking and the refusal" >&2; exit 1; }
echo "ok   the greeter's window stays alive while the login service holds its answer back (away $away us at most), drops keys typed meanwhile, and ends when the session started"
echo "all aurora checks passed"
