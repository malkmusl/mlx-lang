#!/usr/bin/env bash
# MLX Audio (projects/desktop/audio) end to end, on MLXIPC: synapse as the
# session bus, resonance started by it on the first use (activation),
# playing into a file (--output file:) and recording from a tone or a
# file, and mlx-audio (std.audio) as the app. The mix is checked by
# frequency (Goertzel) and amplitude:
#
#   - a tone plays at the real pace, at its frequency and amplitude;
#   - two streams mix (one at half volume), and a 44100 Hz mono file is
#     resampled to the mix's 48000 Hz;
#   - recordings come back at 48000 Hz stereo and at 16000 Hz mono, and
#     from a looped file;
#   - the permissions are MLXIPC's: recording is asked about for every
#     app (unsandboxed too; with no agent the answer is no) until ipc.conf
#     allows it (`use audio.record`); a sandboxed app (bwrap with a
#     .flatpak-info) may play but not record until then, a deny rule
#     takes playing from an unsandboxed app, and one taking org.mlx.Audio
#     leaves the app no channel;
#   - asking (MLXIPC's `ask`, the default for recording): the bus starts
#     the permission agent (scope --answer), a plain answer holds
#     for the session, a remembered one is a rule; SetPermission
#     (mlx-ipc permit) changes it and a recording ends at once; with no
#     agent the answer is no;
#   - an app killed while it plays leaves no stream behind; the server's
#     memory stays the same over a long stream;
#   - virtual sinks: a stream played to one is in its monitor, in the
#     desktop's sound (the default sink's monitor) when the sink goes to
#     the output and not when it goes nowhere; an app's volume and route
#     apply to its streams and are kept in audio.conf;
#   - a sound card of Linux (emulated, tools/fake_alsa.py): busy, then
#     taken, negotiated, switched while it plays;
#   - brix output: a sound output of brixOS (/devices/sound/N, emulated
#     by tools/fake_brix_sound.py: the code that plays to it is the same
#     in both systems, projects/desktop/audio/brixsound.mlx): a file
#     played to it is heard whole and without a hole at the device's
#     rate, 48000 or 44100 Hz, also as the float stream at 44100 Hz
#     Voyager opens; status names the output and its underruns (0 for a
#     file that was never late, the record's count for one that was); a device
#     that goes while it plays ends no stream and is taken again when it
#     is back; one another program holds is waited for, auto's too while
#     another is free; auto takes the HDMI output before the USB one, and
#     what audio.conf kept before both (which stays there when its output
#     is not, until another is chosen);
#   - auto goes back to the output it prefers when that one returns (gone
#     for 3 s; held by another program at its return, what plays goes on
#     without a hole until it is free), and to the output audio.conf kept
#     when that one comes only later, unless another was chosen meanwhile;
#     with nothing better to come the server has no timer;
#   - the output chosen is the device, not its number: audio.conf keeps
#     its kind and name, and it is played to under another number after a
#     restart and when the outputs went and came back in another order;
#     --output brix:N is the number; what is no output's number is refused;
#   - an output is chosen in the bar's sound popup and on control's Sound
#     page (tests/support/sound_chooser.mlx clicks it there): a sound
#     card's device and an output of brixOS; both name the output that
#     plays beside "automatic", which status says too ("playing").
#
#   tools/check_audio.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}

work=$(mktemp -d)
bus_pid=
cleanup() {
    [[ -n "$bus_pid" ]] && kill "$bus_pid" 2> /dev/null || true
    pkill -P $$ 2> /dev/null || true
    [[ -f "$work/audiod.pid" ]] && kill "$(cat "$work/audiod.pid")" 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
export XDG_RUNTIME_DIR="$work/runtime"
export XDG_CONFIG_HOME="$work/config"
# Which apps asked for which permission (MLXIPC keeps it there).
export XDG_STATE_HOME="$work/state"
mkdir -m 700 "$XDG_RUNTIME_DIR"
mkdir -p "$XDG_CONFIG_HOME/mlx" "$work/services"
: > "$XDG_CONFIG_HOME/mlx/ipc.conf"

"$compiler" --quiet projects/desktop/ipc/main.mlx -o "$work/synapse"
"$compiler" --quiet projects/desktop/audio/main.mlx -o "$work/resonance"
"$compiler" --quiet projects/desktop/audio/tool.mlx -o "$work/mlx-audio"
"$compiler" --quiet tests/support/sound_chooser.mlx -o "$work/sound-chooser"
play="$work/mlx-audio"

# choose PLACE NAME SPEC: the output NAME (as STATE lists it) clicked in the
# bar's sound popup (PLACE topbar) or on control's Sound page (settings):
# the server plays to SPEC, and the place marks NAME as its output.
choose() {
    local status=0 state
    timeout 10 "$work/sound-chooser" "$1" "$2" || status=$?
    state=$("$play" status 2>&1 || true)
    [[ "$state"$'\n' == *"output = $3"$'\n'"output-problem = "$'\n'* ]] || fail "$2 chosen in $1: not \"output = $3\": $state"
    [[ $status -eq 0 ]] || fail "$2 chosen in $1: it is not shown as the output (tests/support/sound_chooser.mlx: $status)"
    echo "ok   $2 chosen in $1: the server plays to $3, and $1 shows it"
}

fail() {
    echo "FAIL $1" >&2
    for log in bus audiod; do
        [[ -f "$work/$log.log" ]] && { echo "--- $log log" >&2; cat "$work/$log.log" >&2; }
    done
    exit 1
}

# The microphone and the monitors are asked about for every app, sandboxed
# or not; the check has no agent to answer, so a rule lets its own tool
# (mlx-audio, unsandboxed) record.
allow_recording() {
    printf 'allow mlx-audio use audio.record\nallow mlx-audio use audio.monitor\n' > "$XDG_CONFIG_HOME/mlx/ipc.conf"
    sleep 0.3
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

# Test sounds, and the analysis: the amplitude of each frequency where the
# file is loud.
python3 - "$work" <<'PY'
import sys, wave, struct, math
w = wave.open(sys.argv[1] + '/mono44.wav', 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(44100)
w.writeframes(b''.join(struct.pack('<h', int(12000 * math.sin(2 * math.pi * 1000 * i / 44100))) for i in range(44100))); w.close()
PY
cat > "$work/analyze.py" <<'PY'
import sys, struct, math
data = open(sys.argv[1], 'rb').read()
at, fmt = 12, None
while at + 8 <= len(data):
    tag, size = data[at:at + 4], struct.unpack('<I', data[at + 4:at + 8])[0]
    if tag == b'fmt ': fmt = struct.unpack('<HHIIHH', data[at + 8:at + 24])
    if tag == b'data':
        body = data[at + 8:]
        break
    at += 8 + size + (size & 1)
channels, rate = fmt[1], fmt[2]
frames = len(body) // (channels * 2)
left = struct.unpack('<%dh' % (frames * channels), body[:frames * channels * 2])[::channels]
block = rate // 10
loud = [i for i in range(0, frames - block, block) if math.sqrt(sum(v * v for v in left[i:i + block]) / block) > 1000]
# Each loud tenth of a second on its own, the mean of what they show.
def block_amplitude(segment, f):
    w = 2 * math.pi * f / rate; c = 2 * math.cos(w); s1 = s2 = 0.0
    for v in segment: s1, s2 = v + c * s1 - s2, s1
    return math.sqrt(max(s1 * s1 + s2 * s2 - c * s1 * s2, 0)) / max(len(segment), 1) * 2
def amplitude(f):
    return sum(block_amplitude(left[i:i + block], f) for i in loud) / max(len(loud), 1)
print(rate, channels, len(loud) / 10.0, *[round(amplitude(float(f))) for f in sys.argv[2:]])
PY
# expect_sound NAME FILE RATE CHANNELS SECONDS FREQUENCY AMPLITUDE [FREQUENCY AMPLITUDE...]
# (amplitudes within 10%; SECONDS of sound within 0.25 s, - for any)
expect_sound() {
    local name=$1 file=$2 rate=$3 channels=$4 seconds=$5
    shift 5
    local frequencies=() amplitudes=()
    while [[ $# -gt 0 ]]; do frequencies+=("$1"); amplitudes+=("$2"); shift 2; done
    local result
    result=$(python3 "$work/analyze.py" "$file" "${frequencies[@]}")
    python3 - "$result" "$rate" "$channels" "$seconds" "${amplitudes[@]}" <<'PY' || fail "$name: got (rate channels seconds amplitudes...) $result"
import sys
got = sys.argv[1].split()
rate, channels, seconds = int(got[0]), int(got[1]), float(got[2])
assert rate == int(sys.argv[2]) and channels == int(sys.argv[3]), 'format'
assert sys.argv[4] == '-' or abs(seconds - float(sys.argv[4])) <= 0.25, 'length'
for value, wanted in zip(map(int, got[3:]), map(int, sys.argv[5:])):
    assert abs(value - wanted) <= max(wanted * 0.1, 200), (value, wanted)
PY
    echo "ok   $name"
}

# The bus; MLX Audio starts on the first use (its service file).
cat > "$work/services/org.mlx.Audio.service" <<SERVICE
[D-BUS Service]
Name=org.mlx.Audio
Exec=$work/resonance --verbose --output file:$work/mix.wav --input sine:440
SERVICE
# (mlx-ipc permit changes the apps' permissions, which is the settings
# program's alone, ipc.manage: the bus is told that this mlx-ipc may.)
"$work/synapse" --verbose --grant "$work/mlx-ipc" --services "$work/services" > "$work/bus.log" 2>&1 &
bus_pid=$!
for _ in $(seq 1 50); do [[ -S "$XDG_RUNTIME_DIR/bus" ]] && break; sleep 0.1; done
export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"

start=$(date +%s%N)
"$play" tone 440 1 || fail "the first tone"
elapsed=$(( ($(date +%s%N) - start) / 1000000 ))
grep -q "starting org.mlx.Audio" "$work/bus.log" || fail "MLX Audio was not started by the bus"
[[ $elapsed -ge 900 && $elapsed -lt 3000 ]] || fail "a 1 s tone took $elapsed ms"
echo "ok   started on the first use; a 1 s tone takes $elapsed ms"
# (The one the bus started from this check's own file: another check's, or
# the desktop's own, is not this one's to measure or to end.)
pgrep -n -f "^$work/resonance " > "$work/audiod.pid" || fail "MLX Audio is not running"

"$play" tone 440 2 --volume 50 &
first=$!
# (By its name alone: a stream's name is cut at 64 bytes, and the temporary
# directory's path may be that long by itself.)
( cd "$work" && exec "$play" play mono44.wav ) &
second=$!
sleep 0.5
listing=$("$play" streams)
[[ "$listing" == *"mono44.wav"* && "$listing" == *"50%"* ]] || fail "streams: $listing"
echo "ok   streams lists both, with their volume"
wait "$first" "$second"
# Recording is asked about for every app, sandboxed or not: with no agent
# to ask, the answer is no until a rule says otherwise.
if "$play" record "$work/rec.wav" 1 > "$work/out.txt" 2>&1; then fail "an unsandboxed app recorded unasked"; fi
grep -q "refused" "$work/out.txt" || fail "unsandboxed record: $(cat "$work/out.txt")"
grep -q "asking the user whether mlx-audio may use audio.record\|no permission agent to ask" "$work/bus.log" || fail "the bus did not try to ask about mlx-audio"
echo "ok   unsandboxed: recording is asked about too (no agent: refused)"
allow_recording
"$play" record "$work/rec.wav" 1 > /dev/null || fail "recording"
"$play" record "$work/rec16.wav" 1 --rate 16000 --channels 1 > /dev/null || fail "recording at 16000 Hz"
echo "ok   unsandboxed: records once ipc.conf allows it"

# Permissions.
# A sandboxed app is one bwrap runs with a /.flatpak-info: bwrap has to be
# able to put that file there (it cannot where / is not this user's to
# write and holds no such file).
printf '[Application]\nname=org.example.Player\n' > "$work/flatpak-info"
sandboxed=(bwrap --bind / / --ro-bind "$work/flatpak-info" /.flatpak-info)
has_sandbox=
if command -v bwrap > /dev/null && "${sandboxed[@]}" true 2> /dev/null; then has_sandbox=1; fi
if [[ -n $has_sandbox ]]; then
    "${sandboxed[@]}" "$play" tone 440 1 > /dev/null 2>&1 || fail "a sandboxed app may play"
    echo "ok   sandboxed: plays (audio.play by default)"
    if "${sandboxed[@]}" "$play" record "$work/x.wav" 1 > "$work/out.txt" 2>&1; then fail "a sandboxed app recorded"; fi
    grep -q "refused" "$work/out.txt" || fail "sandboxed: $(cat "$work/out.txt")"
    echo "ok   sandboxed: may not record"
    echo "allow org.example.Player use audio.record" > "$XDG_CONFIG_HOME/mlx/ipc.conf"
    sleep 0.3
    "${sandboxed[@]}" "$play" record "$work/x.wav" 1 > /dev/null 2>&1 || fail "the rule did not let it record"
    echo "ok   sandboxed: records once ipc.conf allows it"
    if "${sandboxed[@]}" "$play" record "$work/x.wav" 1 --source monitor > "$work/out.txt" 2>&1; then fail "a sandboxed app recorded what plays"; fi
    grep -q "refused" "$work/out.txt" || fail "sandboxed monitor: $(cat "$work/out.txt")"
    echo "ok   sandboxed: may not record what plays (audio.monitor), recording allowed or not"
    echo "deny org.example.Player talk org.mlx.Audio" > "$XDG_CONFIG_HOME/mlx/ipc.conf"
    sleep 0.3
    if "${sandboxed[@]}" "$play" tone 440 1 > "$work/out.txt" 2>&1; then fail "a denied app got a channel"; fi
    grep -q "may not talk to MLX Audio" "$work/out.txt" || fail "no channel: $(cat "$work/out.txt")"
    echo "ok   sandboxed: no channel when it may not talk to org.mlx.Audio"

    # The permission agent (projects/desktop/permissions), answering at
    # once (--answer): the bus starts it when it has to ask, keeps a plain
    # answer for the session and a remembered one as a rule of ipc.conf.
    "$compiler" --quiet projects/desktop/permissions/main.mlx -o "$work/scope"
    "$compiler" --quiet projects/desktop/ipc/tool.mlx -o "$work/mlx-ipc"
    ipc="$work/mlx-ipc"
    agent() {
        pkill -x -P "$bus_pid" scope 2> /dev/null || true
        sleep 0.2
        if [[ $1 == none ]]; then
            rm -f "$work/services/org.mlx.PermissionAgent.service"
        else
            printf '[D-BUS Service]\nName=org.mlx.PermissionAgent\nExec=%s --answer %s\n' "$work/scope" "$1" > "$work/services/org.mlx.PermissionAgent.service"
        fi
    }
    asked() { grep -c "asking the user whether org.example.Player may use audio.record" "$work/bus.log" || true; }
    : > "$XDG_CONFIG_HOME/mlx/ipc.conf"
    sleep 0.3
    agent deny
    if "${sandboxed[@]}" "$play" record "$work/x.wav" 1 > "$work/out.txt" 2>&1; then fail "it recorded though the user said no"; fi
    grep -q "starting org.mlx.PermissionAgent" "$work/bus.log" && [[ $(asked) -eq 1 ]] || fail "the bus did not start the agent and ask"
    if "${sandboxed[@]}" "$play" record "$work/x.wav" 1 > /dev/null 2>&1; then fail "the second time it recorded"; fi
    [[ $(asked) -eq 1 ]] || fail "the bus asked again within the session"
    expect "the answer holds for the session" "org.example.Player  audio.record  session-deny  sandboxed" "$ipc" permissions
    [[ ! -s "$XDG_CONFIG_HOME/mlx/ipc.conf" ]] || fail "a plain answer became a rule: $(cat "$XDG_CONFIG_HOME/mlx/ipc.conf")"
    grep -q "org.example.Player	audio.record	1" "$XDG_STATE_HOME/mlx/ipc-seen" || fail "ipc-seen: $(cat "$XDG_STATE_HOME/mlx/ipc-seen")"
    echo "ok   the agent asked once; the no holds for the session, not as a rule"
    "$ipc" permit org.example.Player audio.record default > /dev/null || fail "permit default"
    agent allow-remember
    "${sandboxed[@]}" "$play" record "$work/x.wav" 1 > /dev/null 2>&1 || fail "the user said yes, it did not record"
    grep -qx "allow org.example.Player use audio.record" "$XDG_CONFIG_HOME/mlx/ipc.conf" || fail "no rule remembered: $(cat "$XDG_CONFIG_HOME/mlx/ipc.conf")"
    expect "the remembered answer" "org.example.Player  audio.record  allow  sandboxed" "$ipc" permissions
    echo "ok   a remembered yes is a rule of ipc.conf"
    # Taken back in the settings (SetPermission): the recording ends
    # (org.mlx.IPC.PermissionsChanged, no recheck asked for).
    "${sandboxed[@]}" "$play" record "$work/taken.wav" 6 > "$work/taken.txt" 2>&1 &
    first=$!
    sleep 1
    "$ipc" permit org.example.Player audio.record deny > /dev/null || fail "permit deny"
    start=$(date +%s)
    wait "$first" || true
    [[ $(( $(date +%s) - start )) -lt 3 ]] && grep -q "ended" "$work/taken.txt" || fail "the recording went on: $(cat "$work/taken.txt")"
    grep -qx "deny org.example.Player use audio.record" "$XDG_CONFIG_HOME/mlx/ipc.conf" && [[ $(wc -l < "$XDG_CONFIG_HOME/mlx/ipc.conf") -eq 1 ]] || fail "SetPermission wrote: $(cat "$XDG_CONFIG_HOME/mlx/ipc.conf")"
    echo "ok   SetPermission replaces the rule and a recording ends at once"
    expect "a sandboxed app may not change permissions" "AccessDenied" "${sandboxed[@]}" "$ipc" permit org.example.Player audio.record allow
    "$ipc" permit org.example.Player audio.record default > /dev/null || fail "permit default"
    [[ ! -s "$XDG_CONFIG_HOME/mlx/ipc.conf" ]] || fail "default left: $(cat "$XDG_CONFIG_HOME/mlx/ipc.conf")"
    expect "back to the default" "org.example.Player  audio.record  default-ask  sandboxed" "$ipc" permissions
    if command -v dbus-send > /dev/null; then
        expect "only the bus asks the agent" "AccessDenied" dbus-send --session --print-reply --dest=org.mlx.PermissionAgent /org/mlx/PermissionAgent org.mlx.PermissionAgent.Ask string:org.example.Fake string:audio.record boolean:true
    fi
    agent none
    if "${sandboxed[@]}" "$play" record "$work/x.wav" 1 > /dev/null 2>&1; then fail "it recorded with nobody to ask"; fi
    echo "ok   with no agent to ask the answer is no"
    : > "$XDG_CONFIG_HOME/mlx/ipc.conf"
    sleep 0.3
else
    echo "skip the sandboxed app (no bwrap that can run one with a /.flatpak-info)"
fi
echo "deny mlx-audio use audio.play" > "$XDG_CONFIG_HOME/mlx/ipc.conf"
sleep 0.3
if "$play" tone 440 1 > "$work/out.txt" 2>&1; then fail "a denied app played"; fi
echo "ok   a deny rule takes playing from an unsandboxed app"
allow_recording

# An app killed while it plays; a long stream.
timeout 1 "$play" tone 500 30 || true
sleep 0.3
[[ -z "$("$play" streams)" ]] || fail "a killed app's stream stayed: $("$play" streams)"
echo "ok   a killed app leaves no stream"
pid=$(cat "$work/audiod.pid")
before=$(awk '/VmRSS/ {print $2}' "/proc/$pid/status")
"$play" tone 300 8 &
first=$!
"$play" record "$work/long.wav" 8 > /dev/null
wait "$first"
after=$(awk '/VmRSS/ {print $2}' "/proc/$pid/status")
[[ $((after - before)) -lt 512 ]] || fail "the server grew from $before to $after kB"
echo "ok   8 s of playing and recording: the server stays at ${after} kB"

kill "$pid"
for _ in $(seq 1 30); do kill -0 "$pid" 2> /dev/null || break; sleep 0.1; done
python3 - "$work/mix.wav" <<'PY' || fail "the mix's file is not whole"
import sys, struct
data = open(sys.argv[1], 'rb').read()
assert struct.unpack('<I', data[40:44])[0] == len(data) - 44
PY
echo "ok   the mix's file has its final header"
expect_sound "recorded at 48000 Hz stereo" "$work/rec.wav" 48000 2 0.9 440 16384
expect_sound "recorded at 16000 Hz mono" "$work/rec16.wav" 16000 1 0.9 440 16384

# The mix itself, from a fresh server: one tone, then two streams.
"$work/resonance" --output "file:$work/one.wav" --input "file:$work/mono44.wav" > "$work/audiod.log" 2>&1 &
echo $! > "$work/audiod.pid"
sleep 0.4
"$play" tone 440 1
kill "$(cat "$work/audiod.pid")"; sleep 0.3
expect_sound "a tone: 440 Hz at its amplitude, 1 s" "$work/one.wav" 48000 2 1 440 16000 1000 0
"$work/resonance" --output "file:$work/two.wav" --input "file:$work/mono44.wav" > "$work/audiod.log" 2>&1 &
echo $! > "$work/audiod.pid"
sleep 0.4
"$play" tone 440 1 --volume 50 &
first=$!
"$play" play "$work/mono44.wav"
wait "$first"
"$play" record "$work/fromfile.wav" 1 --rate 22050 > /dev/null
kill "$(cat "$work/audiod.pid")"; sleep 0.3
expect_sound "mixed: 440 Hz at half volume and the resampled 1000 Hz file" "$work/two.wav" 48000 2 1 440 8000 1000 12000
expect_sound "recorded from a looped file, at 22050 Hz" "$work/fromfile.wav" 22050 2 0.9 1000 12000

# Sinks, monitors and app settings (routing.mlx), on a fresh server whose
# input is an 880 Hz tone (it must never reach a monitor).
"$work/resonance" --verbose --output "file:$work/routed.wav" --input sine:880 > "$work/audiod.log" 2>&1 &
echo $! > "$work/audiod.pid"
sleep 0.4
"$play" sink add music || fail "adding a sink"
"$play" sink add hidden none || fail "adding a sink that goes nowhere"
sinks=$("$play" sinks)
[[ "$sinks" == *"music"$'\t'"output"* && "$sinks" == *"hidden"$'\t'"none"* ]] || fail "sinks: $sinks"
"$play" tone 660 2 --sink hidden &
first=$!
sleep 0.3
"$play" record "$work/hidden.wav" 1 --source monitor:hidden > /dev/null || fail "recording a sink's monitor"
"$play" record "$work/desktop.wav" 1 --source monitor > /dev/null || fail "recording the desktop's sound"
wait "$first"
expect_sound "a sink's monitor has what plays to it, not the input" "$work/hidden.wav" 48000 2 0.9 660 16000 880 0
expect_sound "a sink to nothing stays out of the output (the default monitor)" "$work/desktop.wav" 48000 2 0 660 0
"$play" app mlx-audio volume 50 || fail "an app's volume"
"$play" tone 440 2 --sink music &
first=$!
sleep 0.3
"$play" record "$work/desktop.wav" 1 --source monitor > /dev/null || fail "recording the desktop's sound"
wait "$first"
expect_sound "a sink to the output: in the desktop's sound, at the app's volume (50%)" "$work/desktop.wav" 48000 2 0.9 440 8000 880 0
"$play" app mlx-audio sink hidden || fail "routing an app"
"$play" tone 440 3 &
first=$!
sleep 0.3
"$play" record "$work/desktop.wav" 1 --source monitor > /dev/null || fail "recording the desktop's sound"
"$play" record "$work/hidden.wav" 1 --source monitor:hidden > /dev/null || fail "recording a sink's monitor"
wait "$first"
expect_sound "the app's route takes its streams to its sink" "$work/hidden.wav" 48000 2 0.9 440 8000
expect_sound "and out of the output" "$work/desktop.wav" 48000 2 0 440 0
for line in "sink = music"$'\t'"output"$'\t'"100"$'\t'"off" "sink = hidden"$'\t'"none"$'\t'"100"$'\t'"off" "app = mlx-audio"$'\t'"50"$'\t'"off"$'\t'"hidden"; do
    grep -qxF "$line" "$XDG_CONFIG_HOME/mlx/audio.conf" || fail "audio.conf lacks \"$line\": $(cat "$XDG_CONFIG_HOME/mlx/audio.conf")"
done
kill "$(cat "$work/audiod.pid")"; sleep 0.3
"$work/resonance" --output null --input none > "$work/audiod.log" 2>&1 &
echo $! > "$work/audiod.pid"
sleep 0.4
apps=$("$play" apps)
[[ "$("$play" sinks)" == *"hidden"* && "$apps" == *"mlx-audio"$'\t'"32768"$'\t'"0"$'\t'"hidden"* ]] || fail "after a restart: sinks $("$play" sinks), apps $apps"
"$play" app mlx-audio sink default && "$play" app mlx-audio volume 100 && "$play" sink remove music && "$play" sink remove hidden || fail "undoing the routing"
[[ -z "$("$play" sinks)" ]] || fail "sinks left: $("$play" sinks)"
kill "$(cat "$work/audiod.pid")"; sleep 0.3
# The next server takes the card (no output kept from these).
rm -f "$XDG_CONFIG_HOME/mlx/audio.conf"
echo "ok   sinks and app settings are kept in audio.conf and undone"
# A sound card (emulated, tools/fake_alsa.py: the kernel's PCM ioctls as
# frames), busy at first as when PipeWire has it. Playback takes only
# S32_LE, capture only 44100 Hz: the server must negotiate and convert.
python3 tools/fake_alsa.py "$work/card" --busy 2 > "$work/fake.log" 2>&1 &
fake_pid=$!
for _ in $(seq 1 50); do [[ -f "$work/card/ready" ]] && break; sleep 0.1; done
allow_recording
MLX_SND_DIR="$work/card/snd" MLX_ASOUND_DIR="$work/card/asound" "$work/resonance" --verbose > "$work/audiod.log" 2>&1 &
echo $! > "$work/audiod.pid"
sleep 0.5
expect "a busy card: playing to nobody, and why" "output-problem = busy" "$play" status
sleep 2.5
state=$("$play" status)
[[ "$state" == *"output-problem = "$'\n'* && "$state" == *"device = p"$'\t'"pcmC0D0p"$'\t'"FakeCard: Fake Speakers"* && "$state" == *"device = c"$'\t'"pcmC0D0c"* ]] || fail "the card once free: $state"
grep -q "pcmC0D0p: S32_LE 48000 Hz" "$work/fake.log" && grep -q "pcmC0D0c: S16_LE 44100 Hz" "$work/fake.log" || fail "the card's parameters: $(cat "$work/fake.log")"
echo "ok   the card taken once free (S32_LE playback, 44100 Hz capture negotiated)"
"$play" tone 440 1 || fail "playing to the card"
"$play" record "$work/card-rec.wav" 1 > /dev/null || fail "recording from the card"
expect_sound "recorded from the card (44100 Hz, resampled)" "$work/card-rec.wav" 48000 2 0.9 523 12000

# Controls (control uses them): switching while a tone plays,
# remembered in audio.conf.
"$play" tone 440 3 &
first=$!
sleep 0.5
"$play" output null && expect "the output switched" "output = null" "$play" status
[[ "$("$play" status)"$'\n' == *$'\nplaying = \n'* ]] || fail "playing to nobody: status names a device that plays: $("$play" status)"
"$play" output alsa:pcmC0D0p && expect "and back" "output = alsa:pcmC0D0p" "$play" status
expect "status names the card that plays" "playing = alsa:pcmC0D0p" "$play" status
wait "$first" || fail "the tone across the switch"
grep -q "^output = alsa:pcmC0D0p" "$XDG_CONFIG_HOME/mlx/audio.conf" || fail "audio.conf: $(cat "$XDG_CONFIG_HOME/mlx/audio.conf")"
echo "ok   switching outputs while playing; audio.conf keeps the choice"
for place in topbar settings; do
    "$play" output null || fail "the output switched"
    choose "$place" pcmC0D0p alsa:pcmC0D0p
done
# Neither the bar nor control's Sound page waits for the server: with the
# server stopped, ten of the bar's seconds (the state asked for, the popup
# opened, what came looked at) and ten of the page's ticks take no time.
# (The bar waited half a second in each, the page a whole one.)
for place in topbar settings; do
    coproc STALLED { "$work/sound-chooser" "$place" --stalled; }
    stalled_pid=$STALLED_PID
    read -r -t 10 ready <&"${STALLED[0]}" || fail "$place found no server (sound-chooser $place --stalled)"
    kill -STOP "$(cat "$work/audiod.pid")"
    echo go >&"${STALLED[1]}"
    took=
    read -r -t 20 took <&"${STALLED[0]}" || true
    kill -CONT "$(cat "$work/audiod.pid")"
    wait "$stalled_pid" || fail "$place waited for a server that does not answer: ${took:-more than 20000} ms in ten of its turns"
    echo "ok   $place does not wait for a server that does not answer (ten of its turns: $took ms)"
done
"$play" status > /dev/null || fail "the server after it was stopped and went on"
if [[ -n $has_sandbox ]]; then
    expect "sandboxed: no controls (audio.control)" "control = 0" "${sandboxed[@]}" "$play" status
    # Permission taken back while it records.
    echo "allow org.example.Player use audio.record" > "$XDG_CONFIG_HOME/mlx/ipc.conf"
    sleep 0.3
    "${sandboxed[@]}" "$play" record "$work/taken.wav" 6 > "$work/taken.txt" 2>&1 &
    first=$!
    sleep 1
    : > "$XDG_CONFIG_HOME/mlx/ipc.conf"
    sleep 0.3
    "$play" recheck
    start=$(date +%s)
    wait "$first" || true
    [[ $(( $(date +%s) - start )) -lt 3 ]] && grep -q "ended" "$work/taken.txt" || fail "the recording went on: $(cat "$work/taken.txt")"
    echo "ok   a recording ends when its permission is taken back"
fi
kill "$(cat "$work/audiod.pid")"
sleep 0.3
kill "$fake_pid"
sleep 0.5
grep -q FAIL "$work/card/result" && fail "the card saw: $(cat "$work/card/result")"
expect_sound "played to the card" "$work/card/played.wav" 48000 2 - 440 16000
echo "ok   the card saw well-formed ioctls ($(head -1 "$work/card/result"))"

# brix output: brixOS's sound outputs (/devices/sound/N), each emulated by
# tools/fake_brix_sound.py behind the socket N in $work/sound (where
# MLX_BRIX_SOUND points resonance), playing into a WAV of its own.
rm -f "$XDG_CONFIG_HOME/mlx/audio.conf"
mkdir "$work/sound"
python3 - "$work" <<'PY'
import sys, struct, math
def tone(path, kind, rate, seconds, sample):
    frames = b''.join(sample(math.sin(2 * math.pi * 440 * i / rate)) * 2 for i in range(int(rate * seconds)))
    bits = len(sample(0.0)) * 8
    with open(path, 'wb') as file:
        file.write(b'RIFF' + struct.pack('<I', 36 + len(frames)) + b'WAVEfmt ' + struct.pack('<IHHIIHH', 16, kind, 2, rate, rate * bits // 4, bits // 4, bits) + b'data' + struct.pack('<I', len(frames)) + frames)
# 2 s of 440 Hz, 16 bits at 48000 Hz; and 1.5 s as floats at 44100 Hz.
tone(sys.argv[1] + '/tone.wav', 1, 48000, 2, lambda v: struct.pack('<h', int(12000 * v)))
tone(sys.argv[1] + '/float44.wav', 3, 44100, 1.5, lambda v: struct.pack('<f', 0.4 * v))
PY
# node N NAME [OPTION...]: the output N, playing into $work/NAME.wav (its
# lines in $work/NAME.log); its process is $node_pid.
node() {
    local number=$1 name=$2
    shift 2
    python3 tools/fake_brix_sound.py "$work/sound/$number" "$work/$name.wav" "$@" > "$work/$name.log" 2>&1 &
    node_pid=$!
    for _ in $(seq 1 50); do [[ -S "$work/sound/$number" ]] && break; sleep 0.1; done
    [[ -S "$work/sound/$number" ]] || fail "the emulated output $number did not start: $(cat "$work/$name.log")"
}
# (Ended, an output finishes its WAV's header and takes its socket away.)
node_end() { kill "$1" 2> /dev/null || true; wait "$1" 2> /dev/null || true; }
# A fresh resonance that sees the emulated outputs, and no sound card
# (auto never reaches this machine's own). It has the bus's name when it
# says its rate: asked before that, the bus would start the service
# file's server and that one would answer.
mkdir "$work/nocard"
server() {
    MLX_BRIX_SOUND="$work/sound" MLX_SND_DIR="$work/nocard" MLX_ASOUND_DIR="$work/nocard" "$work/resonance" --verbose --input none "$@" > "$work/audiod.log" 2>&1 &
    echo $! > "$work/audiod.pid"
    for _ in $(seq 1 50); do grep -q "^audio: org.mlx.Audio at " "$work/audiod.log" && break; sleep 0.1; done
    grep -q "^audio: org.mlx.Audio at " "$work/audiod.log" || fail "brix output: resonance $* did not start"
}
# (Ended when its process is: the next one then finds the bus's name and
# the output free.)
server_end() {
    local pid
    pid=$(cat "$work/audiod.pid")
    kill "$pid"
    wait "$pid" 2> /dev/null || true
}
# heard NAME FILE HZ MS [--no-holes]: tools/check_tone.py on what an output played.
heard() {
    local name=$1
    shift
    python3 tools/check_tone.py "$@" > "$work/tone.txt" 2>&1 || fail "$name: $(cat "$work/tone.txt")"
    echo "ok   $name"
}
# status_has NAME TEXT...: mlx-audio status has each TEXT.
status_has() {
    local name=$1 state text
    shift
    state=$(timeout 10 "$play" status 2>&1 || true)
    for text in "$@"; do
        [[ "$state"$'\n' == *"$text"* ]] || fail "$name: status lacks \"$text\": $state"
    done
    echo "ok   $name"
}
# kept NAME SPEC: audio.conf's output is SPEC, in one line, the only one.
kept() {
    [[ "$(grep "^output" "$XDG_CONFIG_HOME/mlx/audio.conf")" == "output = $2" ]] || fail "$1: audio.conf: $(cat "$XDG_CONFIG_HOME/mlx/audio.conf")"
    echo "ok   $1"
}
# (What is waited for is tried every 2 s.)
playing_again() {
    for _ in $(seq 1 40); do [[ "$("$play" status)" == *"output-problem = $line"* ]] && break; sleep 0.1; done
}
tab=$'\t'
line=$'\n'
# names NAME WORDS: what the bar's popup and control's Sound page write
# beside "automatic" is WORDS, each its own ("topbar's|control's").
names() {
    local place words
    for place in topbar settings; do
        words=$(timeout 10 "$work/sound-chooser" "$place" 2>&1 || true)
        [[ "$words" == "$([[ $place == topbar ]] && echo "${2%%|*}" || echo "${2##*|}")" ]] || fail "$1: $place says \"$words\""
    done
    echo "ok   $1"
}

# whole NAME RATE FILE MS WORDS: FILE played by a fresh server to an output
# of RATE Hz is heard whole and without a hole (MS of 440 Hz), and status,
# which names the output, its rate and its device, says underruns = 0 once
# it has ended. A failure says how often the output itself ran dry, silence
# included (its last line): not 0 is a server that was late.
whole() {
    local name=$1 rate=$2 file=$3 ms=$4 words=$5 before after text lacked
    node 0 "$name" --rate "$rate"
    server --output brix:0
    before=$(timeout 10 "$play" status 2>&1 || true)
    timeout 10 "$play" play "$file" || fail "brix output: $words: playing"
    after=$(timeout 10 "$play" status 2>&1 || true)
    server_end
    node_end "$node_pid"
    lacked=$(sed -n 's/^fake_brix_sound: underruns: //p' "$work/$name.log")
    for text in "output = brix:0$line" "output-problem = $line" "rate = $rate$line" "device = p${tab}brix:0${tab}Fake: speakers$line"; do
        [[ "$before"$'\n' == *"$text"* ]] || fail "brix output: $words: status lacks \"$text\": $before"
    done
    [[ "$after"$'\n' == *"underruns = 0$line"* ]] || fail "brix output: $words: status after it (the output itself ran dry $lacked times): $after"
    python3 tools/check_tone.py --no-holes "$work/$name.wav" 440 "$ms" > "$work/tone.txt" 2>&1 || fail "brix output: $words (the output itself ran dry $lacked times): $(cat "$work/tone.txt")"
    echo "ok   brix output: $words: heard whole and without a hole; status names the output, its rate, its device and underruns = 0"
}
whole brix48 48000 "$work/tone.wav" 2000 "2 s of 440 Hz"
whole brix44 44100 "$work/tone.wav" 2000 "an output of 44100 Hz (the mix takes its rate): still 440 Hz and 2 s"
whole brixfloat 48000 "$work/float44.wav" 1500 "a float stream at 44100 Hz stereo (what Voyager opens): 440 Hz and its 1.5 s"

# The count is the record's: a server kept from running for 300 ms while
# a stream plays lets the output run dry, which status says from then on;
# kept from running while nothing plays, it adds nothing. (How many the
# record counts for one such gap is the kernel's rule, not pinned here.)
node 0 brixlate
server --output brix:0
timeout 10 "$play" tone 440 1 &
first=$!
sleep 0.4
kill -STOP "$(cat "$work/audiod.pid")"
sleep 0.3
kill -CONT "$(cat "$work/audiod.pid")"
wait "$first" || fail "brix output: a tone while the server was kept from running"
# (The count stands once the tone's last frames have left the ring.)
sleep 0.3
late=$("$play" status | sed -n 's/^underruns = //p')
[[ -n "$late" && $late -ge 1 ]] || fail "brix output: 300 ms without the server while it played: underruns = $late"
kill -STOP "$(cat "$work/audiod.pid")"
sleep 0.3
kill -CONT "$(cat "$work/audiod.pid")"
sleep 0.2
status_has "brix output: an output that ran dry while a stream played is counted (underruns = $late after 300 ms without the server), one that did in silence is not" "underruns = $late$line"
server_end
node_end "$node_pid"
counted=$(sed -n 's/^fake_brix_sound: underruns: //p' "$work/brixlate.log")
[[ -n "$counted" && $counted -gt $late ]] || fail "brix output: the output itself counted $counted underruns in both, the server said $late for the first"

# The device goes while it plays: no stream hangs (what plays here has a
# time limit, as everywhere in this part), the server plays to
# nobody and says so, and takes the output again when it is back.
node 0 brixgone --vanish-after 500
server --output brix:0
start=$(date +%s%N)
timeout 10 "$play" play "$work/tone.wav" || fail "brix output: a file whose output went while it played"
elapsed=$(( ($(date +%s%N) - start) / 1000000 ))
[[ $elapsed -lt 4000 ]] || fail "brix output: a 2 s file whose output went took $elapsed ms"
status_has "brix output: the device went while it played: the file plays to its end ($elapsed ms), status says the output is missing" "output = brix:0$line" "output-problem = missing$line" "playing = $line"
[[ "$("$play" status)" != *"device = p${tab}brix:0"* ]] || fail "brix output: an output that went is still listed"
wait "$node_pid" 2> /dev/null || true
heard "brix output: it played until it went (500 ms)" "$work/brixgone.wav" 440 500
node 0 brixback
timeout 10 "$play" tone 440 4 || fail "brix output: playing after the output came back"
after=$(sed -n 's/^fake_brix_sound: first sound after \([0-9]*\) ms$/\1/p' "$work/brixback.log")
[[ -n "$after" && $after -le 3000 ]] || fail "brix output: the output that came back was not played to within 3 s: $(cat "$work/brixback.log")"
status_has "brix output: back again, the output is heard after $after ms" "output-problem = $line" "device = p${tab}brix:0${tab}Fake: speakers$line"
server_end
node_end "$node_pid"
expect_sound "brix output: what it played after it came back" "$work/brixback.wav" 48000 2 - 440 16000

# Another program holds the output.
node 0 brixbusy --busy
server --output brix:0
status_has "brix output: held by another program: playing to nobody, and why" "output-problem = busy$line" "holder = another program$line" "device = p${tab}brix:0${tab}Fake: speakers$line"
node_end "$node_pid"
node 0 brixfree
for _ in $(seq 1 30); do [[ "$("$play" status)" == *"output-problem = $line"* ]] && break; sleep 0.1; done
timeout 10 "$play" play "$work/tone.wav" || fail "brix output: playing once the output is free"
status_has "brix output: taken once it is free" "output-problem = $line" "device = p${tab}brix:0${tab}Fake: speakers$line"
server_end
node_end "$node_pid"
heard "brix output: and played to" "$work/brixfree.wav" 440 2000

# auto: the HDMI or DisplayPort output before another one; what
# audio.conf kept before both, while its output is there.
node 0 brixusb --kind usb --name "USB: Fake card"
usb_pid=$node_pid
node 1 brixhdmi --kind hdmi --name "HDMI: Fake monitor"
hdmi_pid=$node_pid
server
names "brix output: the bar and control name the output auto plays to, not the first of the list" "Automatic (HDMI: Fake monitor)"
status_has "brix output: auto lists both outputs by their names, and says which one plays" "output = auto$line" "output-problem = $line" "playing = brix:1$line" "device = p${tab}brix:0${tab}USB: Fake card$line" "device = p${tab}brix:1${tab}HDMI: Fake monitor$line"
timeout 10 "$play" play "$work/tone.wav" || fail "brix output: playing to auto's output"
choose topbar brix:0 brix:0
choose settings brix:1 brix:1
"$play" output brix:0 || fail "brix output: choosing an output"
status_has "brix output: the output chosen" "output = brix:0$line" "output-problem = $line" "playing = brix:0$line"
names "brix output: with an output chosen, automatic names none" "Automatic|Automatic (the first sound card)"
kept "brix output: audio.conf keeps the device chosen, not its number" "brix:usb:USB: Fake card"
timeout 10 "$play" play "$work/float44.wav" || fail "brix output: playing to the chosen output"
server_end
server
status_has "brix output: the next server takes what audio.conf kept" "output = brix:0$line" "output-problem = $line"
server_end
node_end "$usb_pid"
server
status_has "brix output: what audio.conf kept is not there: auto's choice" "output = auto$line" "output-problem = $line"
grep -q "^audio: playing to /devices/sound/1 " "$work/audiod.log" || fail "brix output: not the HDMI output: $(cat "$work/audiod.log")"
"$play" volume 90 || fail "brix output: the volume"
grep -qx "volume = 90" "$XDG_CONFIG_HOME/mlx/audio.conf" && grep -qx "output = brix:usb:USB: Fake card" "$XDG_CONFIG_HOME/mlx/audio.conf" || fail "brix output: the output kept went from audio.conf with another setting: $(cat "$XDG_CONFIG_HOME/mlx/audio.conf")"
echo "ok   brix output: another setting saved meanwhile leaves the output chosen in audio.conf"
"$play" output auto || fail "brix output: choosing auto"
grep -qx "output = auto" "$XDG_CONFIG_HOME/mlx/audio.conf" || fail "brix output: auto chosen is not kept: $(cat "$XDG_CONFIG_HOME/mlx/audio.conf")"
echo "ok   brix output: an output chosen takes its place there"
server_end
node_end "$hdmi_pid"
heard "brix output: auto took the HDMI output before the USB one" "$work/brixhdmi.wav" 440 2000
heard "brix output: the chosen output played what came after" "$work/brixusb.wav" 440 1500

# auto's output held by another program: it is waited for as a named one
# is, though another output is free; and what audio.conf kept (an output
# that is not there) stays through the retry that takes auto's.
printf 'output = brix:2\n' > "$XDG_CONFIG_HOME/mlx/audio.conf"
node 0 brixother --kind usb --name "USB: Fake card"
usb_pid=$node_pid
node 1 brixheld --kind hdmi --name "HDMI: Fake monitor" --busy
hdmi_pid=$node_pid
server
status_has "brix output: auto's output held by another program: playing to nobody, and why" "output = auto$line" "output-problem = busy$line" "holder = another program$line" "playing = $line"
names "brix output: and automatic names no output then" "Automatic|Automatic (the first sound card)"
kill -USR1 "$hdmi_pid"
for _ in $(seq 1 30); do [[ "$("$play" status)" == *"output-problem = $line"* ]] && break; sleep 0.1; done
timeout 10 "$play" play "$work/tone.wav" || fail "brix output: playing once auto's output is free"
status_has "brix output: auto's output taken once it is free" "output = auto$line" "output-problem = $line"
grep -qx "audio: playing to nobody: the sound output is busy (another program has it); trying again every 2 s" "$work/audiod.log" && grep -qx "audio: the sound output is free now" "$work/audiod.log" || fail "brix output: auto's output held, then free: the log does not call it a sound output: $(cat "$work/audiod.log")"
echo "ok   brix output: and the log called it a sound output, held and free"
"$play" volume 80 || fail "brix output: the volume"
grep -qx "output = brix:2" "$XDG_CONFIG_HOME/mlx/audio.conf" || fail "brix output: the output kept went from audio.conf when auto's was taken: $(cat "$XDG_CONFIG_HOME/mlx/audio.conf")"
server_end
node_end "$hdmi_pid"
node_end "$usb_pid"
! grep -q "held" "$work/brixother.log" || fail "brix output: auto took the USB output while the HDMI one was held: $(cat "$work/brixother.log")"
heard "brix output: and played to, the free USB output never" "$work/brixheld.wav" 440 2000
rm -f "$XDG_CONFIG_HOME/mlx/audio.conf"

# auto goes back to the output it prefers. The HDMI output goes while it
# plays, for 3 s: the sound goes on over USB meanwhile, and is on HDMI again
# within a look (every 2 s) of its return. Then nothing better can come, and
# nothing is looked for: no timer is left.
# timers: how many timers the server has (what paces it here is the output).
timers() { ls -l "/proc/$(cat "$work/audiod.pid")/fd" | grep -c 'anon_inode:\[timerfd\]' || true; }
# taken NAME [TENTHS]: the output NAME is held (within 3 s).
taken() {
    for _ in $(seq 1 "${2:-30}"); do grep -q "held" "$work/$1.log" && return 0; sleep 0.1; done
    return 1
}
node 0 returnusb --kind usb --name "USB: Fake card"
usb_pid=$node_pid
node 1 returnhdmi --kind hdmi --name "HDMI: Fake monitor" --vanish-after 800
hdmi_pid=$node_pid
server
[[ $(timers) -eq 0 ]] || fail "brix output: auto plays to the monitor, and the server has $(timers) timers"
timeout 20 "$play" tone 440 9 &
first=$!
wait "$hdmi_pid" 2> /dev/null || true
sleep 3
taken returnusb 1 || fail "brix output: the HDMI output away for 3 s: the USB one was not taken: $(cat "$work/audiod.log")"
status_has "brix output: auto's HDMI output is away: the USB one plays, and status says so" "output = auto$line" "output-problem = $line" "playing = brix:0$line"
names "brix output: and the bar and control name it" "Automatic (USB: Fake card)"
grep -qx "audio: the output went; playing to nobody: no sound output; trying again every 2 s" "$work/audiod.log" || fail "brix output: auto's output went: the log does not call it a sound output: $(cat "$work/audiod.log")"
echo "ok   brix output: and the log called the one that went a sound output"
node 1 returnedhdmi --kind hdmi --name "HDMI: Fake monitor"
hdmi_pid=$node_pid
taken returnedhdmi || fail "brix output: the HDMI output back after 3 s: auto stays on the USB one: $("$play" status)"
wait "$first" || fail "brix output: a tone while auto's output went and came back"
status_has "brix output: auto's HDMI output gone for 3 s and back: auto plays to it again" "output = auto$line" "output-problem = $line" "playing = brix:1$line"
names "brix output: and the bar and control name that one again" "Automatic (HDMI: Fake monitor)"
[[ $(timers) -eq 0 ]] || fail "brix output: auto is back on the monitor's output, and the server has $(timers) timers"
echo "ok   brix output: with the preferred output playing nothing is looked for"
server_end
node_end "$hdmi_pid"
node_end "$usb_pid"
expect_sound "brix output: the USB output played while the HDMI one was away" "$work/returnusb.wav" 48000 2 - 440 16000
expect_sound "brix output: the HDMI output played what came after its return" "$work/returnedhdmi.wav" 48000 2 - 440 16000

# The preferred output is there again and held by another program: what
# plays goes on without a hole, and auto moves once it is free.
node 0 steadyusb --kind usb --name "USB: Fake card"
usb_pid=$node_pid
server
node 1 heldhdmi --kind hdmi --name "HDMI: Fake monitor" --busy
hdmi_pid=$node_pid
timeout 20 "$play" tone 440 5 || fail "brix output: a tone while the preferred output is held"
status_has "brix output: the preferred output is there and held: auto plays on where it does, no problem said" "output = auto$line" "output-problem = $line" "holder = $line"
kill -USR1 "$hdmi_pid"
taken heldhdmi || fail "brix output: the preferred output is free: auto stays on the USB one: $(cat "$work/audiod.log")"
timeout 10 "$play" play "$work/tone.wav" || fail "brix output: playing after auto moved"
server_end
node_end "$usb_pid"
node_end "$hdmi_pid"
[[ $(grep -c "held" "$work/steadyusb.log") -eq 1 ]] || fail "brix output: the USB output was let go while the HDMI one was held: $(cat "$work/steadyusb.log")"
heard "brix output: the tone over USB has no hole from the tries" --no-holes "$work/steadyusb.wav" 440 5000
heard "brix output: what came after is on HDMI" "$work/heldhdmi.wav" 440 2000

# Two monitors: the first one goes, the second plays, the first comes back.
node 0 firstmonitor --kind hdmi --name "HDMI: Fake monitor" --vanish-after 300
hdmi_pid=$node_pid
node 1 secondmonitor --kind displayport --name "DisplayPort: Fake monitor"
other_pid=$node_pid
server
timeout 10 "$play" tone 440 1 || fail "brix output: a tone while the first monitor went"
wait "$hdmi_pid" 2> /dev/null || true
taken secondmonitor || fail "brix output: the first monitor went: the second was not taken: $(cat "$work/audiod.log")"
node 0 firstagain --kind hdmi --name "HDMI: Fake monitor"
hdmi_pid=$node_pid
taken firstagain || fail "brix output: the first monitor is back: auto stays on the second: $(cat "$work/audiod.log")"
[[ $(timers) -eq 0 ]] || fail "brix output: auto is back on the first monitor, and the server has $(timers) timers"
echo "ok   brix output: of two monitors auto goes back to the first"
server_end
node_end "$hdmi_pid"
node_end "$other_pid"

# The output audio.conf kept is not there at the start and comes later: it
# is taken then, from auto's, by the number it has.
printf 'output = brix:usb:USB: Fake card\n' > "$XDG_CONFIG_HOME/mlx/audio.conf"
node 0 savedhdmi --kind hdmi --name "HDMI: Fake monitor"
hdmi_pid=$node_pid
server
status_has "brix output: the output chosen last time is not there: auto's choice" "output = auto$line" "output-problem = $line"
node 1 savedusb --kind usb --name "USB: Fake card"
usb_pid=$node_pid
taken savedusb || fail "brix output: the output chosen last time came: auto stays: $(cat "$work/audiod.log")"
status_has "brix output: it came later: taken" "output = brix:1$line" "output-problem = $line"
kept "brix output: and audio.conf keeps it" "brix:usb:USB: Fake card"
[[ $(timers) -eq 0 ]] || fail "brix output: the output chosen last time plays, and the server has $(timers) timers"
timeout 10 "$play" play "$work/tone.wav" || fail "brix output: playing to the output chosen last time"
server_end
node_end "$usb_pid"
heard "brix output: and played to" "$work/savedusb.wav" 440 2000

# The same with a choice of the person's before it comes: that one stays.
for choice in brix:0 auto; do
    printf 'output = brix:usb:USB: Fake card\n' > "$XDG_CONFIG_HOME/mlx/audio.conf"
    server
    "$play" output "$choice" || fail "brix output: choosing $choice while the output chosen last time is away"
    [[ $(timers) -eq 0 ]] || fail "brix output: $choice was chosen, and the server has $(timers) timers"
    node 1 "stays${choice/:/}" --kind usb --name "USB: Fake card"
    usb_pid=$node_pid
    sleep 2.5
    status_has "brix output: $choice chosen before the output of last time came: it stays" "output = $choice$line" "output-problem = $line"
    ! grep -q "held" "$work/stays${choice/:/}.log" || fail "brix output: the output of last time was taken from the person's $choice"
    kept "brix output: and is what audio.conf keeps" "$([[ $choice == auto ]] && echo auto || echo "brix:hdmi:HDMI: Fake monitor")"
    server_end
    node_end "$usb_pid"
done

# One of no name yet (the file from before had a number): what comes at
# that number is it, and is kept as the device; busy, it is waited for and
# auto's output plays on.
printf 'output = brix:1\n' > "$XDG_CONFIG_HOME/mlx/audio.conf"
server
node 1 numberusb --kind usb --name "USB: Fake card" --busy
usb_pid=$node_pid
sleep 2.5
status_has "brix output: the output of last time came and is held: auto's plays on" "output = auto$line" "output-problem = $line"
kill -USR1 "$usb_pid"
taken numberusb || fail "brix output: the output of last time is free: auto stays: $(cat "$work/audiod.log")"
status_has "brix output: and taken once it is free" "output = brix:1$line" "output-problem = $line"
kept "brix output: known by its number until then, it is kept as the device" "brix:usb:USB: Fake card"
server_end
node_end "$usb_pid"
node_end "$hdmi_pid"
rm -f "$XDG_CONFIG_HOME/mlx/audio.conf"

# The output chosen is the device: two monitors whose numbers are swapped
# between two starts of the server, then while it runs. (auto would take
# the lower number each time; the one not chosen is never held.)
one=(--kind hdmi --name "HDMI: DELL U2720Q")
other=(--kind displayport --name "DisplayPort: DELL U2720Q")
node 0 swap1one "${one[@]}"
one_pid=$node_pid
node 1 swap1other "${other[@]}"
other_pid=$node_pid
server --output null
"$play" output brix:1 || fail "brix output: choosing the second monitor"
status_has "brix output: the second monitor chosen by its number" "output = brix:1$line" "output-problem = $line"
kept "brix output: and kept as the device" "brix:displayport:DisplayPort: DELL U2720Q"
server_end
node_end "$one_pid"
node_end "$other_pid"
node 0 swap2other "${other[@]}"
other_pid=$node_pid
node 1 swap2one "${one[@]}"
one_pid=$node_pid
server
status_has "brix output: the numbers swapped between two starts: the monitor chosen, by its new number" "output = brix:0$line" "output-problem = $line"
timeout 10 "$play" play "$work/tone.wav" || fail "brix output: playing to the monitor chosen after a restart"
# Both go, and the other one comes first, at the number the chosen one
# had: it is not taken. Then the chosen one comes.
node_end "$one_pid"
node_end "$other_pid"
node 0 swap3one "${one[@]}"
one_pid=$node_pid
sleep 2.5
status_has "brix output: both monitors went and the other one came at the number of the chosen one: still waited for" "output-problem = missing$line" "device = p${tab}brix:0${tab}HDMI: DELL U2720Q$line"
node 1 swap3other "${other[@]}"
other_pid=$node_pid
playing_again
status_has "brix output: the monitor chosen came back at the other number: taken" "output = brix:1$line" "output-problem = $line"
timeout 10 "$play" play "$work/tone.wav" || fail "brix output: playing to the monitor chosen after both came back"
kept "brix output: audio.conf keeps it all the while" "brix:displayport:DisplayPort: DELL U2720Q"
server_end
# --output brix:N is the number, whatever audio.conf keeps and whichever
# device is there.
server --output brix:0
status_has "brix output: --output brix:0 is the output 0" "output = brix:0$line" "output-problem = $line"
timeout 10 "$play" play "$work/float44.wav" || fail "brix output: playing to --output brix:0"
node_end "$one_pid"
node 0 numbered --kind usb --name "USB: Fake card"
usb_pid=$node_pid
playing_again
status_has "brix output: and stays the number when another device comes there" "output = brix:0$line" "output-problem = $line" "device = p${tab}brix:0${tab}USB: Fake card$line"
grep -q "held" "$work/numbered.log" || fail "brix output: --output brix:0 does not play to the device there now: $(cat "$work/audiod.log")"
server_end
node_end "$usb_pid"
node_end "$other_pid"
! grep -q "held" "$work/swap2one.log" || fail "brix output: the monitor not chosen was held after a restart: $(cat "$work/swap2one.log")"
[[ $(grep -c "held" "$work/swap3one.log") -eq 1 ]] || fail "brix output: the monitor not chosen was held while the server ran: $(cat "$work/swap3one.log")"
heard "brix output: the monitor chosen played what came after the restart" "$work/swap2other.wav" 440 2000
heard "brix output: the monitor chosen played what came after both came back" "$work/swap3other.wav" 440 2000
heard "brix output: --output brix:0 played to the output 0" "$work/swap3one.wav" 440 1500

# audio.conf as it was written before (the number): that output at this
# start, and the file says the device from then on. Not there: the number
# stays, as a device that is not there does.
printf 'output = brix:1\nvolume = 70\n' > "$XDG_CONFIG_HOME/mlx/audio.conf"
node 0 old0 "${one[@]}"
one_pid=$node_pid
node 1 old1 --kind usb --name "USB: Fake card"
usb_pid=$node_pid
server
status_has "brix output: an audio.conf with a number: that output" "output = brix:1$line" "output-problem = $line"
kept "brix output: and the file says the device from then on" "brix:usb:USB: Fake card"
grep -qx "volume = 70" "$XDG_CONFIG_HOME/mlx/audio.conf" || fail "brix output: the volume went when audio.conf got the device: $(cat "$XDG_CONFIG_HOME/mlx/audio.conf")"

# What is no output's number is no spec: refused, never kept, from a
# client, from the command line and in the file.
for spec in brix:12 brix: brix:8 brix:x "brix:usb:USB: Fake card"; do
    "$play" output brix:1 || fail "brix output: choosing an output"
    "$play" output "$spec" || fail "brix output: asking for $spec"
    "$play" volume 60 || fail "brix output: the volume"
    [[ "$("$play" status)$line" == *"output = brix:1$line"* ]] || fail "brix output: $spec changed the output: $("$play" status)"
    grep -qxF "output = brix:usb:USB: Fake card" "$XDG_CONFIG_HOME/mlx/audio.conf" || fail "brix output: after $spec the chosen device is not kept: $(cat "$XDG_CONFIG_HOME/mlx/audio.conf")"
done
echo "ok   brix output: a spec that is none leaves the output, and the device that is kept, as they were"
[[ $(grep -c "^resonance: an output is auto, brix:N" "$work/audiod.log") -eq 5 ]] || fail "brix output: what a client asked for was not refused: $(cat "$work/audiod.log")"
server_end
for spec in brix:12 brix: brix:8 brix:x; do
    status=0
    MLX_BRIX_SOUND="$work/sound" timeout 5 "$work/resonance" --input none --output "$spec" > "$work/refused.txt" 2>&1 || status=$?
    [[ $status -ne 0 && $status -ne 124 ]] && grep -q "^resonance: an output is auto, brix:N" "$work/refused.txt" || fail "brix output: --output $spec was not refused ($status): $(cat "$work/refused.txt")"
done
printf 'output = brix:12\n' > "$XDG_CONFIG_HOME/mlx/audio.conf"
server
status_has "brix output: what is no output's number is refused, by a client and on the command line; in audio.conf it is passed over" "output = auto$line" "output-problem = $line"
"$play" volume 60 || fail "brix output: the volume"
kept "brix output: and it does not stay there" "auto"

# Chosen while no output has that number: the device that comes there is
# the one chosen.
"$play" output brix:3 || fail "brix output: choosing an output that is not there"
kept "brix output: a number nothing has is all there is to keep" "brix:3"
node 3 late "${other[@]}"
other_pid=$node_pid
playing_again
status_has "brix output: taken when a device comes there" "output = brix:3$line" "output-problem = $line"
kept "brix output: which is the device kept then" "brix:displayport:DisplayPort: DELL U2720Q"
server_end
node_end "$one_pid"
node_end "$usb_pid"
node_end "$other_pid"

# Two alike: the one chosen while the server runs, the lowest number at
# the next start. The name is a device's own words: whatever its bytes
# are, it is one line of the file, and found again.
odd=$'USB: 100% \xc3\xa4 = #1\n\toutput = null '
node 1 alike1 --kind usb --name "$odd"
first=$node_pid
node 2 alike2 --kind usb --name "$odd"
second=$node_pid
node 4 alike4 --kind analog --name "$odd"
third=$node_pid
server
"$play" output brix:2 || fail "brix output: choosing the second of two alike"
status_has "brix output: the second of two alike chosen: that one" "output = brix:2$line" "output-problem = $line"
kept "brix output: a name of any bytes is one line of audio.conf" $'brix:usb:USB: 100%25 \xc3\xa4 = #1%0A%09output = null%20'
server_end
server
status_has "brix output: at the next start the lowest number of the two" "output = brix:1$line" "output-problem = $line"
"$play" output brix:4 || fail "brix output: choosing the one of another kind"
server_end
server
status_has "brix output: one of the same name and another kind is another device" "output = brix:4$line" "output-problem = $line"
# (Held by another program it is not gone: it is waited for, though the
# one like it is free.)
node_end "$second"
node 2 alikebusy --kind usb --name "$odd" --busy
second=$node_pid
"$play" output brix:2 || fail "brix output: choosing one of two alike that is held"
sleep 2.5
status_has "brix output: one of two alike held by another program: waited for, the other one not taken" "output = brix:2$line" "output-problem = busy$line"
kill -USR1 "$second"
playing_again
status_has "brix output: and taken once it is free" "output = brix:2$line" "output-problem = $line"
server_end
node_end "$first"
node_end "$second"
node_end "$third"
rm -f "$XDG_CONFIG_HOME/mlx/audio.conf"

# An output that is there and cannot be played to is not said to be missing.
node 0 unsuited --bits 8
server --output brix:0
status_has "brix output: an output of 8 bits: playing to nobody" "output = brix:0$line" "output-problem = failed$line"
grep -q "^audio: playing to nobody: the sound output is there but cannot be used; trying again every 2 s$" "$work/audiod.log" || fail "brix output: an output that cannot be played to: $(cat "$work/audiod.log")"
echo "ok   brix output: and the log says that it is there"
server_end
node_end "$node_pid"
server --output brix:0
grep -q "^audio: playing to nobody: no sound output; trying again every 2 s$" "$work/audiod.log" || fail "brix output: no output: $(cat "$work/audiod.log")"
echo "ok   brix output: one that is not there is said not to be"
node 0 given --kind usb --name "USB: Fake card"
playing_again
status_has "brix output: --output's is taken when a device comes there" "output = brix:0$line" "output-problem = $line"
[[ ! -e "$XDG_CONFIG_HOME/mlx/audio.conf" ]] || fail "brix output: --output alone was written to audio.conf: $(cat "$XDG_CONFIG_HOME/mlx/audio.conf")"
echo "ok   brix output: and audio.conf is not written for it"
server_end
node_end "$node_pid"
echo "all MLX Audio checks passed"
