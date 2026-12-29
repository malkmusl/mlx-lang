#!/usr/bin/env bash
# MLXIPC's direct channel (org.mlx.IPC.Connect) on brixOS's native
# interface, in QEMU: the host's tools/check_ipc.sh for what brixOS does
# its own way. A program that asks synapse for a channel of its own to a
# service gets the two ends of a native channel (channel_pair; each end
# moved to its receiver in a channel message), not a socket pair. std.ipc
# and std.audio stand on it, and so does every check of sound in brixOS:
#
#   1. the kernel, flux, synapse, mlx-ipc, resonance, mlx-audio and a boot
#      image build; MLX Audio's service file (the tree's
#      org.mlx.Audio.service.in, filled in for /system/programs) is in the
#      image at /system/share/mlx/dbus-1/services;
#   2. synapse at /temporary/bus with that services directory: a call to
#      org.mlx.Audio, which nobody owns, starts resonance ("ipc: starting
#      org.mlx.Audio: /system/programs/resonance"), is held meanwhile and
#      is answered by resonance once it owns the name;
#   3. `mlx-audio status` is answered over a direct channel ("ipc: a direct
#      channel from :1.N to org.mlx.Audio"), `mlx-audio tone` writes a
#      second of a tone to resonance over one (96000 bytes of samples,
#      where a channel message takes 1024), and `mlx-audio record` reads a
#      second back over one (192000 bytes). resonance has no sound device
#      here: it takes and gives the streams at its period's pace all the
#      same, the tone's tool ends once the server said all of it was
#      played, and the recording's says the frames it got;
#   4. two native programs: `mlx-ipc --native serve` owns a name,
#      `mlx-ipc --native connect` gets its greeting through a direct
#      channel, and `mlx-ipc --native chbench` calls it over one with
#      strings of 20000 bytes, which come back: messages of many channel
#      messages in each direction;
#   5. the serving program ended while a client calls it over a direct
#      channel: the client ends too, saying so; resonance ended by its
#      process id while nothing plays: its name is free, the next
#      `mlx-audio status` starts it again (StartServiceByName) and is
#      answered; and synapse took the end of the one that ended, so that
#      its place in the kernel's table is free. No program hangs: every
#      wait here has a deadline;
#   6. `synapse --services DIR --start org.mlx.Audio --run PROGRAM`, as a
#      person's session starts it, beside the first bus (which listens at
#      $XDG_RUNTIME_DIR/bus: this one takes $XDG_RUNTIME_DIR/mlx-ipc-PID):
#      resonance is started with the bus, the program finds its bus by
#      DBUS_SESSION_BUS_ADDRESS and is answered by that resonance over a
#      direct channel, and synapse ends when the program ends, with its
#      status; the resonance it started sees its bus go and ends too;
#   7. neither synapse, mlx-ipc, mlx-audio nor resonance made a call of
#      the Linux layer (the kernel's log names each: "linux call: PROGRAM
#      ...").
#
#   tools/check_brix_ipc.sh [compiler]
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
services=/system/share/mlx/dbus-1/services
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix projects/coreutils/cat/main.mlx -o "$work/cat"
"$compiler" --quiet $brix projects/desktop/ipc/main.mlx -o "$work/synapse"
"$compiler" --quiet $brix projects/desktop/ipc/tool.mlx -o "$work/mlx-ipc"
"$compiler" --quiet $brix projects/desktop/audio/main.mlx -o "$work/resonance"
"$compiler" --quiet $brix projects/desktop/audio/tool.mlx -o "$work/mlx-audio"
"$compiler" --quiet $brix tests/support/uncollected.mlx -o "$work/uncollected"
sed 's|@BINDIR@|/system/programs|g' projects/desktop/audio/org.mlx.Audio.service.in > "$work/org.mlx.Audio.service"
grep -qx 'Exec=/system/programs/resonance' "$work/org.mlx.Audio.service" || fail "1: MLX Audio's service file does not start /system/programs/resonance" "$work/org.mlx.Audio.service"
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "cat=$work/cat" \
    "synapse=$work/synapse" "mlx-ipc=$work/mlx-ipc" "resonance=$work/resonance" "mlx-audio=$work/mlx-audio" "uncollected=$work/uncollected" \
    "share/mlx/dbus-1/services/org.mlx.Audio.service=$work/org.mlx.Audio.service"
echo "ok   1: the kernel, flux, synapse, mlx-ipc, resonance, mlx-audio and a boot image with MLX Audio's service file build"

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
# $work/out (its exit status as the last line, "exit N"). A command that
# does not end fails the check after wait_for's 60 s.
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
# about a second apart.
until_seen() {
    local tries=0 most=${3:-20}
    while true; do
        run "$1"
        grep -q -- "$2" "$work/out" && return 0
        (( ++tries < most )) || return 1
        sleep 1
    done
}
# Runs $1 until its output has no line matching $2, likewise.
until_gone() {
    local tries=0 most=${3:-20}
    while true; do
        run "$1"
        grep -qx 'exit 0' "$work/out" && ! grep -q -- "$2" "$work/out" && return 0
        (( ++tries < most )) || return 1
        sleep 1
    done
}

# synapse's log (--verbose) into $work/bus.log.
bus_log() {
    run "cat /temporary/bus.log"
    cp "$work/out" "$work/bus.log"
}
# Waits (up to 10 s) until synapse's log names $1 direct channels to
# org.example.Native; how many it names is in $channels.
channels=0
until_channels() {
    local tries=0
    while true; do
        bus_log
        channels=$(grep -Ecx 'ipc: a direct channel from :1\.[0-9]+ to org\.example\.Native' "$work/bus.log" || true)
        [[ $channels == "$1" ]] && return 0
        (( ++tries < 10 )) || return 1
        sleep 1
    done
}
# What a failure of ours has to show: what the command said ($work/out as
# it is now), the end of synapse's log, and the calls of the Linux layer
# the kernel's log names for our programs, into $work/why.
ours='synapse|mlx-ipc|mlx-audio|resonance'
why() {
    { echo "--- the command"; cat "$work/out"; } > "$work/why"
    bus_log
    { echo "--- synapse's log (its end)"; tail -n 15 "$work/bus.log"; } >> "$work/why"
    run "cat /devices/klog"
    { echo "--- calls of the Linux layer (the kernel's log)"; grep -E "^linux call: ($ours) " "$work/out" || echo "(none)"; } >> "$work/why"
}

wait_for '^brixOS: kernel at 0x200000'

run "export DBUS_SESSION_BUS_ADDRESS=unix:path=/temporary/bus"
run "export XDG_RUNTIME_DIR=/temporary"
# (The policy: who records asks first, and nobody is there to answer.)
run "echo allow mlx-audio use audio.record > /temporary/ipc.conf"
run "synapse --verbose --address /temporary/bus --policy /temporary/ipc.conf --services $services > /temporary/bus.log 2>&1 &"
until_seen "mlx-ipc names" '^org.freedesktop.DBus$' || fail "2: synapse does not answer at /temporary/bus: $(cat "$work/out")"

# 2. A call to a name nobody owns starts its service. (resonance answers
# on the bus only what MLX Audio's clients ask there: org.mlx.Echo.Echo is
# an unknown method to it, and that error is its answer to the call.)
run "mlx-ipc names"
! grep -qx 'org.mlx.Audio' "$work/out" || fail "2: org.mlx.Audio has an owner before anything asked for it: $(cat "$work/out")"
run "mlx-ipc call org.mlx.Audio anyone"
if ! grep -q 'org.freedesktop.DBus.Error.UnknownMethod' "$work/out"; then
    why
    fail "2: a call to org.mlx.Audio was not answered by resonance (wanted its UnknownMethod)" "$work/why"
fi
bus_log
grep -qx 'ipc: starting org.mlx.Audio: /system/programs/resonance' "$work/bus.log" || fail "2: synapse did not say it started resonance (ipc: starting org.mlx.Audio: /system/programs/resonance)" "$work/bus.log"
run "mlx-ipc names"
grep -qx 'org.mlx.Audio' "$work/out" || fail "2: resonance does not own org.mlx.Audio: $(cat "$work/out")"
echo "ok   2: synapse at /temporary/bus, its services in $services: a call to org.mlx.Audio started resonance, was held and answered by it"

# 3. A direct channel to resonance: a call and its answer, then a stream.
run "mlx-audio status"
if ! grep -qx 'exit 0' "$work/out" || ! grep -q '^rate = [0-9][0-9]*$' "$work/out"; then
    why
    fail "3: mlx-audio status was not answered (wanted the server's state, a line \"rate = N\" among it, and exit 0)" "$work/why"
fi
bus_log
grep -Eqx 'ipc: a direct channel from :1\.[0-9]+ to org\.mlx\.Audio' "$work/bus.log" || fail "3: synapse did not say \"ipc: a direct channel from :1.N to org.mlx.Audio\"" "$work/bus.log"
# (What resonance asks the bus about its caller: whether it may control.)
grep -qx 'ipc: mlx-audio may use audio.control' "$work/bus.log" || fail "3: synapse did not say what resonance asked it about its caller (ipc: mlx-audio may use audio.control)" "$work/bus.log"
run "mlx-audio tone 440 1"
if ! grep -qx 'exit 0' "$work/out"; then
    why
    fail "3: mlx-audio tone 440 1 (96000 bytes of samples over the channel, then the server's word that they were played): wanted exit 0" "$work/why"
fi
run "mlx-audio record /temporary/recorded.wav 1"
if ! grep -qx 'recorded 48000 frames' "$work/out" || ! grep -qx 'exit 0' "$work/out"; then
    why
    fail "3: mlx-audio record /temporary/recorded.wav 1 (a second from resonance over the channel): wanted \"recorded 48000 frames\" and exit 0" "$work/why"
fi
bus_log
[[ $(grep -Ecx 'ipc: a direct channel from :1\.[0-9]+ to org\.mlx\.Audio' "$work/bus.log" || true) == 3 ]] || fail "3: synapse did not name a direct channel for each of status, tone and record (3)" "$work/bus.log"
echo "ok   3: mlx-audio status answered over a direct channel (ipc: a direct channel from :1.N to org.mlx.Audio); a second of a tone, 96000 bytes, written to resonance over one and drained; a second, 48000 frames, recorded from it over one"

# 4. Two native programs and a channel between them.
run "mlx-ipc --native serve org.example.Native > /temporary/serve.out 2>&1 &"
until_seen "cat /temporary/serve.out" '^serving org.example.Native as :1\.[0-9][0-9]* (mlx)$' 20 || fail "4: mlx-ipc --native serve did not say it serves: $(cat "$work/out")"
server=$(awk '/^serving /{ print $4 }' "$work/out")
run "mlx-ipc --native connect org.example.Native"
if ! grep -qx 'org.mlx.Echo.Hello: hello from org.example.Native (mlx)' "$work/out" || ! grep -qx 'exit 0' "$work/out"; then
    why
    fail "4: mlx-ipc --native connect: wanted \"org.mlx.Echo.Hello: hello from org.example.Native (mlx)\" through the channel" "$work/why"
fi
run "mlx-ipc --native chbench org.example.Native 8 20000"
if ! grep -q '^8 round trips in [0-9][0-9]* ms: ' "$work/out" || ! grep -qx 'exit 0' "$work/out"; then
    why
    fail "4: mlx-ipc --native chbench org.example.Native 8 20000: wanted 8 round trips of 20000 bytes over a direct channel" "$work/why"
fi
until_channels 2 || fail "4: synapse named $channels direct channels to org.example.Native (connect and chbench: 2)" "$work/bus.log"
echo "ok   4: mlx-ipc --native connect got \"hello from org.example.Native (mlx)\" through a direct channel; chbench called over one with 20000 bytes each way, 8 times"

# 5. A service that ends. First under a client that holds a channel to it
# and calls over it (more round trips than it gets to make): the client
# must end, not wait for an answer that never comes.
run "mlx-ipc apps"
serving=$(awk -v unique="$server" '$1 == unique { print $NF }' "$work/out")
[[ -n $serving ]] || fail "5: mlx-ipc apps does not list the serving mlx-ipc ($server): $(cat "$work/out")"
run "mlx-ipc --native chbench org.example.Native 100000000 5 > /temporary/held.out 2>&1 &"
until_channels 3 || fail "5: the calling mlx-ipc got no channel of its own to org.example.Native ($channels named, with connect's and chbench's: 3)" "$work/bus.log"
run "cat /temporary/held.out"
[[ $(cat "$work/out") == "exit 0" ]] || fail "5: the calling mlx-ipc said something before its service was ended: $(cat "$work/out")"
run "kill $serving"
# (Seen within 10 s: the channel's other end gone, not the 25 s it waits for a reply.)
until_seen "cat /temporary/held.out" '^mlx-ipc: no reply from the bus$' 8 || fail "5: the client of a service that ended did not end (wanted \"mlx-ipc: no reply from the bus\" from the one calling over the channel): $(cat "$work/out")"
until_gone "mlx-ipc names" '^org.example.Native$' 10 || fail "5: org.example.Native still has an owner after its program was ended: $(cat "$work/out")"
# Then resonance, while nothing plays.
run "mlx-ipc apps"
[[ $(awk '$2 == "mlx-ipc"' "$work/out" | wc -l) == 1 ]] || fail "5: a mlx-ipc beside the asking one is still on the bus (the serving one and its client were to end): $(cat "$work/out")"
resonance=$(awk '$2 == "resonance" { print $NF }' "$work/out" | to_end head -n 1)
[[ -n $resonance ]] || fail "5: mlx-ipc apps does not list resonance: $(cat "$work/out")"
run "kill $resonance"
until_gone "mlx-ipc names" '^org.mlx.Audio$' 10 || fail "5: org.mlx.Audio still has an owner after kill $resonance: $(cat "$work/out")"
run "mlx-audio status"
if ! grep -qx 'exit 0' "$work/out" || ! grep -q '^rate = [0-9][0-9]*$' "$work/out"; then
    why
    fail "5: mlx-audio status after resonance was ended: wanted it started again and its state" "$work/why"
fi
bus_log
started=$(grep -cx 'ipc: starting org.mlx.Audio: /system/programs/resonance' "$work/bus.log" || true)
[[ $started == 2 ]] || fail "5: synapse started resonance $started times (once for the first call, once after it was ended: 2)" "$work/bus.log"
run "mlx-ipc apps"
again=$(awk '$2 == "resonance" { print $NF }' "$work/out" | to_end head -n 1)
[[ -n $again && $again != "$resonance" ]] || fail "5: resonance after the second start: process ${again:-none} (the one ended was $resonance): $(cat "$work/out")"
# (Taken in the turn that sees its connection go, or the next.)
until_gone "uncollected" ', child of synapse$' 5 || fail "5: resonance ($resonance) ended and synapse, which started it, has not taken its end: $(cat "$work/out")"
echo "ok   5: a service ended under a client calling it over a direct channel: the client ended, saying so; resonance ($resonance) ended while nothing played: mlx-audio status started it again ($again) and was answered; synapse took its end"

# 6. A bus of a program's own, as a person's session has it: no address
# given ($XDG_RUNTIME_DIR/bus is the first bus's), MLX Audio started with
# it. Its log (--verbose) comes on the serial line; what the program says
# goes to a file, so that neither breaks the other's lines.
said=/temporary/second.out
run "synapse --verbose --services $services --start org.mlx.Audio --run flux -c 'echo address \$DBUS_SESSION_BUS_ADDRESS > $said; mlx-audio status >> $said; mlx-ipc apps >> $said; exit 7'"
cp "$work/out" "$work/second"
run "cat $said"
{ echo "--- the program"; cat "$work/out"; } >> "$work/second"
second_bus() { fail "6: synapse --services DIR --start org.mlx.Audio --run PROGRAM: $1" "$work/second"; }
grep -qx 'exit 7' "$work/second" || second_bus "wanted the program's status, 7, as synapse's"
grep -Eqx 'address unix:path=/temporary/mlx-ipc-[0-9]+' "$work/second" || second_bus "wanted the program on a bus of its own (address unix:path=/temporary/mlx-ipc-PID)"
# (--start, not the program's call, started the service: before the bus listens.)
[[ $(grep -x -e 'ipc: starting org.mlx.Audio: /system/programs/resonance' -e 'ipc: listening at unix:path=/temporary/mlx-ipc-[0-9]*' "$work/second" | to_end head -n 1) == 'ipc: starting org.mlx.Audio: /system/programs/resonance' ]] || second_bus "wanted --start to start resonance before the bus listens"
[[ $(grep -cx 'ipc: starting org.mlx.Audio: /system/programs/resonance' "$work/second" || true) == 1 ]] || second_bus "wanted resonance started once"
grep -q '^rate = [0-9][0-9]*$' "$work/second" || second_bus "wanted the program's mlx-audio status answered"
grep -Eqx 'ipc: a direct channel from :1\.[0-9]+ to org\.mlx\.Audio' "$work/second" || second_bus "wanted a direct channel to this bus's resonance"
other=$(awk '$2 == "resonance" { print $NF }' "$work/second" | to_end head -n 1)
[[ -n $other && $other != "$again" ]] || second_bus "wanted a resonance of this bus's own (process ${other:-none}; the first bus's is $again)"
grep -q '^ipc: ended (' "$work/second" || second_bus "wanted synapse to say it ended"
# The service it started sees the bus go and ends; the first bus and its
# resonance are as they were.
until_seen "kill -0 $other" 'no such process' 10 || fail "6: the second bus's resonance ($other) still runs after its bus ended: $(cat "$work/out")"
run "kill -0 $again"
grep -qx 'exit 0' "$work/out" || fail "6: the first bus's resonance ($again) is gone after the second bus ended: $(cat "$work/out")"
run "mlx-ipc apps"
[[ $(awk '$2 == "resonance" { print $NF }' "$work/out" | sort -u) == "$again" ]] || fail "6: the first bus does not answer as before after the second ended (its resonance: $again): $(cat "$work/out")"
bus_log
[[ $(grep -cx 'ipc: starting org.mlx.Audio: /system/programs/resonance' "$work/bus.log" || true) == 2 ]] || fail "6: the first bus started a service for the second's program" "$work/bus.log"
echo "ok   6: synapse --services DIR --start org.mlx.Audio --run PROGRAM beside the first bus: resonance ($other) started with the bus, the program on it (/temporary/mlx-ipc-PID) answered by it over a direct channel, synapse ended with the program and with its status, 7, and its resonance after it"

# 7. No call of the Linux layer.
run "cat /devices/klog"
grep -q '^brixOS: kernel at 0x200000' "$work/out" || fail "7: the kernel's log was not read" "$work/out"
if grep -E "^linux call: ($ours) " "$work/out" > "$work/linux_calls"; then
    fail "7: the bus, a tool or the sound server used the Linux layer: $(sort -u "$work/linux_calls" | to_end head -n 20)" "$work/linux_calls"
fi
echo "ok   7: neither synapse, mlx-ipc, mlx-audio nor resonance made a call of the Linux layer"

printf 'exit\r' >&3
echo "PASS MLXIPC's direct channels on brixOS: a service started by a call, mlx-audio and two native programs over channels of their own, services ended and started again, a bus of a program's own (--start, --run) that ends with it, no Linux call"
