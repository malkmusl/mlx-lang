#!/usr/bin/env bash
# std.live and std.live_read with the self-hosted compiler:
# tests/support/live_program.mlx makes its live segment, writes frames,
# samples, allocations, a snapshot and names into it and reads them back
# with a reader as a watcher would; it laps the frame ring and checks that
# a fresh reader starts at the oldest frame still there, never one torn;
# it maps the segment again from its descriptor (a high one), read-only
# and writable, as a watcher does (live_read.map).
# Then std.live's check points, on a clock 100 times as fast
# (MLX_LIVE_TEST_CLOCK): the segment made after a second alive, the
# watcher's bits turning toggles on and (without a heartbeat) off, a forked
# child's own segment (with the page a child sees zeroed, and without it,
# as on brixOS); and MLX_PROFILE making the segment at once and turning
# the profile on from the start; a loop's turns and frames reaching check
# points; and std.diagnostics' frames, which a watcher's FRAMES bit turns
# on and off, into the segment, a later GPU time as a second entry. Last the
# main thread's sampler: a watcher's PROFILE bit gives samples named at the
# check points (the functions the program spent its time in), sleeps the
# signal cuts short still sleep their time, the bit off adds none; and a
# forked child of a program started with MLX_PROFILE=1 samples into its own
# segment. Then memory: a watcher's MEMORY bit starts std.leaks from that
# moment, through the heap's allocator kept before it; the blocks from
# before are counted, not said as invalid frees; the blocks taken after
# are in the segment's snapshot and allocation ring with the function
# that asked; and without the bit nothing is seen and nothing said. The
# bit on, off and on again while the heap and the pages hand the same
# addresses out again: no double free said, the blocks given back.
# Last the backup files in $XDG_STATE_HOME/mlx/live/live_program: of 12
# runs with MLX_FRAMES the newest 10 kept, which `mlx-codemap frames`
# lists; a profile with MLX_PROFILE=1 naming `spin`, which `mlx-codemap
# hot` reads; the memory a watcher's bit records; and a program that
# crashes while watched leaves its frames and its samples up to the crash.
# std.live_watch maps the program's own segment through its API
# (attachOwn, want, beat, release). Last the bus (std.live_bus), with tests/support/fake_bus.mlx where a bus
# is wanted: no bus (a dead socket path) costs 3 connects in 30 s of the
# live clock and under 100 ms of looks, and while it waits a check point
# reads the clock once in 64; a program with a handler of its own for
# SIGRTMIN+3 never registers, nor one that called live_bus.refuse(); a
# D-Bus-only bus is tried once and never again; a bus that closes before
# a byte three times, then never again; a full bus (its BUSY preamble)
# again after a wait that doubles, never refused; a bus that never
# answers costs one try and no wait; a bus that answers and closes (a
# Register refused for now) is tried again after a wait that doubles, not
# at each look; a bus that says the Register is refused for good
# (org.mlx.Live.Error.Refused) is tried once; a native bus is sent the
# preamble, Hello and Register with the segment's descriptor, from a
# program idle in a loop of std.turns (SIGIO ignored, and at its default
# again in a program it starts); a native bus that never replies to the
# Register (fake_bus native_noreply) is taken as registered 1 s of the
# clock after its preamble; a bus that ends and starts again is
# registered with again within one wait of the program; a wake that comes
# while the look is held is not lost; and a program idle in a sleep, a
# poll or an epoll wait runs its toggle within 200 ms of SIGRTMIN+3, and
# not without it.
#
#   tests/run_live.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# The backup files, the crash log: here, not in the user's state.
export XDG_STATE_HOME="$work/state"
backup="$work/state/mlx/live/live_program"

"$compiler" --quiet tests/support/live_program.mlx -o "$work/live_program"
"$compiler" --quiet tools/codemap/main.mlx -o "$work/mlx-codemap"
"$compiler" --quiet tests/support/fake_bus.mlx -o "$work/fake_bus"
# No bus anywhere unless a line names one (the session's and the system's
# addresses: sockets that are not there).
export DBUS_SESSION_BUS_ADDRESS="unix:path=$work/no-session-bus"
export DBUS_SYSTEM_BUS_ADDRESS="unix:path=$work/no-system-bus"
status=0
"$work/live_program" > "$work/live.out" 2>&1 || status=$?
if [[ $status -eq 13 ]]; then
    echo "ok   live: segment written and read back, ring lapped, mapped again from its descriptor"
else
    echo "FAIL live: live_program exited $status"
    sed 's/^/     /' "$work/live.out"
    exit 1
fi

status=0
MLX_LIVE_TEST_CLOCK=100 "$work/live_program" checkpoints > "$work/checkpoints.out" 2>&1 || status=$?
if [[ $status -eq 13 ]]; then
    MLX_LIVE_TEST_CLOCK=100 "$work/live_program" branch > "$work/branch.out" 2>&1 || status=$?
fi
if [[ $status -eq 13 ]]; then
    MLX_LIVE_TEST_CLOCK=100 MLX_PROFILE=1 "$work/live_program" flags > "$work/flags.out" 2>&1 || status=$?
fi
if [[ $status -eq 13 ]]; then
    echo "ok   live: created after a second, toggled by the control word and the flags"
else
    echo "FAIL live: live_program's check points exited $status"
    sed 's/^/     /' "$work/checkpoints.out" "$work"/branch.out "$work"/flags.out 2>/dev/null || true
    exit 1
fi

status=0
MLX_LIVE_TEST_CLOCK=100 "$work/live_program" turns_reach > "$work/turns_reach.out" 2>&1 || status=$?
if [[ $status -eq 13 ]]; then
    MLX_LIVE_TEST_CLOCK=100 XDG_RUNTIME_DIR="$work" "$work/live_program" frames_reach > "$work/frames_reach.out" 2>&1 || status=$?
fi
if [[ $status -eq 13 ]]; then
    echo "ok   live: a loop's turns and frames are check points"
else
    echo "FAIL live: live_program turns_reach / frames_reach exited $status"
    sed 's/^/     /' "$work/turns_reach.out" "$work"/frames_reach.out 2>/dev/null || true
    exit 1
fi

status=0
MLX_LIVE_TEST_CLOCK=100 XDG_RUNTIME_DIR="$work" "$work/live_program" watch_own > "$work/watch_own.out" 2>&1 || status=$?
if [[ $status -eq 13 ]]; then
    echo "ok   live: live_watch.attachOwn maps the program's own segment; want, beat and release through the API"
else
    echo "FAIL live: live_program watch_own exited $status"
    sed 's/^/     /' "$work/watch_own.out"
    exit 1
fi

status=0
MLX_LIVE_TEST_CLOCK=100 XDG_RUNTIME_DIR="$work" "$work/live_program" watch_leaks > "$work/watch_leaks.out" 2>&1 || status=$?
if [[ $status -eq 13 ]]; then
    echo "ok   live: live_watch closes every descriptor a wrong answer carries, keeps one segment; a memfd shorter than the segment is not mapped"
else
    echo "FAIL live: live_program watch_leaks exited $status"
    sed 's/^/     /' "$work/watch_leaks.out"
    exit 1
fi

status=0
MLX_LIVE_TEST_CLOCK=100 XDG_RUNTIME_DIR="$work" "$work/live_program" frames > "$work/frames.out" 2>&1 || status=$?
if [[ $status -eq 13 ]]; then
    echo "ok   live: frames"
else
    echo "FAIL live: live_program frames exited $status"
    sed 's/^/     /' "$work/frames.out"
    exit 1
fi

status=0
MLX_LIVE_TEST_CLOCK=100 "$work/live_program" profile > "$work/profile.out" 2>&1 || status=$?
if [[ $status -eq 13 ]]; then
    # (The child's profile is a file of its own, beside its parent's.)
    rm -rf -- "$work/state/mlx/live"
    MLX_LIVE_TEST_CLOCK=100 MLX_PROFILE=1 "$work/live_program" profile_fork > "$work/profile_fork.out" 2>&1 || status=$?
    if [[ $status -eq 13 && $(ls "$backup"/*.profile 2> /dev/null | wc -l) -ne 2 ]]; then status=2; fi
fi
if [[ $status -eq 13 ]]; then
    echo "ok   live: profile"
else
    echo "FAIL live: live_program's profile exited $status (2: not a profile each for parent and child)"
    sed 's/^/     /' "$work/profile.out" "$work"/profile_fork.out 2>/dev/null || true
    exit 1
fi

status=0
MLX_LIVE_TEST_CLOCK=100 XDG_RUNTIME_DIR="$work" "$work/live_program" memory > "$work/memory.out" 2>&1 || status=$?
if [[ $status -eq 13 && -s "$work/memory.out" ]]; then status=1; fi
if [[ $status -eq 13 ]]; then
    MLX_LIVE_TEST_CLOCK=100 XDG_RUNTIME_DIR="$work" "$work/live_program" memory_unwatched > "$work/memory_unwatched.out" 2>&1 || status=$?
    if [[ $status -eq 13 && -s "$work/memory_unwatched.out" ]]; then status=2; fi
fi
if [[ $status -eq 13 ]] && ! ls "$backup"/*.memory > /dev/null 2>&1; then status=3; fi
if [[ $status -eq 13 ]]; then
    echo "ok   live: memory from the moment of watching"
else
    echo "FAIL live: live_program's memory exited $status (1, 2: it said something; 3: no .memory backup)"
    sed 's/^/     /' "$work/memory.out" "$work"/memory_unwatched.out 2>/dev/null || true
    exit 1
fi

status=0
MLX_LIVE_TEST_CLOCK=100 XDG_RUNTIME_DIR="$work" "$work/live_program" memory_again > "$work/memory_again.out" 2>&1 || status=$?
if [[ $status -eq 13 && -s "$work/memory_again.out" ]]; then status=1; fi
if [[ $status -eq 13 ]]; then
    echo "ok   live: memory on, off and on again: addresses handed out again are no double free, and go back"
else
    echo "FAIL live: live_program's memory_again exited $status (1: it said something)"
    sed 's/^/     /' "$work/memory_again.out"
    exit 1
fi

# The backup files: 12 runs, the newest 10 kept.
rm -rf -- "$work/state/mlx/live"
pids=()
for run in $(seq 12); do
    status=0
    pid=$(MLX_FRAMES=1 XDG_RUNTIME_DIR="$work/run" "$work/live_program" frames_file 2> "$work/frames_file.err") || status=$?
    if [[ $status -ne 13 || -s "$work/frames_file.err" ]]; then
        echo "FAIL live: live_program frames_file exited $status"
        sed 's/^/     /' "$work/frames_file.err"
        exit 1
    fi
    pids+=("$pid")
done
kept=$(ls "$backup"/*.frames 2> /dev/null | wc -l)
missing=""
for run in $(seq 2 11); do
    ls "$backup/${pids[$run]}"-*.frames > /dev/null 2>&1 || missing+=" ${pids[$run]}"
done
for run in 0 1; do
    if ls "$backup/${pids[$run]}"-*.frames > /dev/null 2>&1; then missing+=" (${pids[$run]} kept)"; fi
done
if [[ $kept -eq 10 && -z "$missing" ]]; then
    echo "ok   live: frames backed up, the last 10 runs kept"
else
    echo "FAIL live: $kept frame files kept, of the newest 10 missing:$missing"
    ls -l "$backup" | sed 's/^/     /'
    exit 1
fi
# (The newest of the runs: they began in the same second, any kept one.)
XDG_RUNTIME_DIR="$work/run" "$work/mlx-codemap" frames live_program > "$work/codemap_frames.out" 2>&1 || true
shown=$(sed -n 's/^live_program (pid \([0-9]*\), ended): 12 frames.*/\1/p' "$work/codemap_frames.out")
if [[ -n "$shown" && " ${pids[*]:2} " == *" $shown "* ]]; then
    echo "ok   live: mlx-codemap frames reads the backup"
else
    echo "FAIL live: mlx-codemap frames does not read the backup"
    sed 's/^/     /' "$work/codemap_frames.out"
    exit 1
fi

status=0
MLX_LIVE_TEST_CLOCK=100 MLX_PROFILE=1 "$work/live_program" profile_file > "$work/profile_file.out" 2>&1 || status=$?
profile=$(ls "$backup"/*.profile 2> /dev/null | to_end head -1 || true)
if [[ $status -eq 13 && -n "$profile" ]] \
    && head -1 "$profile" | to_end grep -q "^profile	live_program	[0-9]*	[0-9]*	5000	processor$" \
    && grep -q "^[0-9]*	[0-9]*	tests/support/live_program.mlx:[0-9]*:spin$" "$profile"; then
    echo "ok   live: the profile backed up, counts per function"
else
    echo "FAIL live: live_program profile_file exited $status, profile ${profile:-none}"
    sed 's/^/     /' "$work/profile_file.out" ${profile:+"$profile"}
    exit 1
fi
env -u MLX_PROFILES XDG_RUNTIME_DIR="$work/run" "$work/mlx-codemap" hot tests/support > "$work/hot.out" 2>&1 || true
if head -5 "$work/hot.out" | to_end grep -q "^tests/support/live_program.mlx:[0-9]*:[0-9]*: function spin"; then
    echo "ok   live: mlx-codemap hot reads the profile backed up"
else
    echo "FAIL live: mlx-codemap hot does not read the profile backed up"
    sed 's/^/     /' "$work/hot.out" | to_end head -20
    exit 1
fi

# A short program (300 ms) with MLX_PROFILE=1 and no check point, whose
# main just returns: its whole run is in its profile all the same.
rm -rf -- "$work/state/mlx/live"
status=0
MLX_PROFILE=1 "$work/live_program" profile_short > "$work/profile_short.out" 2>&1 || status=$?
profile=$(ls "$backup"/*.profile 2> /dev/null | to_end head -1 || true)
samples=$( [[ -n "$profile" ]] && head -1 "$profile" | cut -f4 || echo 0)
if [[ $status -eq 13 && "$samples" -ge 40 ]] \
    && grep -q "^[0-9]*	[0-9]*	tests/support/live_program.mlx:[0-9]*:spinQuietly$" "$profile"; then
    echo "ok   live: a short program's whole profile backed up at its end"
else
    echo "FAIL live: live_program profile_short exited $status, ${samples:-no} samples in ${profile:-no profile}"
    sed 's/^/     /' "$work/profile_short.out" ${profile:+"$profile"}
    exit 1
fi

rm -rf -- "$work/state/mlx/live"
status=0
pid=$(MLX_FRAMES=1 MLX_PROFILE=1 MLX_LEAK_CHECK=1 XDG_RUNTIME_DIR="$work/run" "$work/live_program" crash 2> "$work/crash.err") || status=$?
frames_file=$(ls "$backup/$pid"-*.frames 2> /dev/null | to_end head -1 || true)
profile=$(ls "$backup/$pid"-*.profile 2> /dev/null | to_end head -1 || true)
drawn=$( [[ -n "$frames_file" ]] && head -1 "$frames_file" | cut -f5 || echo 0)
samples=$( [[ -n "$profile" ]] && head -1 "$profile" | cut -f4 || echo 0)
memory_file=$(ls "$backup/$pid"-*.memory 2> /dev/null | to_end head -1 || true)
# (13: the segment, mapped by the parent, said CRASHED.)
if [[ $status -eq 13 && "$drawn" == 15 && "$samples" -ge 60 && -n "$memory_file" ]] \
    && grep -q "^[0-9]*	[0-9]*	tests/support/live_program.mlx:[0-9]*:spin$" "$profile"; then
    echo "ok   live: a crash leaves the frames, the samples up to it and the memory; the segment says CRASHED"
else
    echo "FAIL live: live_program crash exited $status: ${drawn:-no} frames, ${samples:-no} samples, memory ${memory_file:-none} in its files"
    sed 's/^/     /' "$work/crash.err" | to_end head -20
    exit 1
fi

# A state directory whose path is long (2500 bytes): the backup files are
# written whole or not at all, nothing past their paths' room, and the
# program runs on as it would.
long="$work/long"
while [[ ${#long} -lt 2500 ]]; do long+="/$(printf 'd%.0s' $(seq 200))"; done
mkdir -p "$long"
status=0
MLX_FRAMES=1 XDG_STATE_HOME="$long" XDG_RUNTIME_DIR="$work/run" "$work/live_program" frames_file > /dev/null 2> "$work/long_frames.err" || status=$?
if [[ $status -eq 13 ]]; then
    MLX_LIVE_TEST_CLOCK=100 MLX_PROFILE=1 XDG_STATE_HOME="$long" XDG_RUNTIME_DIR="$work/run" "$work/live_program" profile_file > /dev/null 2> "$work/long_profile.err" || status=$?
fi
stray=$(find "$long" -type f ! -regex '.*/[0-9]*-[0-9]*\.\(frames\|profile\)' 2> /dev/null | wc -l)
if [[ $status -eq 13 && ! -s "$work/long_frames.err" && ! -s "$work/long_profile.err" && $stray -eq 0 ]]; then
    echo "ok   live: a long state directory: no backup past its path's room, the program unharmed"
else
    echo "FAIL live: with a state directory of ${#long} bytes: exit $status, $stray stray files"
    sed 's/^/     /' "$work/long_frames.err" "$work/long_profile.err" | to_end head -20
    exit 1
fi

# The bus. fake_bus is ready once its socket is there.
start_bus() {
    "$work/fake_bus" "$1" "$2" > "$work/fake_bus.out" 2>&1 &
    bus_pid=$!
    for _ in $(seq 500); do [[ -S "$2" ]] && return 0; sleep 0.01; done
    return 1
}

status=0
DBUS_SESSION_BUS_ADDRESS="unix:path=$work/none" MLX_LIVE_TEST_CLOCK=100 "$work/live_program" register_no_bus > "$work/register_no_bus.out" 2>&1 || status=$?
if [[ $status -eq 60 ]]; then
    echo "ok   live: no bus: 3 connects in 30 s of the live clock, under 100 ms of looks, the clock read at one check point in 64, never registered"
else
    echo "FAIL live: live_program register_no_bus exited $status (60: ok)"
    sed 's/^/     /' "$work/register_no_bus.out"
    exit 1
fi

status=0
DBUS_SESSION_BUS_ADDRESS="unix:path=$work/none" MLX_LIVE_TEST_CLOCK=100 "$work/live_program" register_own_handler > "$work/register_own_handler.out" 2>&1 || status=$?
if [[ $status -eq 66 ]]; then
    echo "ok   live: a program with its own handler of SIGRTMIN+3: left alone, never registers"
else
    echo "FAIL live: live_program register_own_handler exited $status (66: ok)"
    sed 's/^/     /' "$work/register_own_handler.out"
    exit 1
fi

status=0
DBUS_SESSION_BUS_ADDRESS="unix:path=$work/none" MLX_LIVE_TEST_CLOCK=100 "$work/live_program" refuse_no_handler > "$work/refuse_no_handler.out" 2>&1 || status=$?
if [[ $status -eq 13 ]]; then
    echo "ok   live: a program that called live_bus.refuse(): no handler of SIGRTMIN+3 set, no connect"
else
    echo "FAIL live: live_program refuse_no_handler exited $status (13: ok)"
    sed 's/^/     /' "$work/refuse_no_handler.out"
    exit 1
fi

status=0
bus_status=0
if start_bus dbus "$work/dbus.sock"; then
    DBUS_SESSION_BUS_ADDRESS="unix:path=$work/dbus.sock" MLX_LIVE_TEST_CLOCK=100 "$work/live_program" register_dbus_bus > "$work/register_dbus_bus.out" 2>&1 || status=$?
    wait "$bus_pid" || bus_status=$?
fi
if [[ $status -eq 61 && $bus_status -eq 71 ]]; then
    echo "ok   live: a D-Bus-only bus: tried once, refused, never again"
else
    echo "FAIL live: live_program register_dbus_bus exited $status (61: ok), fake_bus $bus_status (71: one connection)"
    sed 's/^/     /' "$work/register_dbus_bus.out" "$work/fake_bus.out"
    exit 1
fi

status=0
bus_status=0
if start_bus close "$work/close.sock"; then
    DBUS_SESSION_BUS_ADDRESS="unix:path=$work/close.sock" MLX_LIVE_TEST_CLOCK=100 "$work/live_program" register_closing_bus > "$work/register_closing_bus.out" 2>&1 || status=$?
    wait "$bus_pid" || bus_status=$?
fi
if [[ $status -eq 64 && $bus_status -eq 73 ]]; then
    echo "ok   live: a bus that closes before a byte: tried three times, then refused"
else
    echo "FAIL live: live_program register_closing_bus exited $status (64: ok), fake_bus $bus_status (73: three connections)"
    sed 's/^/     /' "$work/register_closing_bus.out" "$work/fake_bus.out"
    exit 1
fi

status=0
bus_status=0
if start_bus busy "$work/busy.sock"; then
    DBUS_SESSION_BUS_ADDRESS="unix:path=$work/busy.sock" MLX_LIVE_TEST_CLOCK=100 "$work/live_program" register_busy_bus > "$work/register_busy_bus.out" 2>&1 || status=$?
    wait "$bus_pid" || bus_status=$?
fi
if [[ $status -eq 65 && $bus_status -eq 73 ]]; then
    echo "ok   live: a full bus (its BUSY preamble, then closed): tried again after 10 s, then 20 s, never refused"
else
    echo "FAIL live: live_program register_busy_bus exited $status (65: ok), fake_bus $bus_status (73: three connections in 60 s)"
    sed 's/^/     /' "$work/register_busy_bus.out" "$work/fake_bus.out"
    exit 1
fi

status=0
bus_status=0
if start_bus silent "$work/silent.sock"; then
    DBUS_SESSION_BUS_ADDRESS="unix:path=$work/silent.sock" MLX_LIVE_TEST_CLOCK=100 "$work/live_program" register_silent_bus > "$work/register_silent_bus.out" 2>&1 || status=$?
    wait "$bus_pid" || bus_status=$?
fi
if [[ $status -eq 67 && $bus_status -eq 71 ]]; then
    echo "ok   live: a bus that never answers: one try, pending, under 100 ms of looks (nothing waited for)"
else
    echo "FAIL live: live_program register_silent_bus exited $status (67: ok), fake_bus $bus_status (71: one connection)"
    sed 's/^/     /' "$work/register_silent_bus.out" "$work/fake_bus.out"
    exit 1
fi

status=0
bus_status=0
if start_bus refuse "$work/refuse.sock"; then
    DBUS_SESSION_BUS_ADDRESS="unix:path=$work/refuse.sock" MLX_LIVE_TEST_CLOCK=100 "$work/live_program" register_refusing_bus > "$work/register_refusing_bus.out" 2>&1 || status=$?
    wait "$bus_pid" || bus_status=$?
fi
if [[ $status -eq 68 && $bus_status -eq 73 ]]; then
    echo "ok   live: a bus that answers and closes (a Register refused for now): tried again after 10 s, then 20 s, not at each look"
else
    echo "FAIL live: live_program register_refusing_bus exited $status (68: ok), fake_bus $bus_status (73: three connections in 60 s)"
    sed 's/^/     /' "$work/register_refusing_bus.out" "$work/fake_bus.out"
    exit 1
fi

status=0
bus_status=0
if start_bus refuse_for_good "$work/refused.sock"; then
    # (At 10 times the clock, not 100: the 1 s a bus has to say no is
    # 100 ms here, the error comes 20 ms after the preamble.)
    DBUS_SESSION_BUS_ADDRESS="unix:path=$work/refused.sock" MLX_LIVE_TEST_CLOCK=10 "$work/live_program" register_refused_bus > "$work/register_refused_bus.out" 2>&1 || status=$?
    wait "$bus_pid" || bus_status=$?
fi
if [[ $status -eq 69 && $bus_status -eq 71 ]]; then
    echo "ok   live: a bus that refuses the Register for good (org.mlx.Live.Error.Refused): one try, refused"
else
    echo "FAIL live: live_program register_refused_bus exited $status (69: ok), fake_bus $bus_status (71: one connection)"
    sed 's/^/     /' "$work/register_refused_bus.out" "$work/fake_bus.out"
    exit 1
fi

status=0
bus_status=0
if start_bus native "$work/native.sock"; then
    DBUS_SESSION_BUS_ADDRESS="unix:path=$work/native.sock" MLX_LIVE_TEST_CLOCK=100 "$work/live_program" serve > "$work/serve.out" 2>&1 || status=$?
    wait "$bus_pid" || bus_status=$?
fi
if [[ $status -eq 13 && $bus_status -eq 62 ]]; then
    echo "ok   live: registered with a native bus: preamble, Hello, Register(h s u) with the segment, from a loop's turns; SIGIO at its default in a program it starts"
else
    echo "FAIL live: live_program serve exited $status (13: ok; 213: SIGIO ignored in the program it started), fake_bus $bus_status (62: Register as it should be)"
    sed 's/^/     /' "$work/serve.out" "$work/fake_bus.out"
    exit 1
fi

# A bus that takes the Register and never replies to it (a synapse from
# before that reply): registered once 1 s of the clock passed after its
# preamble, the connection open.
status=0
bus_status=0
if start_bus native_noreply "$work/quiet.sock"; then
    DBUS_SESSION_BUS_ADDRESS="unix:path=$work/quiet.sock" MLX_LIVE_TEST_CLOCK=100 "$work/live_program" serve_quiet > "$work/serve_quiet.out" 2>&1 || status=$?
    wait "$bus_pid" || bus_status=$?
fi
if [[ $status -eq 13 && $bus_status -eq 62 ]]; then
    echo "ok   live: a bus that never replies to the Register: registered once 1 s of the clock passed after its preamble"
else
    echo "FAIL live: live_program serve_quiet exited $status (13: ok; 210: never registered; 216: before the bound), fake_bus $bus_status (62: Register as it should be)"
    sed 's/^/     /' "$work/serve_quiet.out" "$work/fake_bus.out"
    exit 1
fi

# A bus that ends after the registration, another listening on the same
# path before its end is seen: the program, idle in one wait, registers
# with the second within that wait.
status=0
bus_status=0
if start_bus native_end "$work/again.sock"; then
    DBUS_SESSION_BUS_ADDRESS="unix:path=$work/again.sock" MLX_LIVE_TEST_CLOCK=100 "$work/live_program" serve_again > "$work/serve_again.out" 2>&1 || status=$?
    wait "$bus_pid" || bus_status=$?
fi
if [[ $status -eq 13 && $bus_status -eq 62 ]]; then
    echo "ok   live: the bus ended and started again: the program, idle in one wait, registers with it again within it"
else
    echo "FAIL live: serve_again exited $status (13: ok), fake_bus $bus_status (62: both Registers as they should be)"
    sed 's/^/     /' "$work/serve_again.out" "$work/fake_bus.out" 2> /dev/null
    exit 1
fi

status=0
DBUS_SESSION_BUS_ADDRESS="unix:path=$work/none" MLX_LIVE_TEST_CLOCK=100 "$work/live_program" wake_sticky > "$work/wake_sticky.out" 2>&1 || status=$?
if [[ $status -eq 13 ]]; then
    echo "ok   live: a wake that comes while the look is held: looked again once it is let go"
else
    echo "FAIL live: live_program wake_sticky exited $status (13: ok)"
    sed 's/^/     /' "$work/wake_sticky.out"
    exit 1
fi

status=0
MLX_LIVE_TEST_CLOCK=100 "$work/live_program" idle_wake > "$work/idle_wake.out" 2>&1 || status=$?
if [[ $status -eq 63 ]]; then
    echo "ok   live: a program idle in a sleep, a poll or an epoll wait looks within 200 ms of the wake, not without it"
else
    echo "FAIL live: live_program idle_wake exited $status (63: ok)"
    sed 's/^/     /' "$work/idle_wake.out"
    exit 1
fi
