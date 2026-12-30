#!/usr/bin/env bash
# What a refused password costs at sentinel, held by the clock.
#
# sentinel sends a refused Login or Unlock its "no" two seconds after the
# check and looks at no other Login or Unlock before that moment: the gate
# is the service's, so asking on several connections at once, closing a
# connection and asking again, or asking for another user buys no faster
# guess. Nothing else waits for the gate: ListUsers is answered at once
# while a "no" is held back.
#
# tools/login-test/delay-client.mlx asks on connections of its own and
# says when each answer came; the times are held against the rule here. A
# private system bus and private account files; no session starts.
#
# Usage: tools/check_login_delay.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
command -v unshare > /dev/null || { echo "check_login_delay.sh: needs unshare (util-linux)" >&2; exit 2; }

# The system bus and sentinel take root's word for who they are. They get
# it inside a private user namespace: the check never needs host root.
if [[ $(id -u) != 0 ]]; then
    unshare --user --map-root-user true 2> /dev/null || { echo "check_login_delay.sh: user namespaces are unavailable" >&2; exit 2; }
    exec unshare --user --map-root-user -- "$0" "$compiler"
fi

work=$(mktemp -d)
chmod 755 "$work"
bus_pid=""
login_pid=""
cleanup() {
    [[ -n "$login_pid" ]] && kill "$login_pid" 2> /dev/null || true
    [[ -n "$bus_pid" ]] && kill "$bus_pid" 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT

"$compiler" --quiet projects/desktop/ipc/main.mlx -o "$work/synapse"
"$compiler" --quiet projects/desktop/login/main.mlx -o "$work/sentinel"
"$compiler" --quiet tools/login-test/delay-client.mlx -o "$work/login-delay-test"

cat > "$work/passwd" <<'PASSWD'
mlx-test:x:1000:1000:MLX Test:/nonexistent:/bin/sh
mlx-two:x:1003:1003:MLX Two:/nonexistent:/bin/sh
mlx-three:x:1004:1004:MLX Three:/nonexistent:/bin/sh
PASSWD
printf 'mlx-test:x:1000:mlx-test\n' > "$work/group"
# (The password of all three is "test-password"; it is sent once, behind a
# refusal, where the session it asks for cannot start.)
hash='$6$mlxlogintestsalt$/D8RVzVywVfzqDWu6Wm7IjBcNOG2nnjZYQF075LGH3qLA9EwBUX5j5nxpAnuoS7QeGMw1xLBsOI3j/1DSu65I0:20000:0:99999:7:::'
printf 'mlx-test:%s\nmlx-two:%s\nmlx-three:%s\n' "$hash" "$hash" "$hash" > "$work/shadow"
chmod 600 "$work/shadow"
mkdir "$work/runtime"

export DBUS_SYSTEM_BUS_ADDRESS="unix:path=$work/bus"
printf 'allow login-delay-test use login.session\n' > "$work/policy.conf"
"$work/synapse" --system --address "$work/bus" --policy "$work/policy.conf" > "$work/bus.log" 2>&1 &
bus_pid=$!
for _ in $(seq 1 50); do [[ -S "$work/bus" ]] && break; sleep 0.1; done
[[ -S "$work/bus" ]] || { echo "FAIL the system bus did not come up" >&2; cat "$work/bus.log" >&2; exit 1; }
"$work/sentinel" --verbose --passwd "$work/passwd" --shadow "$work/shadow" --group "$work/group" --runtime-dir "$work/runtime" --tty none --test-device-null > "$work/login.log" 2>&1 &
login_pid=$!
for _ in $(seq 1 50); do grep -q 'on the system bus' "$work/login.log" 2> /dev/null && break; sleep 0.1; done
grep -q 'on the system bus' "$work/login.log" || { echo "FAIL sentinel did not come up" >&2; cat "$work/login.log" >&2; exit 1; }

# ask NAME STEP...: one run of the client, its lines in $work/NAME.out.
# The pause after it lets the gate of the run's last refusal open.
ask() {
    local name=$1
    shift
    "$work/login-delay-test" "$@" > "$work/$name.out" || { echo "FAIL the client could not ask ($name)" >&2; cat "$work/$name.out" >&2; exit 1; }
    sleep 0.3
}

ask one login 0 mlx-test wrong wait
ask others login 0 mlx-test wrong sleep 300 list 1 wait
ask users login 0 mlx-test w1 login 1 mlx-two w2 login 2 mlx-three w3 wait
ask again login 0 mlx-test w1 sleep 300 close 0 login 1 mlx-test w2 wait
ask same login 0 mlx-test a login 0 mlx-test b login 0 mlx-test c wait
ask twice login 0 mlx-test a sleep 100 close 0 login 1 mlx-test b sleep 100 close 1 login 2 mlx-test c wait
ask kinds login 0 mlx-test w sleep 300 login 1 mlx-missing x unlock 2 mlx-test y wait
ask many login 0 mlx-test a login 1 mlx-test a login 2 mlx-test a login 3 mlx-test a login 4 mlx-test a login 5 mlx-test a login 6 mlx-test a login 7 mlx-test a login 0 mlx-two a login 1 mlx-two a sleep 4500
# (The gate of the last run's refusal opens, and what it left waiting is
# dropped with its askers, before the next ones are timed from an open gate.)
sleep 2.5
# The right password behind a wrong one learns nothing sooner either: it
# is looked at when the gate opens. (The session it asks for cannot start
# here, so its answer is "false" at once then; "true" would do as well.)
ask right login 0 mlx-test wrong sleep 300 login 1 mlx-test test-password wait
sleep 2.5
# Guesses in three waves, the askers of the first two gone before any
# answer: four at once and closed, four more with two of them closed, two
# more. One guess is looked at every two seconds whoever stays to hear.
ask waves login 0 mlx-test a login 1 mlx-two a login 2 mlx-three a login 3 mlx-test b sleep 150 close 0 close 1 close 2 close 3 login 4 mlx-test c login 5 mlx-two c login 6 mlx-three c login 7 mlx-test d sleep 150 close 4 close 5 login 0 mlx-test e login 1 mlx-test f sleep 6500

python3 - "$work" <<'PY'
import pathlib, sys

work = pathlib.Path(sys.argv[1])

def answers(name):
    """The run's answers: number -> (member, at, took, result)."""
    found = {}
    for line in (work / f"{name}.out").read_text().splitlines():
        words = line.split()
        if words and words[0] == "answer":
            found[int(words[1])] = (words[2], int(words[3]), int(words[4]), words[5])
    return found

def fail(text, name):
    print(f"FAIL {text}:", file=sys.stderr)
    print((work / f"{name}.out").read_text(), file=sys.stderr)
    sys.exit(1)

DELAY = 2000

# A refused password is told no sooner than two seconds after it was asked.
one = answers("one")
if one.get(1, ("", 0, 0, ""))[3] != "false" or one[1][2] < DELAY:
    fail("a wrong password was not refused two seconds late", "one")
print(f"ok   a wrong password is refused after {one[1][2]} ms")

# Nobody else waits for it.
others = answers("others")
if 2 not in others or others[2][0] != "ListUsers" or others[2][3] != "reply" or others[2][2] >= 500:
    fail("ListUsers waited for another caller's refused password", "others")
if others.get(1, ("", 0, 0, ""))[3] != "false" or others[1][2] < DELAY:
    fail("the refusal beside ListUsers came early", "others")
print(f"ok   ListUsers is answered in {others[2][2]} ms while a refusal is held back")

# The k-th refusal of a run comes no sooner than k times two seconds
# after the run began, however the guesses are spread.
def spaced(name, what, expected):
    found = answers(name)
    refused = sorted(at for (_, at, _, result) in found.values() if result == "false")
    if any(result == "true" for (_, _, _, result) in found.values()):
        fail(f"{what}: a wrong password was accepted", name)
    if len(refused) != expected:
        fail(f"{what}: {len(refused)} refusals, not {expected}", name)
    for place, at in enumerate(refused):
        if at < DELAY * (place + 1):
            fail(f"{what}: refusal {place + 1} came after {at} ms", name)
    print(f"ok   {what}: refusals after {', '.join(str(at) for at in refused)} ms")

spaced("users", "three users on three connections at once", 3)
spaced("same", "three guesses on one connection at once", 3)
spaced("kinds", "an unknown user and an unlock behind a refusal", 3)

# Closing the connection and asking again does not open the gate: the
# answer that is heard is the second refusal at the earliest.
for name, number, what in (("again", 2, "asked again after closing"), ("twice", 3, "asked again after closing twice")):
    found = answers(name)
    if found.get(number, ("", 0, 0, ""))[3] != "false" or found[number][1] < 2 * DELAY:
        fail(f"{what}: the gate did not hold", name)
    print(f"ok   {what}: refused after {found[number][1]} ms")

# Ten guesses from eight connections, watched for four and a half
# seconds: two refusals at most are out by then, none of them early, and
# what does not fit the waiting places is turned away unlooked-at.
many = answers("many")
refused = sorted(at for (_, at, _, result) in many.values() if result == "false")
if any(result == "true" for (_, _, _, result) in many.values()) or len(refused) > 2 or any(at < DELAY * (place + 1) for place, at in enumerate(refused)):
    fail("ten guesses at once came faster than one in two seconds", "many")
busy = sum(1 for (_, _, _, result) in many.values() if result == "org.mlx.Login.Error.Busy")
print(f"ok   ten guesses at once: {len(refused)} refusals in 4.5 s (after {', '.join(str(at) for at in refused)} ms), {busy} turned away as busy")

# The right password asked 300 ms into a refusal: no answer of any kind
# before the gate opens (a "yes" sooner would tell a guesser which of
# several guesses sent together was the one).
right = answers("right")
if right.get(1, ("", 0, 0, ""))[3] != "false" or right[1][1] < DELAY:
    fail("the refusal before the right password came early", "right")
if 2 not in right or right[2][3] not in ("true", "false") or right[2][1] < DELAY:
    fail("the right password behind a refusal was looked at before the gate opened", "right")
print(f"ok   the right password behind a refusal is answered after {right[2][1]} ms, when the gate opens")

# Three waves with the first askers gone: the first guess looked at was
# one nobody stayed to hear, so the k-th refusal that is heard comes no
# sooner than k + 1 times two seconds after the run began.
waves = answers("waves")
heard = sorted(at for (_, at, _, result) in waves.values() if result == "false")
if any(result == "true" for (_, _, _, result) in waves.values()) or len(heard) > 2 or any(at < DELAY * (place + 2) for place, at in enumerate(heard)):
    fail("guesses in waves with their askers gone came faster than one in two seconds", "waves")
print(f"ok   ten guesses in three waves, the first askers gone: {len(heard)} refusals heard in 6.8 s (after {', '.join(str(at) for at in heard)} ms)")
PY

kill -0 "$login_pid" 2> /dev/null || { echo "FAIL sentinel did not stay up" >&2; cat "$work/login.log" >&2; exit 1; }
! grep -Eq 'wrong|w1|w2|w3|test-password' "$work/login.log" "$work/bus.log" || { echo "FAIL a password reached a log" >&2; exit 1; }
echo "all sentinel delay checks passed"
