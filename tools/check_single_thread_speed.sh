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
#      budget: an allocation and its free in a small class, the heap's
#      carve and slab path (carve-32768: blocks no free list holds), a
#      turn, a descriptor call (file), a clock read of std.time and the
#      loop itself no instruction more; a large block, a lock or once
#      pass, a waiting system call and the tiny pages' block at most two
#      more; sql's mutex at most ten more (the identity lookup). Fewer is
#      said, and passes;
#   3. the large workload (mlx4 building a compiler of fixed sources, as
#      the brixOS half's 5) only where the host has a processor's counter:
#      by single steps it takes days (4.4 x 10^9 instructions at about
#      45 us a step).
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
#   5. mlx4 building a compiler, as tools/check_brix_selfhost.sh runs it:
#      mlx4 for brixOS (built from this tree) compiles compiler/selfhost/
#      main.mlx from a fixed input, the compiler's sources (compiler/
#      selfhost, std/src, std/bootstrap and a version module) of the
#      commit the "brix" lines were recorded at (git archive), unpacked by
#      our tar in brixOS; what it makes must be byte for byte the host's
#      build of the same sources for brixOS. The input is fixed so that
#      the figure moves with the compiler that runs and nothing else: a
#      build of this tree's own sources grows with them (300 lines of
#      unused functions in std/bootstrap/mem.mlx, which change no program,
#      made it 0.31% more). That build is made too, after the counted ones,
#      and must be the host's build of this tree byte for byte (not
#      counted);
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
#   Neither large workload reaches std.heap much: mlx4 allocates from its
#   own arena, and nebula --script takes about 1,400 blocks of it in all
#   (6 instructions more on every heap allocation moved its figure by
#   8,312 cycles, 0.0002%); the heap's paths are held by single_speed's
#   operations, its carve and slab path by carve-32768.
#
#   The brix lines name the QEMU they were recorded under (-cpu max is
#   that QEMU's processor, and the kernel takes its paths by what CPUID
#   says): a check under another one says so, on each figure that fails
#   too, and still holds the figures.
#
# Both halves run (by default) whatever the first found: the script exits 1
# at the end when either failed.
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
#   its last (step 1's decision): 175 for a tick from user mode, measured
#   at 7754c0bdb's kernel with a probe of 2,000 calls and a loop alone,
#   where they were 284 before brix_trap read the clock first (a system
#   call 109 fewer likewise: a pass of `file`, three calls, 327 fewer, of
#   `large-65536`, two, 218); since step 5's clock reads by @cycles
#   (9cfc207a9) 153 for a tick, 164 for a system call and 152 for a
#   fault, 22 fewer each (a probe at eb4d74d7a's kernel and at
#   00960717d's that reads the counters itself around 1,000 and 10,000
#   calls of umask, 18 user instructions a call, under this half's QEMU:
#   a sample with a tick more counts 153 more, 175 at 00960717d, one
#   with a fault more 152, 174 there, and 9,000 calls more 9,000 x 182,
#   9,000 x 204 there). So a change of the kernel's entry
#   path moves them (record again on a K step once (P) passes); a tick
#   every 10 ms of guest time adds 153 cycles in 10^7 to a pass (one
#   cycle a pass of 65,000 instructions). Where ticks fall moves the
#   segments around a program's start and end (flux, sysinfo, the
#   program's first and last calls) by a few system calls and faults:
#   two runs whose ticks fell differently differed by up to 8,000 cycles
#   in a segment, 0.14 a pass at 60,000 passes (measured before step 1's
#   counters); hence the half instruction.
#
#   tools/check_single_thread_speed.sh [--record] [--host | --brix] [compiler]
#
# --host or --brix runs one half (both by default). --record writes the
# expected file's lines of the halves run (the host's passes from the
# table below; brixOS run twice, and the two runs must agree in every
# figure). The host's single-step counts take four to five minutes (the
# 34 operations: 248 s and 274 s beside a (P) run), a brixOS run about
# two (112 s) after its builds; no count depends on the load of the
# machine.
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

# The halves whose figures failed (each half says why and returns; the
# script exits 1 at the end).
failed=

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
        echo "# with two decimals, or a whole workload. \"commit METHOD HASH\": the commit"
        echo "# a method's lines were recorded at (and the tree's changes on it, the"
        echo "# commit that brought them); for brix and counter also the fixed input"
        echo "# mlx4-build compiles, HASH's compiler sources."
        if [[ -f "$expected" ]]; then
            awk -v m="$method" '$1 != "#" && !($1 == "commit" && $2 == m) && $1 != m' "$expected"
        fi
        # (After the fields others read, as (P)'s record says it: the
        # figures of a tree with tracked changes are not HEAD's alone.
        # The records themselves are not what is measured: the host
        # half's, written just before the brixOS half, and (P)'s.)
        local changes=
        git diff --quiet HEAD -- compiler projects std tests tools ':!tools/single_thread_speed.expected' ':!tools/brix_passes.expected' 2> /dev/null || changes=' and the changes on it'
        echo "commit $method $(git rev-parse --short=9 HEAD 2> /dev/null || echo unknown)$note$changes"
        cat "$measured"
    } > "$work/expected"
    mv "$work/expected" "$expected"
}

# SMART-RUNTIME.md 8.1: the instructions a pass may take above the
# numbers recorded (a waiting system call: the hook in the seam's wait
# wrappers, a load and a branch; the tiny pages: their keep rule's load
# and branch when a page empties). None for the small classes, the carve
# and slab path, a turn, file, clock and loop.
budget_for() {
    case $1 in
    large-*|lock|once|wait|tiny-keep|tiny-release) echo 2 ;;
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
        large-*|tiny-*|carve-*) echo 20 ;;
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

    # 3. The large workloads, where the host has a counter: the compiler
    # building the fixed input, the compiler's sources of the commit the
    # method's lines were recorded at (as the brixOS half; not run on a
    # host without a counter, and so not on the machine this was written
    # on).
    local self= recorded input_commit
    if [[ $method == counter ]]; then
        if [[ $record -eq 1 ]]; then input_commit=$(git rev-parse --short=9 HEAD); else input_commit=$(recorded_at counter); fi
        pinned_sources "$w/input" "$input_commit"
        (cd "$w/input" && "$w/mlx-profile" --count "$compiler" --quiet compiler/selfhost/main.mlx -o "$w/mlx4-input") > "$w/self.count" 2>&1 || fail "mlx4 did not build $input_commit's compiler" "$w/self.count"
        self=$(count_of "$w/self.count")
        if [[ $record -eq 1 ]]; then
            echo "counter mlx4-build 1 $self" >> "$w/measured"
            echo "ok   counted mlx4 building $input_commit's compiler: $self instructions"
        else
            recorded=$(awk '$1 == "counter" && $2 == "mlx4-build" { print $4 }' "$expected")
            if [[ -z "$recorded" ]]; then
                echo "     mlx4 building $input_commit's compiler: $self instructions (nothing recorded for this host's counter)"
            elif awk -v got="$self" -v want="$recorded" 'BEGIN { exit !(got * 1000 <= want * 1002) }'; then
                echo "ok   mlx4 building $input_commit's compiler: $self instructions, within 0.2% of $recorded"
            else
                echo "FAIL mlx4 building $input_commit's compiler: $self instructions, more than 0.2% above $recorded"
                self=failed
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
        [[ $name == mlx4-build ]] && continue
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
    [[ $self != failed ]] || status=1
    if [[ $status -ne 0 ]]; then
        echo "FAIL single_speed on this host takes more instructions than the budget allows"
        failed="$failed host"
        return
    fi
    echo "ok   single_speed on this host: every operation within the budget of the numbers of $(recorded_at "$method")"
}

# --- brixOS ---------------------------------------------------------------

# The passes of each operation of the brixOS half, and the spread a pass's
# figure may show beyond the budget (in instructions a pass).
BRIX_PASSES=60000
BRIX_SPREAD=0.5

# The compiler's sources (compiler/selfhost, std/src, std/bootstrap) into the
# directory $1, with a version module of this script's (mlx4 embeds its
# version and commit, so that a figure does not move with the commit it is
# taken at) and one time on every file (our tar keeps the members in name
# order and their times: so the archive, the image and the run before the
# workloads are the same from one build to the next): from this tree, or
# with $2 from that commit (git archive).
pinned_sources() {
    local into=$1 commit=${2:-}
    mkdir -p "$into/compiler" "$into/std" "$into/mlx-out"
    if [[ -n "$commit" ]]; then
        git archive --format=tar "$commit" -- compiler/selfhost std/src std/bootstrap | tar -C "$into" -xf -
    else
        cp -R compiler/selfhost "$into/compiler/"
        cp -R std/src std/bootstrap "$into/std/"
    fi
    printf '%s\n' "// The toolchain's version, pinned by tools/check_single_thread_speed.sh:" \
        "// the same in every tree measured." \
        'pub const VERSION: []const u8 = "0.0.speed"' \
        'pub const COMMIT: []const u8 = ""' > "$into/mlx-out/version.mlx"
    find "$into" -exec touch -h -d '2026-01-01 00:00:00 UTC' {} +
}

# Builds the brixOS half's image into $work/brix/brix.img, with the fixed
# input of the commit $1 (the compiler mlx4 for brixOS compiles in the
# counted build).
brix_build() {
    local input_commit=$1 w=$work/brix brix=--target=x86_64-brixos
    mkdir -p "$w/bin"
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
    # The compiler's sources as check_brix_selfhost.sh archives them: this
    # tree's (mlx4 for brixOS is built from them, and builds itself byte
    # for byte, not counted), and the fixed input's (the counted build,
    # whose result must be the host's build of it for brixOS).
    pinned_sources "$w/tree"
    pinned_sources "$w/input" "$input_commit"
    (cd "$w/tree" && "$compiler" --quiet $brix compiler/selfhost/main.mlx -o "$w/mlx4" && "$w/tar-host" -czf "$w/mlx.tar.gz" compiler/selfhost std/src std/bootstrap mlx-out/version.mlx)
    (cd "$w/input" && "$compiler" --quiet $brix compiler/selfhost/main.mlx -o "$w/mlx4-input" && "$w/tar-host" -czf "$w/input.tar.gz" compiler/selfhost std/src std/bootstrap mlx-out/version.mlx)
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
        echo 'mkdir /temporary/input'
        echo 'cd /temporary/input'
        echo 'tar -xzf /system/sources/input.tar.gz; t=$?'
        echo 'cd /temporary'
        echo 'mkdir r'
        echo 'sysinfo > r/w0'
        echo '/system/programs/single_speed > r/whole 2>&1; a=$?'
        echo 'sysinfo > r/w1'
        echo 'cd /temporary/input'
        echo 'mlx4 --quiet -o /temporary/mlx4-input compiler/selfhost/main.mlx; b=$?'
        echo 'cd /temporary'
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
        # This tree's mlx4 builds itself (not counted).
        echo 'mkdir /temporary/tree'
        echo 'cd /temporary/tree'
        echo 'tar -xzf /system/sources/mlx.tar.gz; u=$?'
        echo 'mlx4 --quiet -o /temporary/mlx4-2 compiler/selfhost/main.mlx; d=$?'
        echo 'cd /temporary'
        echo 'echo "@@ statuses $t $a $b $c $u $d"'
        echo 'echo "@@ built $(sha256sum mlx4-input) $(sha256sum /system/sources/mlx4-input)"'
        echo 'echo "@@ itself $(sha256sum mlx4-2) $(sha256sum /system/programs/mlx4)"'
        echo 'for f in r/w0 r/w1 r/w2 r/w3 r/a* r/b* r/c*; do echo "@@ $f"; cat $f; done'
        echo 'echo "@@ nebula"; cat r/nebula'
        echo 'echo @@ speed done'
    } > "$w/speed"
    printf '%s\n' "description = tools/check_single_thread_speed.sh's workload" "type = oneshot" \
        "exec = flux /system/programs/speed" "stdio = /devices/console" > "$w/speed.service"
    "$w/brix-image" "$w/kernel" "$w/brix.img" "impulse=$w/impulse" "flux=$w/flux" "sysinfo=$w/sysinfo" "tar=$w/tar" \
        "mlx4=$w/mlx4" "single_speed=$w/single_speed" "nebula=$w/nebula" "speed=$w/speed" \
        "settings/init/services/speed.service=$w/speed.service" "sources/mlx.tar.gz=$w/mlx.tar.gz" \
        "sources/input.tar.gz=$w/input.tar.gz" "sources/mlx4-input=$w/mlx4-input" \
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
    [[ "$statuses" == "0 0 0 0 0 0" ]] || fail "brixOS: tar, single_speed, mlx4 (the input's build, its own), or nebula failed (their statuses: $statuses)" "$w/run.txt"
    ! grep -q '^@@ failed ' "$w/run.txt" || fail "brixOS: $(grep '^@@ failed ' "$w/run.txt" | to_end head -n 1 | cut -c4-)" "$w/run.txt"
    built=$(sed -n 's/^@@ built //p' "$w/run.txt")
    [[ "$built" =~ ^([0-9a-f]{64})\ +mlx4-input\ ([0-9a-f]{64})\ +/system/sources/mlx4-input$ && "${BASH_REMATCH[1]}" == "${BASH_REMATCH[2]}" ]] \
        || fail "brixOS: the compiler mlx4 built of the fixed input is not the host's build of it ($built)" "$w/run.txt"
    built=$(sed -n 's/^@@ itself //p' "$w/run.txt")
    [[ "$built" =~ ^([0-9a-f]{64})\ +mlx4-2\ ([0-9a-f]{64})\ +/system/programs/mlx4$ && "${BASH_REMATCH[1]}" == "${BASH_REMATCH[2]}" ]] \
        || fail "brixOS: the compiler mlx4 built of itself is not the host's build ($built)" "$w/run.txt"
    awk -v passes="$BRIX_PASSES" -v operations="$w/operations" '
        /^@@ r\// { f = substr($2, 3); next }
        /^@@ / { f = ""; next }
        f != "" && /^user mode: / { u[f] = $3 }
        # (A difference below 0: the counter went round, modulo 2^64.
        # From the boot of a run under QEMU it comes nowhere near.)
        function d(after, before) { if (u[after] - u[before] < 0) print "wrapped", after; return u[after] - u[before] }
        END {
            print "single-speed 1", d("w1", "w0")
            print "mlx4-build 1", d("w2", "w1")
            print "nebula-script 1", d("w3", "w2")
            k = 0
            while ((getline line < operations) > 0) {
                split(line, field, " ")
                k++
                n = sprintf("%02d", k)
                if (!(("a" n) in u) || !(("c" n) in u)) { print "missing", n; continue }
                printf "%s %d %.2f\n", field[1], passes, (d("c" n, "b" n) - d("b" n, "a" n)) / passes
            }
        }' "$w/run.txt" > "$into"
    ! grep -q '^missing' "$into" || fail "brixOS: a sysinfo output is missing" "$w/run.txt"
    ! grep -q '^wrapped' "$into" || fail "brixOS: the user cycles went round between two readings ($(grep '^wrapped' "$into" | tr '\n' ' ')): a difference modulo 2^64 is not taken here" "$w/run.txt"
}

brix_half() {
    if ! command -v qemu-system-x86_64 > /dev/null; then
        echo "skip brixOS: no qemu-system-x86_64"
        return
    fi
    # The fixed input: the sources of the commit the lines were recorded at
    # (with --record, HEAD's: the commit the new lines name).
    local input_commit
    if [[ $record -eq 1 ]]; then
        input_commit=$(git rev-parse --short=9 HEAD)
    else
        input_commit=$(recorded_at brix)
        [[ -n "$input_commit" ]] || fail "$expected has no \"commit brix\" line (record with --record)"
    fi
    git rev-parse -q --verify "$input_commit^{commit}" > /dev/null || fail "brixOS: the fixed input's commit $input_commit is not in this repository"
    brix_build "$input_commit"
    local w=$work/brix qemu recorded_qemu qemu_note=
    qemu=$(qemu-system-x86_64 --version | to_end head -n 1 | sed 's/^QEMU emulator version \([^ ]*\).*/\1/')
    if [[ $record -eq 0 ]]; then
        recorded_qemu=$(awk '$1 == "commit" && $2 == "brix" { sub(/^qemu-/, "", $4); print $4 }' "$expected")
        if [[ "$recorded_qemu" != "$qemu" ]]; then
            qemu_note=" (recorded under QEMU ${recorded_qemu:-none named}, run under $qemu: -cpu max is another processor there, which may be why)"
            echo "note the brix lines were recorded under QEMU ${recorded_qemu:-(none named)} and this is $qemu (-cpu max): a figure may move with it"
        fi
    fi
    echo "ok   brixOS: the kernel, impulse, flux, sysinfo, tar, mlx4, single_speed and nebula for brixOS, this tree's and $input_commit's compiler sources and a boot image build (QEMU $qemu; fonts $fonts_id)"
    local runs=1 k started
    [[ $record -eq 1 ]] && runs=2
    for (( k = 1; k <= runs; k++ )); do
        started=$SECONDS
        brix_run "$w/figures.$k"
        echo "ok   brixOS run $k ($((SECONDS - started)) s): $(head -n 3 "$w/figures.$k" | awk '{ printf "%s%s %s", (NR > 1 ? ", " : ""), $1, $3 }') user cycles; mlx4's builds of $input_commit and of itself are the host's"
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
            printf '%s %-15s %12d user cycles, recorded %d (%+.4f%%; the bound: 0.2%% more)%s\n' "$verdict" "$name" "$value" "$recorded" "$(awk -v v="$value" -v r="$recorded" 'BEGIN { print (v - r) * 100 / r }')" "$([[ $verdict == FAIL ]] && echo "$qemu_note")"
        else
            budget=$(budget_for "$name")
            verdict=$(awk -v v="$value" -v r="$recorded" -v b="$budget" -v s="$BRIX_SPREAD" 'BEGIN { d = v - r; if (d > b + s) print "FAIL"; else if (d < -s) print "less"; else if (d <= s) print "same"; else print "ok" }')
            printf '%s %-15s %10.2f user cycles a pass, recorded %.2f (%+.2f; the budget: %d, and %s for the measure)%s\n' "$verdict" "$name" "$value" "$recorded" "$(awk -v v="$value" -v r="$recorded" 'BEGIN { print v - r }')" "$budget" "$BRIX_SPREAD" "$([[ $verdict == FAIL ]] && echo "$qemu_note")"
        fi
        [[ $verdict == FAIL ]] && status=1
    done < "$w/figures.1"
    if [[ $status -ne 0 ]]; then
        echo "FAIL brixOS: a workload or an operation of single_speed takes more than the bound allows"
        failed="$failed brix"
        return
    fi
    echo "ok   brixOS: the workloads within 0.2% and every operation of single_speed within the budget of the numbers of $(recorded_at brix)"
}

for half in $halves; do
    "${half}_half"
done
if [[ -n "$failed" ]]; then
    if [[ $failed == " host brix" ]]; then
        echo "FAIL (S): the figures of the host and brix halves failed (above)"
    else
        echo "FAIL (S): the figures of the$failed half failed (above)"
    fi
    exit 1
fi
