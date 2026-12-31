#!/usr/bin/env bash
# Control's Apps page (projects/desktop/settings/permissions.mlx) and a
# session bus that is slow: the page asks MLXIPC for the apps' permissions
# every second and sends it every choice, and takes the answers when they
# are there; it does not wait for them on the window's thread. The page
# runs here without its window (tests/support/apps_page.mlx, under
# Control's name beside the bus, which is what gives it ipc.manage),
# against synapse:
#
#   - the list as the bus has it, and a choice (SetPermission) that is in
#     ipc.conf and in the list the page asks for after the answer;
#   - a choice the bus refuses: its reason is the page's;
#   - the bus stopped (SIGSTOP) for three seconds of the page's ticks: no
#     step of the page takes longer than 100 ms (the page waited a
#     second for the bus in every second, and two at a choice), and after
#     its second the page says there is no MLXIPC; the bus runs again and
#     the list is there again.
#
#   tools/check_apps_page.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}

work=$(mktemp -d)
bus_pid=
page_pid=
cleanup() {
    [[ -n "$page_pid" ]] && kill "$page_pid" 2> /dev/null || true
    if [[ -n "$bus_pid" ]]; then kill -CONT "$bus_pid" 2> /dev/null || true; kill "$bus_pid" 2> /dev/null || true; fi
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -n "${2:-}" && -f "$2" ]] && tail -n 30 "$2" >&2; exit 1; }

mkdir -p "$work/bin" "$work/config/mlx" "$work/state"
mkdir -m 700 "$work/runtime"
"$compiler" --quiet projects/desktop/ipc/main.mlx -o "$work/bin/synapse"
"$compiler" --quiet tests/support/apps_page.mlx -o "$work/bin/control"
export XDG_RUNTIME_DIR="$work/runtime" XDG_CONFIG_HOME="$work/config" XDG_STATE_HOME="$work/state"
export XDG_DATA_HOME="$work/none" XDG_DATA_DIRS="$work/none"
printf 'allow org.example.Player use audio.record\ndeny org.example.Other use audio.monitor\n' > "$XDG_CONFIG_HOME/mlx/ipc.conf"

"$work/bin/synapse" --verbose > "$work/bus.log" 2>&1 &
bus_pid=$!
for _ in $(seq 1 100); do [[ -S "$XDG_RUNTIME_DIR/bus" ]] && break; sleep 0.1; done
[[ -S "$XDG_RUNTIME_DIR/bus" ]] || fail "the bus does not listen" "$work/bus.log"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"

# The longest step of a run, from its last line.
longest() { sed -n 's/^steps [0-9]* longest \([0-9]*\) ms$/\1/p' "$1"; }
quick() {
    local most
    most=$(longest "$1")
    [[ -n "$most" ]] || fail "$2: the page did not finish" "$1"
    [[ "$most" -le 100 ]] || fail "$2: a step of the page took $most ms" "$1"
}

timeout 20 "$work/bin/control" list > "$work/list.out" 2>&1 || fail "the page got no list" "$work/list.out"
grep -qx "org.example.Player audio.record allow" "$work/list.out" && grep -qx "org.example.Other audio.monitor deny" "$work/list.out" || fail "the list is not the bus's" "$work/list.out"
quick "$work/list.out" "the list"
echo "ok   the page has the list the bus has"

timeout 20 "$work/bin/control" change org.example.Player audio.record deny > "$work/change.out" 2>&1 || fail "the page made no change" "$work/change.out"
grep -qx "deny org.example.Player use audio.record" "$XDG_CONFIG_HOME/mlx/ipc.conf" || fail "the choice is not in ipc.conf: $(cat "$XDG_CONFIG_HOME/mlx/ipc.conf")" "$work/change.out"
grep -qx "org.example.Player audio.record deny" "$work/change.out" || fail "the list after the choice does not show it" "$work/change.out"
grep -q "^problem" "$work/change.out" && fail "a choice that was made left a problem on the page" "$work/change.out"
quick "$work/change.out" "a choice"
echo "ok   a choice is the bus's rule and in the list the page asks for after its answer"

timeout 20 "$work/bin/control" change org.example.Player audio.record nonsense > "$work/refused.out" 2>&1 || fail "the page ended on a refused choice" "$work/refused.out"
grep -q "^problem ." "$work/refused.out" || fail "a refused choice left no reason on the page" "$work/refused.out"
grep -qx "org.example.Player audio.record deny" "$work/refused.out" || fail "a refused choice changed the list" "$work/refused.out"
quick "$work/refused.out" "a refused choice"
echo "ok   a choice the bus refuses: its reason is on the page, the list as it was"

# The bus stopped while the page is shown.
# (The page's two ends are taken at once under numbers of our own: bash
# forgets PAGE the moment the program ends, and a page that ended early
# is then told as that, with what it said, not as an unbound variable.)
coproc PAGE { "$work/bin/control" stalled 2>&1; }
page_pid=$PAGE_PID
{ exec {page_out}<&"${PAGE[0]:-}" {page_in}>&"${PAGE[1]:-}"; } 2> /dev/null || fail "the page ended before it was asked anything" "$work/bus.log"
read -r -t 10 line <&"$page_out" && [[ "$line" == ready ]] || fail "the page was not ready: ${line:-nothing}" "$work/bus.log"
kill -STOP "$bus_pid"
start=$(date +%s%N)
echo go >&"$page_in"
: > "$work/stalled.out"
while read -r -t 15 line <&"$page_out"; do
    [[ "$line" == stalled ]] && break
    echo "$line" >> "$work/stalled.out"
done
spent=$(( ($(date +%s%N) - start) / 1000000 ))
kill -CONT "$bus_pid"
[[ "${line:-}" == stalled ]] || fail "the page did not come through three seconds of a stopped bus" "$work/stalled.out"
[[ "$spent" -lt 3600 ]] || fail "three seconds of ticks took $spent ms with the bus stopped" "$work/stalled.out"
grep -qx "shown as no MLXIPC" "$work/stalled.out" || fail "the page did not say that the bus is silent" "$work/stalled.out"
echo go >&"$page_in"
while read -r -t 15 line <&"$page_out"; do echo "$line" >> "$work/stalled.out"; done
wait "$page_pid" 2> /dev/null || fail "the page ended badly after the bus ran again" "$work/stalled.out"
page_pid=
grep -qx "again MLXIPC" "$work/stalled.out" || fail "the list did not come back when the bus ran again" "$work/stalled.out"
quick "$work/stalled.out" "the bus stopped"
echo "ok   the bus stopped for three seconds of the page: no step over $(longest "$work/stalled.out") ms, the page says so after a second, and the list is back when the bus runs"

echo "All Apps page checks passed."
