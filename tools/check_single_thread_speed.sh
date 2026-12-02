#!/usr/bin/env bash
# (S), single-thread speed (docs/internals/threads/SMART-THREADS.md 4.0):
# what a single-threaded program costs, in instructions run in user mode,
# never in wall time. Two halves, each held against its own lines of
# tools/single_thread_speed.expected (a line: method, what, passes, the
# count; the commit each method was recorded at on a line of its own):
#
# The Linux host ("steps" or "counter", the method of mlx-profile --count):
#
#   1. the instrument: `mlx-profile --count` on tests/threads/known_count's
#      program, whose instructions are known one by one (its first thread,
#      a child and a thread): the counts must be those;
#   2. tests/threads/single_speed.mlx operation by operation: each
#      operation counted in a run with PASSES passes and in one with none,
#      the instructions of one pass the difference divided by PASSES (it
#      must divide: every pass the same), held against
#      tools/single_thread_speed.expected and SMART-RUNTIME.md 8.1's
#      budget: an allocation and its free in a small class, a turn, a
#      descriptor call (file) and the loop itself no instruction more; a
#      large block, a lock or once pass at most two more; sql's mutex at
#      most ten more (the identity lookup). Fewer is said, and passes;
#   3. the large workloads (mlx4 building itself) only where the host has
#      a processor's counter: by single steps they take days (4.4 x 10^9
#      instructions at about 45 us a step).
#
#   Counted by single steps (no counter: /sys/bus/event_source/devices
#   lists no processor), an iteration of a repeated string instruction is a
#   step (std's block moves are rep movsb: the larger classes' zeroing), and
#   a processor's counter counts the instruction once; so the expected file
#   keeps the numbers of each method apart ("steps", "counter"), and a host
#   is held against those of its own method.
#
# brixOS ("brix"), at one processor under QEMU's -icount shift=0, where the
# time-stamp counter the kernel reads is the guest's instruction count (one
# a nanosecond): step 1's system-wide word of user cycles (system_info's
# counter 273, sysinfo's "user mode" line) read with sysinfo before and
# after each workload, the difference its figure:
#
#   4. single_speed as a whole (every operation, the plan's passes);
#   5. mlx4 building itself, as tools/check_brix_selfhost.sh runs it: mlx4
#      for brixOS compiles compiler/selfhost/main.mlx from the compiler's
#      sources (compiler/selfhost, std/src, std/bootstrap and a version
#      module), unpacked by our tar in brixOS; the compiler it makes must
#      be byte for byte the host's build of the same sources for brixOS;
#   6. `nebula --script`, which runs there (check_nebula.sh's script: a new
#      image, a stroke, undo and redo, the frame saved as a picture), with
#      the DejaVu fonts build.mlx puts in the image (said, not held, when
#      the host has none or other ones: the text is drawn with them);
#   7. single_speed operation by operation, as on the host (a run with
#      060000 passes less a run with none, over 60,000), but each figure
#      the user cycles of a pass with two decimals.
#
#   4 to 6 are held to 0.2% above the numbers recorded, 7 to the budget of
#   2 and half an instruction a pass more (the measure's own spread, below).
#
#   What makes a brixOS run the same run after run: the workload starts with
#   the boot, not when a line is typed (the image's init, impulse, runs
#   it as a oneshot service on the serial console: nothing waits for the
#   host); -icount's sleep=off moves the guest's clock to the next timer
#   when the processor idles, where it would move with the host's time;
#   -seed fixes the processor's random numbers, -rtc ... clock=vm the
#   date; -nodefaults leaves out QEMU's default network card and display,
#   whose events come in the host's time (with them, two runs differed by
#   up to 3,400 cycles in some segments). So every figure was the same in
#   the two runs of a record and in the checks after it, one of them run
#   beside check_brix_passes.sh's QEMU and the identity check's builds:
#   no count depends on the host's load.
#
#   What the figures are: instructions in user mode, and of each kernel
#   entry its instructions before the kernel's first clock read and after
#   its last (284 for a tick from user mode; step 1's decision), so a
#   change of the kernel's entry path moves them a little (record again on
#   a K step once (P) passes); a tick every 10 ms of guest time adds 284
#   cycles in 10^7 to a pass (one cycle a pass of 36,000 instructions).
#   Where ticks fall moves the segments around a program's start and end
#   (flux, sysinfo, the program's first and last calls) by a few system
#   calls and faults: two runs whose ticks fell differently differed by up
#   to 8,000 cycles in a segment, 0.14 a pass at 60,000 passes; hence the
#   half instruction.
#
#   tools/check_single_thread_speed.sh [--record] [--host | --brix] [compiler]
#
# --host or --brix runs one half (both by default). --record writes the
# expected file's lines of the halves run (the host's passes from the
# table below; brixOS run twice, and the two runs must agree in every
# figure). The host's single-step counts take about two minutes, a brixOS
# run one to three; no count depends on the load of the machine.
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"

record=0
halves="host brix"
compiler=
while [[ $# -gt 0 ]]; do
    case $1 in
        --record) record=1 ;;
        --host) halves=host ;;
        --brix) halves=brix ;;
        -*) echo "check_single_thread_speed.sh: unknown option $1" >&2; exit 2 ;;
        *) compiler=$1 ;;
    esac
    shift
done
compiler=${compiler:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
[[ "$compiler" == /* || "$compiler" != */* ]] || compiler=$repo_root/$compiler
expected=tools/single_thread_speed.expected

work=$(mktemp -d)
qemu_pid=
cleanup() {
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && tail -n 40 "$2" >&2; exit 1; }

# The commit a method's lines were recorded at.
recorded_at() { awk -v m="$1" '$1 == "commit" && $2 == m { print $3 }' "$expected"; }

# Writes the measured lines of method $1 (file $2) into the expected file,
# with the commit line "commit $1 HASH [$3]", and keeps the other methods'.
write_expected() {
    local method=$1 measured=$2 note=${3:-}
    {
        echo "# (S): tests/threads/single_speed.mlx operation by operation and the large"
        echo "# workloads, written by tools/check_single_thread_speed.sh --record."
        echo "# A line: method, what, passes, the count. \"steps\" and \"counter\": a Linux"
        echo "# host's instructions in user mode a pass (mlx-profile --count by single"
        echo "# steps or by the processor's counter). \"brix\": brixOS's user cycles under"
        echo "# QEMU -icount shift=0 at one processor (instructions in user mode, and"
        echo "# each kernel entry's before and after the kernel's clock reads), a pass"
        echo "# with two decimals, or a whole workload. \"commit METHOD HASH\": where."
        if [[ -f "$expected" ]]; then
            awk -v m="$method" '$1 != "#" && !($1 == "commit" && $2 == m) && $1 != m' "$expected"
        fi
        echo "commit $method $(git rev-parse --short=9 HEAD 2> /dev/null || echo unknown)$note"
        cat "$measured"
    } > "$work/expected"
    mv "$work/expected" "$expected"
}

# SMART-RUNTIME.md 8.1: the instructions a pass may take above the
# numbers recorded.
budget_for() {
    case $1 in
    large-*|lock|once) echo 2 ;;
    sql-mutex) echo 10 ;;
    *) echo 0 ;;
    esac
}

# The count line of `mlx-profile --count` (the program's output before it).
count_of() { awk '/^mlx-profile: [0-9]+ instructions in user mode/ { print $2 }' "$1"; }

host_half() {
    mkdir -p "$work/host"
    local w=$work/host
    "$compiler" --quiet tools/profile/main.mlx -o "$w/mlx-profile"
    "$compiler" --quiet tests/threads/known_count.mlx -o "$w/known_count"
    "$compiler" --quiet tests/threads/single_speed.mlx -o "$w/single_speed"

    # 1. The instrument.
    "$w/known_count" "$w/known" > "$w/known.txt"
    "$w/mlx-profile" --count "$w/known" > "$w/known.count" 2>&1 || fail "mlx-profile --count did not count the known program" "$w/known.count"
    local total first string child thread steps instructions method want
    total=$(count_of "$w/known.count")
    [[ -n "$total" ]] || fail "mlx-profile --count said no count" "$w/known.count"
    first=$(awk '/^first thread: / { print $3 }' "$w/known.txt")
    string=$(awk '/^first thread: / { sub(/^\(/, "", $8); print $8 }' "$w/known.txt")
    child=$(awk '/^child: / { print $2 }' "$w/known.txt")
    thread=$(awk '/^thread: / { print $2 }' "$w/known.txt")
    steps=$(awk '/^steps: / { print $2 }' "$w/known.txt")
    instructions=$(awk '/^instructions: / { print $2 }' "$w/known.txt")
    if grep -q 'by single steps' "$w/known.count"; then
        method=steps
        want="mlx-profile: $steps instructions in user mode, by single steps ($((first + string)) in the program's first thread, $((child + thread)) in the 2 threads and processes it started)"
        grep -qxF "$want" "$w/known.count" || fail "the known program is not counted right: expected \"$want\"" "$w/known.count"
        echo "ok   mlx-profile --count by single steps: the known program's $((first + string)) instructions in its first thread (a rep movsb of $string bytes $string of them), $child in its child, $thread in its thread"
    else
        method=counter
        # (A counter may see a few instructions about the exec: 0.1% at most.)
        awk -v got="$total" -v want="$instructions" 'BEGIN { d = got - want; if (d < 0) d = -d; exit !(d * 1000 <= want) }' \
            || fail "the processor's counter says $total instructions for the known program's $instructions" "$w/known.count"
        echo "ok   mlx-profile --count by the processor's counter: $total instructions for the known program's $instructions"
    fi

    # 2. single_speed, operation by operation.
    # The passes counted on this host (single_speed's own passes, the plan's,
    # are for a run as a whole: 2,000 a class is about 3 x 10^8 steps here).
    passes_for() {
        case $1 in
        small-16|small-32|small-48|small-64|small-96|small-128|small-192|small-256|small-384|small-512|small-768) echo 20 ;;
        small-1024|small-1536|small-2048|small-3072|small-4096) echo 5 ;;
        small-*) echo 2 ;;
        large-*) echo 20 ;;
        *) echo 200 ;;
        esac
    }
    # Instructions of a run of single_speed OPERATION PASSES (six digits). At
    # the addresses of every such run (--fixed-addresses): std.turns' begin
    # reads /proc/self/maps a character at a time (a digit a to f takes
    # more instructions than 0 to 9), so the turn's run moves with where the
    # kernel put the program's memory: 36,000 to 36,156 instructions in ten
    # runs of `turn 0` at random addresses, 36,228 in every run at the fixed
    # ones. No other run moves, and no pass.
    run_count() {
        local name=$1 passes=$2 out
        out="$w/run-$name-$passes"
        "$w/mlx-profile" --count --fixed-addresses "$w/single_speed" "$name" "$(printf '%06d' "$passes")" > "$out" 2>&1 || fail "single_speed $name $passes failed" "$out"
        count_of "$out"
    }

    "$w/single_speed" list > "$w/operations"
    : > "$w/measured"
    local started=$SECONDS name passes none with difference
    while read -r name _; do
        if [[ $record -eq 1 ]]; then
            passes=$(passes_for "$name")
        else
            passes=$(awk -v m="$method" -v n="$name" '$1 == m && $2 == n { print $3 }' "$expected")
            [[ -n "$passes" ]] || fail "$expected has no line \"$method $name\" (record with --record)"
        fi
        none=$(run_count "$name" 0)
        with=$(run_count "$name" "$passes")
        difference=$((with - none))
        if [[ $method == steps && $((difference % passes)) -ne 0 ]]; then
            fail "$name: $difference instructions in $passes passes, not the same in every pass"
        fi
        echo "$method $name $passes $(( (difference + passes / 2) / passes ))" >> "$w/measured"
    done < "$w/operations"
    echo "     counted $(wc -l < "$w/measured") operations in $((SECONDS - started)) s"

    # 3. The large workloads, where the host has a counter.
    local self recorded
    if [[ $method == counter ]]; then
        "$w/mlx-profile" --count "$compiler" --quiet compiler/selfhost/main.mlx -o "$w/mlx4-self" > "$w/self.count" 2>&1 || fail "mlx4 did not build itself" "$w/self.count"
        self=$(count_of "$w/self.count")
        if [[ $record -eq 1 ]]; then
            echo "counter mlx4-self-build 1 $self" >> "$w/measured"
            echo "ok   counted mlx4 building itself: $self instructions"
        else
            recorded=$(awk '$1 == "counter" && $2 == "mlx4-self-build" { print $4 }' "$expected")
            if [[ -z "$recorded" ]]; then
                echo "     mlx4 building itself: $self instructions (nothing recorded for this host's counter)"
            elif awk -v got="$self" -v want="$recorded" 'BEGIN { exit !(got * 1000 <= want * 1002) }'; then
                echo "ok   mlx4 building itself: $self instructions, within 0.2% of $recorded"
            else
                fail "mlx4 building itself: $self instructions, more than 0.2% above $recorded"
            fi
        fi
    else
        echo "     the large workloads are not counted on this host: it has no processor's counter (mlx-profile --count steps)"
    fi

    if [[ $record -eq 1 ]]; then
        write_expected "$method" "$w/measured"
        echo "ok   recorded $(wc -l < "$w/measured") lines of the \"$method\" method in $expected"
        return
    fi
    local status=0 count budget
    while read -r _ name passes count; do
        [[ $name == mlx4-self-build ]] && continue
        recorded=$(awk -v m="$method" -v n="$name" '$1 == m && $2 == n { print $4 }' "$expected")
        budget=$(budget_for "$name")
        if [[ $count -eq $recorded ]]; then
            printf 'same %-12s %8d instructions a pass\n' "$name" "$count"
        elif [[ $count -lt $recorded ]]; then
            printf 'less %-12s %8d instructions a pass, %d fewer than recorded\n' "$name" "$count" $((recorded - count))
        elif [[ $((count - recorded)) -le $budget ]]; then
            printf 'ok   %-12s %8d instructions a pass, %d more than recorded (the budget: %d)\n' "$name" "$count" $((count - recorded)) "$budget"
        else
            printf 'FAIL %-12s %8d instructions a pass, %d more than recorded (the budget: %d)\n' "$name" "$count" $((count - recorded)) "$budget"
            status=1
        fi
    done < "$w/measured"
    [[ $status -eq 0 ]] || fail "single_speed takes more instructions than the budget allows"
    echo "ok   single_speed on this host: every operation within the budget of the numbers of $(recorded_at "$method")"
}

# --- brixOS ---------------------------------------------------------------

# The passes of each operation of the brixOS half, and the spread a pass's
# figure may show beyond the budget (in instructions a pass).
BRIX_PASSES=60000
BRIX_SPREAD=0.5

# Builds the brixOS half's image into $work/brix/brix.img.
brix_build() {
    local w=$work/brix brix=--target=x86_64-brixos
    mkdir -p "$w/bin" "$w/tree/mlx-out"
    "$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$w/kernel"
    "$compiler" --quiet projects/brix/image/main.mlx -o "$w/brix-image"
    "$compiler" --quiet projects/tar/main.mlx -o "$w/tar-host"
    "$compiler" --quiet tests/threads/single_speed.mlx -o "$w/single_speed-host"
    local program
    for program in "impulse projects/init/brixos.mlx" "flux projects/shell/main.mlx" "sysinfo projects/brix/tools/sysinfo/main.mlx" \
        "tar projects/tar/main.mlx" "single_speed tests/threads/single_speed.mlx" "nebula projects/nebula/main.mlx"; do
        "$compiler" --quiet $brix ${program#* } -o "$w/${program%% *}"
    done
    for program in cat mkdir sha256sum; do
        "$compiler" --quiet $brix "projects/coreutils/$program/main.mlx" -o "$w/bin/$program"
    done
    # The compiler's sources as check_brix_selfhost.sh archives them, with a
    # version module of this script's: mlx4 embeds its version and commit,
    # so a figure does not move with the commit it is taken at. mlx4 for
    # brixOS is built from the same copy, and builds itself byte for byte.
    mkdir -p "$w/tree/compiler" "$w/tree/std"
    cp -R compiler/selfhost "$w/tree/compiler/"
    cp -R std/src std/bootstrap "$w/tree/std/"
    printf '%s\n' "// The toolchain's version, pinned by tools/check_single_thread_speed.sh:" \
        "// the same in every tree measured." \
        'pub const VERSION: []const u8 = "0.0.speed"' \
        'pub const COMMIT: []const u8 = ""' > "$w/tree/mlx-out/version.mlx"
    # (Our tar keeps the members in name order and their times: one time
    # for all, so that the archive, the image and the run before the
    # workloads are the same from one build to the next.)
    find "$w/tree" -exec touch -h -d '2026-01-01 00:00:00 UTC' {} +
    (cd "$w/tree" && "$compiler" --quiet $brix compiler/selfhost/main.mlx -o "$w/mlx4" && "$w/tar-host" -czf "$w/mlx.tar.gz" compiler/selfhost std/src std/bootstrap mlx-out/version.mlx)
    # check_nebula.sh's script, its picture in the tmpfs.
    printf '%s\n' "size 1000 700" "new 800 600 FFFFFF" "expect 400 300 FFFFFFFF" "color 2040C0" "drag 300 380 700 380 24" \
        "expect 400 300 FF2040C0" "key Ctrl+Z" "expect 400 300 FFFFFFFF" "expect-note Undone" "key Ctrl+Shift+Z" \
        "expect 400 300 FF2040C0" "shot /temporary/nebula.png" > "$w/nebula.script"
    # The fonts where build.mlx finds them.
    fonts=()
    fonts_id=none
    local name dir found
    for name in DejaVuSans.ttf DejaVuSansMono.ttf; do
        found=
        for dir in /usr/share/fonts/truetype/dejavu /usr/share/fonts/TTF /usr/share/fonts/dejavu /usr/share/fonts/dejavu-sans-fonts /usr/share/fonts/dejavu-sans-mono-fonts /usr/local/share/fonts; do
            if [[ -f "$dir/$name" ]]; then found=$dir/$name; break; fi
        done
        [[ -n "$found" ]] && fonts+=("fonts/$name=$found")
    done
    if [[ ${#fonts[@]} -eq 2 ]]; then
        fonts_id=$(cat "${fonts[@]#*=}" | sha256sum | cut -c1-12)
    fi
    # The workload: sysinfo before and after each, its outputs in the tmpfs
    # and printed when everything has run.
    "$w/single_speed-host" list > "$w/operations"
    {
        echo 'cd /temporary'
        echo 'tar -xzf /system/sources/mlx.tar.gz; t=$?'
        echo 'mkdir r'
        echo 'sysinfo > r/w0'
        echo '/system/programs/single_speed > r/whole 2>&1; a=$?'
        echo 'sysinfo > r/w1'
        echo 'mlx4 --quiet -o mlx4-2 compiler/selfhost/main.mlx; b=$?'
        echo 'sysinfo > r/w2'
        echo 'nebula --script /system/sources/nebula.script > r/nebula 2>&1; c=$?'
        echo 'sysinfo > r/w3'
        local k=0 operation n
        while read -r operation _; do
            k=$((k + 1))
            n=$(printf '%02d' "$k")
            echo "sysinfo > r/a$n"
            echo "/system/programs/single_speed $operation 000000 > r/o 2>&1 || echo \"@@ failed $operation\""
            echo "sysinfo > r/b$n"
            echo "/system/programs/single_speed $operation $(printf '%06d' "$BRIX_PASSES") > r/o 2>&1 || echo \"@@ failed $operation\""
            echo "sysinfo > r/c$n"
        done < "$w/operations"
        echo 'echo "@@ statuses $t $a $b $c"'
        echo 'echo "@@ built $(sha256sum mlx4-2) $(sha256sum /system/programs/mlx4)"'
        echo 'for f in r/w0 r/w1 r/w2 r/w3 r/a* r/b* r/c*; do echo "@@ $f"; cat $f; done'
        echo 'echo "@@ nebula"; cat r/nebula'
        echo 'echo @@ speed done'
    } > "$w/speed"
    printf '%s\n' "description = tools/check_single_thread_speed.sh's workload" "type = oneshot" \
        "exec = flux /system/programs/speed" "stdio = /devices/console" > "$w/speed.service"
    "$w/brix-image" "$w/kernel" "$w/brix.img" "impulse=$w/impulse" "flux=$w/flux" "sysinfo=$w/sysinfo" "tar=$w/tar" \
        "mlx4=$w/mlx4" "single_speed=$w/single_speed" "nebula=$w/nebula" "speed=$w/speed" \
        "settings/init/services/speed.service=$w/speed.service" "sources/mlx.tar.gz=$w/mlx.tar.gz" \
        "sources/nebula.script=$w/nebula.script" "${fonts[@]}" "$w/bin/"
}

# One brixOS run: the figures into $1, a line each ("what passes value").
brix_run() {
    local into=$1 w=$work/brix
    : > "$w/serial.txt"
    qemu-system-x86_64 -accel tcg,thread=single -icount shift=0,sleep=off -smp 1 -m 1G -cpu max \
        -nodefaults -vga none -display none -monitor none -no-reboot -seed 1 -rtc base=2026-01-01T00:00:00,clock=vm \
        -serial "file:$w/serial.txt" -kernel "$w/brix.img" < /dev/null > "$w/qemu.txt" 2>&1 &
    qemu_pid=$!
    local tries=0
    until sed 's/\x1b\[K//g' "$w/serial.txt" | tr '\r' '\n' | to_end grep -q '^@@ speed done$'; do
        (( tries++ < 18000 )) || fail "brixOS: no end of the workload in 30 minutes" "$w/serial.txt"
        kill -0 "$qemu_pid" 2> /dev/null || fail "brixOS: QEMU ended" "$w/qemu.txt"
        sleep 0.1
    done
    kill "$qemu_pid" 2> /dev/null || true
    wait "$qemu_pid" 2> /dev/null || true
    qemu_pid=
    sed 's/\x1b\[K//g' "$w/serial.txt" | tr '\r' '\n' > "$w/run.txt"
    local statuses built
    statuses=$(sed -n 's/^@@ statuses //p' "$w/run.txt")
    [[ "$statuses" == "0 0 0 0" ]] || fail "brixOS: tar, single_speed, mlx4 or nebula failed (their statuses: $statuses)" "$w/run.txt"
    ! grep -q '^@@ failed ' "$w/run.txt" || fail "brixOS: $(grep '^@@ failed ' "$w/run.txt" | to_end head -n 1 | cut -c4-)" "$w/run.txt"
    built=$(sed -n 's/^@@ built //p' "$w/run.txt")
    [[ "$built" =~ ^([0-9a-f]{64})\ +mlx4-2\ ([0-9a-f]{64})\ +/system/programs/mlx4$ && "${BASH_REMATCH[1]}" == "${BASH_REMATCH[2]}" ]] \
        || fail "brixOS: the compiler mlx4 built of itself is not the host's build ($built)" "$w/run.txt"
    awk -v passes="$BRIX_PASSES" -v operations="$w/operations" '
        /^@@ r\// { f = substr($2, 3); next }
        /^@@ / { f = ""; next }
        f != "" && /^user mode: / { u[f] = $3 }
        END {
            print "single-speed 1", u["w1"] - u["w0"]
            print "mlx4-self-build 1", u["w2"] - u["w1"]
            print "nebula-script 1", u["w3"] - u["w2"]
            k = 0
            while ((getline line < operations) > 0) {
                split(line, field, " ")
                k++
                n = sprintf("%02d", k)
                if (!(("a" n) in u) || !(("c" n) in u)) { print "missing", n; continue }
                printf "%s %d %.2f\n", field[1], passes, ((u["c" n] - u["b" n]) - (u["b" n] - u["a" n])) / passes
            }
        }' "$w/run.txt" > "$into"
    ! grep -q '^missing' "$into" || fail "brixOS: a sysinfo output is missing" "$w/run.txt"
}

brix_half() {
    if ! command -v qemu-system-x86_64 > /dev/null; then
        echo "skip brixOS: no qemu-system-x86_64"
        return
    fi
    brix_build
    local w=$work/brix qemu
    qemu=$(qemu-system-x86_64 --version | to_end head -n 1 | sed 's/^QEMU emulator version \([^ ]*\).*/\1/')
    echo "ok   brixOS: the kernel, impulse, flux, sysinfo, tar, mlx4, single_speed and nebula for brixOS, the compiler's sources and a boot image build (QEMU $qemu; fonts $fonts_id)"
    local runs=1 k started
    [[ $record -eq 1 ]] && runs=2
    for (( k = 1; k <= runs; k++ )); do
        started=$SECONDS
        brix_run "$w/figures.$k"
        echo "ok   brixOS run $k ($((SECONDS - started)) s): $(head -n 3 "$w/figures.$k" | awk '{ printf "%s%s %s", (NR > 1 ? ", " : ""), $1, $3 }') user cycles; mlx4's own build is the host's"
    done
    if [[ $record -eq 1 ]]; then
        cmp -s "$w/figures.1" "$w/figures.2" || { diff "$w/figures.1" "$w/figures.2" >&2 || true; fail "brixOS: two runs counted differently (a count that moves from run to run: a finding)"; }
        echo "ok   brixOS: the two runs counted the same, figure for figure"
        sed 's/^/brix /' "$w/figures.1" | awk -v fonts="$fonts_id" '$2 == "nebula-script" { $0 = $0 " fonts=" fonts } { print }' > "$w/measured"
        write_expected brix "$w/measured" " qemu-$qemu"
        echo "ok   recorded $(wc -l < "$w/measured") lines of the \"brix\" method in $expected"
        return
    fi
    local status=0 name passes value line recorded budget verdict note
    while read -r name passes value; do
        line=$(awk -v n="$name" '$1 == "brix" && $2 == n' "$expected")
        [[ -n "$line" ]] || fail "$expected has no line \"brix $name\" (record with --record)"
        read -r _ _ _ recorded note <<< "$line"
        if [[ $passes -eq 1 ]]; then
            if [[ $name == nebula-script && "$note" != "fonts=$fonts_id" ]]; then
                echo "said $(printf '%-15s' "$name") $value user cycles (recorded $recorded with $note, here fonts=$fonts_id: not held)"
                continue
            fi
            verdict=$(awk -v v="$value" -v r="$recorded" 'BEGIN { if (v == r) print "same"; else if (v < r) print "less"; else if (v * 1000 <= r * 1002) print "ok"; else print "FAIL" }')
            printf '%s %-15s %12d user cycles, recorded %d (%+.4f%%; the bound: 0.2%% more)\n' "$verdict" "$name" "$value" "$recorded" "$(awk -v v="$value" -v r="$recorded" 'BEGIN { print (v - r) * 100 / r }')"
        else
            budget=$(budget_for "$name")
            verdict=$(awk -v v="$value" -v r="$recorded" -v b="$budget" -v s="$BRIX_SPREAD" 'BEGIN { d = v - r; if (d > b + s) print "FAIL"; else if (d < -s) print "less"; else if (d <= s) print "same"; else print "ok" }')
            printf '%s %-15s %10.2f user cycles a pass, recorded %.2f (%+.2f; the budget: %d, and %s for the measure)\n' "$verdict" "$name" "$value" "$recorded" "$(awk -v v="$value" -v r="$recorded" 'BEGIN { print v - r }')" "$budget" "$BRIX_SPREAD"
        fi
        [[ $verdict == FAIL ]] && status=1
    done < "$w/figures.1"
    [[ $status -eq 0 ]] || fail "brixOS: a workload or an operation of single_speed takes more than the bound allows"
    echo "ok   brixOS: the workloads within 0.2% and every operation of single_speed within the budget of the numbers of $(recorded_at brix)"
}

for half in $halves; do
    "${half}_half"
done
