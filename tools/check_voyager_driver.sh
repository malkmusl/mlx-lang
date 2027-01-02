#!/usr/bin/env bash
# HOW TO RUN VOYAGER'S ENGINE THROUGH OUR OWN VULKAN DRIVER ON THIS MACHINE.
#
# A finished webcore-dump (WebKit with ANGLE, the same port and compositor as
# Voyager) runs with a test build of libmlxvulkan.so.1 in the library's
# place, whose driver is ours for the RX 580 (projects/brix/vulkan) over a
# card of the host (card_host.mlx: it holds every stream to the kernel's
# rules and to the registers the card takes, and interprets the compiled
# shaders). No WebKit build is needed for a change of the driver: seconds.
#
#   ./mlx build vulkan-host-card                   the test library:
#                                                  mlx-out/lib/host-card/libmlxvulkan.so.1
#   tools/check_voyager_driver.sh --run host PAGE.html [ENV=VALUE]... [-- webcore-dump's arguments]
#                                                  one page, its log, its picture's path
#        host        our driver over the host's card
#        compute     a card without a graphics ring (what is said, the CPU)
#        lavapipe    the system's driver, as the library that ships has it
#        borrowed    lavapipe offered as if it were our own driver
#     ENV=VALUE of use:
#        MLX_VULKAN_CARD_SAY=1      a line for every submit
#        MLX_VULKAN_TRACE=1         every Vulkan command, every error
#        MLX_VULKAN_CARD_LOSE=N     the N-th submit is lost, as a hang loses it
#        MLX_VULKAN_CARD_REFUSE=N:M M submits from the N-th are refused (host)
#        MLX_VULKAN_CARD_NO_MEMORY=N:M
#                                   M askings for memory from the N-th find
#                                   none (host)
#        MLX_VULKAN_CARD_SLOW=N     a submit's fence signals N microseconds
#                                   after the one before (host)
#        MLX_VULKAN_CARD_ANYWAY=1   the driver although it lacks commands
#        MLX_VULKAN_CARD_GO_ON=1    a command it lacks answers VK_SUCCESS
#        MLX_WEBGL=1                WebGL on our own driver (what it has of it)
#        MLX_COMPOSITOR_TRIAL=0|1   the port's trial of the GPU left out, or
#                                   done for every driver
#   tools/check_voyager_driver.sh --trial host [ENV=VALUE]... [-- ROUNDS es2|es3 nostencil]
#                                                  only the port's trial of a GPU
#                                                  (MlxGPUTrial.h: a picture of every
#                                                  thing the compositor draws with),
#                                                  under a second once built: what
#                                                  ANGLE stops at next, with ANGLE's
#                                                  own file and line
#   tools/check_voyager_driver.sh [--webkit TREE] [--size WxH] [--lose "N..."] [--refuse "N:M..."] [--no-memory "N:M..."] [--keep DIR] [PAGE...]
#                                                  the check (below)
#     --webkit TREE: a checkout with a finished WebKit build
#     (mlx-out/webkit), this one by default; only read. WEBCORE_DUMP=PROGRAM:
#     another program of that tree, which loads TREE's libraries.
#
# THE CHECK
#   1. the library from C: compiler/libc/vulkan/tests/own.c (the functions
#      given out, commands the driver lacks, four threads at once);
#   2. ANGLE's memory out of blocks (projects/webkit/tests/vulkan/
#      allocations.cpp: the port's vk_mem_alloc over a driver that counts);
#   3. every page (projects/webkit/tests/paint by default) composed by our
#      driver, against the same page through lavapipe: no more pixels than
#      pages.txt allows the page further apart than its tolerance (none by
#      more than 2 for a page it does not name). A page of which our driver
#      was given up is said with the reason and counts as failed, although
#      the CPU painted it; and seven of them with their tiles painted by
#      the card too (MLX_PAINTING=gpu, Ganesh on ES 2.0: a trial), against
#      the picture of the processor's tiles;
#   4. a page composed on the CPU because the card has no graphics ring:
#      the reason in the log, the picture of MLX_COMPOSITING=cpu;
#   5. the device lost at each of --lose's submits (over lavapipe, offered
#      as our own): the line, the program's good end, the picture of
#      MLX_COMPOSITING=cpu or, the submit not reached, lavapipe's. On
#      composited.html, which has layers of every kind;
#   6. on our driver over the host's card, the same page with submits
#      refused at each of --refuse's places and with no memory at each of
#      --no-memory's: the program's good end and the picture our driver
#      draws without a fault (the page begun anew on the card, or the fault
#      one the driver's own memory blocks take), or the CPU's where the log
#      says that the page went there (refused again, or in the trial);
#   7. Voyager's window (TREE's voyager, when it is built) on the test host
#      (tools/wayland-test-host), which keeps the shown buffer until the
#      next frame, as our compositor does on the card: every square of
#      projects/voyager/tests/steps.html is seen, the frames copied into
#      the window's two buffers by our driver, on a card that takes its
#      time (so that two frames go to it in one submit), fetched ahead of
#      the window's draw and waited for by it; and with a submit lost
#      while frames are fetched. And a page that a wheel turns while the
#      card is lost, and that rests when it is tried again ten seconds
#      later: its layers are made anew each time, and it is where the wheel
#      left it, every step counted (lavapipe, offered as our own).
# What it does not show: the real card. The host's card is a model of it.
#
# The program names its libraries by absolute paths; the test library takes
# the place of libmlxvulkan.so.1 in a mount namespace of the one run
# (unshare: as root, or where users may make namespaces).
set -uo pipefail
# (No ad lists fetched from their server: tools/check_voyager_filters.sh.)
export VOYAGER_BLOCK_ADS=0 VOYAGER_BLOCK_TRACKERS=0
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }
fail() { echo "FAIL $1" >&2; exit 1; }

webkit=$repo_root
size=320x240
lose="0 1 2 3 4 5 6 7 8 10 12"
refuse="1:1 3:1 5:1 6:1 7:1 7:2 7:5 400:1"
no_memory="1:1 3:1 5:1 8:1 9:1 5:4 9:3 400:1"
keep=""
run=""
trial=""
pages=()
settings=()
arguments=()
while [[ $# -gt 0 ]]; do
    case $1 in
        --webkit) webkit=$(cd "$2" && pwd) || exit 1; shift ;;
        --size) size=$2; shift ;;
        --lose) lose=$2; shift ;;
        --refuse) refuse=$2; shift ;;
        --no-memory) no_memory=$2; shift ;;
        --keep) keep=$2; shift ;;
        --run) run=$2; shift ;;
        --trial) trial=$2; shift ;;
        --) shift; arguments=("$@"); break ;;
        -*) fail "unknown argument $1" ;;
        [A-Z]*=*) settings+=("$1") ;;
        *) pages+=("$(readlink -f "$1")") ;;
    esac
    shift
done
program=${WEBCORE_DUMP:-$webkit/mlx-out/webkit/mlx/bin/webcore-dump}
library=$repo_root/mlx-out/lib/host-card/libmlxvulkan.so.1
# (The library the program names: its RUNPATH-less absolute path.)
place=$(LC_ALL=C grep -aoE '/[^[:cntrl:][:space:]]*/libmlxvulkan\.so(\.1)?' "$program" 2> /dev/null | sort -u | to_end head -n 1)
[[ -n "$trial" || -x "$program" ]] || fail "$program is missing: a finished WebKit build (--webkit TREE, or ./mlx build webkit-mlx-webcore-dump)"
[[ -n "$place" ]] || place=$webkit/mlx-out/lib/libmlxvulkan.so.1
place=$(readlink -f "$place")
manifest=$(ls /usr/share/vulkan/icd.d/lvp_icd*.json 2> /dev/null | sed -n 1p)
lavapipe=$(ls /usr/lib/x86_64-linux-gnu/libvulkan_lvp.so /usr/lib/*/libvulkan_lvp.so /usr/lib64/libvulkan_lvp.so 2> /dev/null | sed -n 1p)
serif=$(find /usr/share/fonts /usr/local/share/fonts -name LiberationSerif-Regular.ttf 2> /dev/null | sed -n 1p)

if [[ -n "$keep" ]]; then
    mkdir -p "$keep"
    work=$(cd "$keep" && pwd)
else
    work=$(mktemp -d "${TMPDIR:-/tmp}/mlx-voyager-driver.XXXXXX")
    trap 'rm -rf -- "$work"' EXIT
fi
mkdir -p "$work/home"
cat > "$work/fonts.conf" << EOF2
<?xml version="1.0"?>
<fontconfig>
    <dir>$(dirname "${serif:-/usr/share/fonts/x}")</dir>
    <include>$repo_root/projects/webkit/tests/layout/fonts.conf</include>
</fontconfig>
EOF2

spaces=(unshare -m)
[[ $(id -u) -eq 0 ]] || spaces=(unshare -rm)
# in_place COMMAND...: COMMAND with the test library in the program's
# library's place.
in_place() {
    env "LIBRARY=$library" "PLACE=$place" "${spaces[@]}" /bin/bash -c 'mount --bind "$LIBRARY" "$PLACE" || exit 99; unset LIBRARY PLACE; exec "$@"' in_place "$@"
}
# page OUT CARD PAGE [ENV=VALUE]...: the page's picture to OUT.png, its log
# to OUT.log; the program's exit.
page() {
    local out=$1 card=$2 file=$3
    shift 3
    rm -f -- "$out.png"
    in_place env -i HOME="$work/home" FONTCONFIG_FILE="$work/fonts.conf" MLX_VULKAN_CARD="$card" MLX_VULKAN_CARD_BORROW="$lavapipe" VK_DRIVER_FILES="$manifest" MLX_PAINTING=cpu MLX_TRACE_COMPOSITOR=1 "$@" \
        timeout 300 nice -n 5 "$program" --size "$size" --font "$repo_root/projects/webkit/tests/layout/LayoutTests/resources/Ahem.ttf" "${arguments[@]}" --png "$out.png" "$file" > "$out.out" 2> "$out.log"
}
# compare A.png B.png [TOLERANCE ALLOW]: how far apart; 1 when more than
# ALLOW pixels (0) differ by more than TOLERANCE (0), or no picture.
compare() {
    python3 - "$1" "$2" "${3:-0}" "${4:-0}" << 'PY'
import sys, zlib, struct
def read(path):
    data = open(path, 'rb').read()
    at, kept, head = 8, b'', None
    while at < len(data):
        n, kind = struct.unpack('>I4s', data[at:at + 8])
        if kind == b'IHDR': head = struct.unpack('>IIBBBBB', data[at + 8:at + 21])
        if kind == b'IDAT': kept += data[at + 8:at + 8 + n]
        at += 12 + n
    w, h, depth, colour = head[:4]
    assert depth == 8 and colour in (2, 6), 'a picture of 8 bits, RGB or RGBA'
    c = 3 if colour == 2 else 4
    raw, rows, prev, at = zlib.decompress(kept), [], bytes(w * c), 0
    for _ in range(h):
        f, row, at = raw[at], bytearray(raw[at + 1:at + 1 + w * c]), at + 1 + w * c
        for i in range(w * c):
            a = row[i - c] if i >= c else 0
            b = prev[i]
            d = prev[i - c] if i >= c else 0
            if f == 1: row[i] = (row[i] + a) & 255
            elif f == 2: row[i] = (row[i] + b) & 255
            elif f == 3: row[i] = (row[i] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - d
                pa, pb, pd = abs(p - a), abs(p - b), abs(p - d)
                row[i] = (row[i] + (a if pa <= pb and pa <= pd else b if pb <= pd else d)) & 255
        prev = bytes(row)
        rows.append(prev)
    return w, h, c, b''.join(rows)
try:
    a, b = read(sys.argv[1]), read(sys.argv[2])
except OSError as missing:
    print('no picture (%s)' % missing.filename)
    sys.exit(1)
if a[:3] != b[:3]:
    print('sizes differ')
    sys.exit(1)
if a[3] == b[3]:
    print('the same picture')
    sys.exit(0)
c, most, far, any_ = a[2], 0, 0, 0
tolerance, allow = int(sys.argv[3]), int(sys.argv[4])
for k in range(0, len(a[3]), c):
    d = max(abs(x - y) for x, y in zip(a[3][k:k + c], b[3][k:k + c]))
    if d:
        any_ += 1
        most = max(most, d)
        far += d > tolerance
print('%d pixels differ, %d by more than %d, the farthest by %d' % (any_, far, tolerance, most))
sys.exit(1 if far > allow else 0)
PY
}

if [[ ! -f "$library" || -z "$run$trial" ]]; then
    ./mlx build -j 2 vulkan-host-card > "$work/build.log" 2>&1 || { tail -20 "$work/build.log"; fail "./mlx build vulkan-host-card"; }
fi

angle=projects/webkit/upstream/Source/ThirdParty/ANGLE
cc=$webkit/mlx-out/bin/mlx-cc
libc=$webkit/mlx-out/libc/libmlxc.so.1
# (ANGLE's own flags: build.mlx's angle step.)
angle_flags=(-DANGLE_ENABLE_ESSL -DANGLE_ENABLE_GLSL -DANGLE_ENABLE_VULKAN -DANGLE_PLATFORM_LINUX -DANGLE_ENABLE_SHARE_CONTEXT_LOCK=1 -DANGLE_ENABLE_CONTEXT_MUTEX=1 -DEGL_EGL_PROTOTYPES=0 -DEGL_NO_PLATFORM_SPECIFIC_TYPES -DGL_GLES_PROTOTYPES=0 -DNDEBUG -DLIBANGLE_IMPLEMENTATION -I"$angle/WebKit" -I"$angle/include" -I"$angle/include/KHR" -I"$angle/src" -I"$angle/src/common/base" -I"$angle/src/common/third_party/xxhash" -I"$angle/third_party/zlib/google" -I"$webkit/mlx-out/include/mlx-zlib" -I"$webkit/mlx-out/include/mlx-vulkan" -I"$webkit/mlx-out/include/mlx-spirv" -std=c++23 -include "$angle/ANGLEPrefix.h")
if [[ -n "$trial" ]]; then
    "$cc" -DNDEBUG -DEGL_NO_PLATFORM_SPECIFIC_TYPES -DEGL_EGLEXT_PROTOTYPES=1 -DGL_GLEXT_PROTOTYPES=1 -I"$angle/include" -Iprojects/webkit/port/platform/graphics/mlx -std=c++23 -c projects/webkit/tests/vulkan/trial.cpp -o "$work/trial.o" &&
        (cd "$webkit" && "$cc" -s -o "$work/trial" "$work/trial.o" mlx-out/webkit/lib/libGLESv2.a mlx-out/webkit/lib/libANGLE.a --dynamic-linker="$libc" -l:"$webkit/mlx-out/lib/libmlxz.so" -l:"$webkit/mlx-out/lib/libmlxvulkan.so" -Lmlx-out/lib -lmlxcpp -lm) || fail "projects/webkit/tests/vulkan/trial.cpp does not build"
    place=$(readlink -f "$webkit/mlx-out/lib/libmlxvulkan.so.1")
    in_place env -i MLX_VULKAN_CARD="$trial" MLX_VULKAN_CARD_BORROW="$lavapipe" VK_DRIVER_FILES="$manifest" "${settings[@]}" timeout 120 "$work/trial" "${arguments[@]}"
    status=$?
    echo "exit $status"
    exit "$status"
fi

if [[ -n "$run" ]]; then
    [[ ${#pages[@]} -eq 1 ]] || fail "--run CARD takes one page"
    [[ -n "$keep" ]] || { trap - EXIT; }
    page "$work/page" "$run" "${pages[0]}" "${settings[@]}"
    status=$?
    cat "$work/page.log"
    echo "exit $status, the picture: $work/page.png"
    exit "$status"
fi

[[ -n "$manifest" && -n "$lavapipe" ]] || fail "lavapipe is not installed (mesa-vulkan-drivers): nothing to hold our driver's pictures against"
passed=0
failed=0
good() { passed=$(( passed + 1 )); echo "ok   $1"; }
bad() { failed=$(( failed + 1 )); echo "FAIL $1"; }

if "$cc" -I"$webkit/mlx-out/include/mlx-vulkan" -o "$work/own" compiler/libc/vulkan/tests/own.c --dynamic-linker="$libc" -l:"$library" 2> "$work/own.build" &&
    said=$(MLX_VULKAN_CARD=host timeout 120 "$work/own" 2> "$work/own.log") && [[ "$said" == ok ]]; then
    good "the library from C: its own functions, commands our driver lacks, four threads (own.c)"
else
    bad "the library from C (own.c): ${said:-$(tail -n 1 "$work/own.build")}"
fi

if "$cc" "${angle_flags[@]}" -c projects/webkit/port/angle/vk_mem_alloc_wrapper.cpp -o "$work/memory.o" 2> "$work/allocations.build" &&
    "$cc" "${angle_flags[@]}" -c projects/webkit/tests/vulkan/allocations.cpp -o "$work/allocations.o" 2>> "$work/allocations.build" &&
    (cd "$webkit" && "$cc" "$work/allocations.o" "$work/memory.o" mlx-out/lib/libmlxcpp.a -o "$work/allocations") 2>> "$work/allocations.build" &&
    timeout 120 "$work/allocations" > "$work/allocations.txt" 2>&1 && cmp -s "$work/allocations.txt" projects/webkit/tests/vulkan/allocations.expected; then
    good "ANGLE's memory out of blocks (allocations.cpp)"
else
    bad "ANGLE's memory (allocations.cpp): $( { tail -n 1 "$work/allocations.build"; diff "$work/allocations.txt" projects/webkit/tests/vulkan/allocations.expected; } 2> /dev/null | to_end head -n 3 | tr '\n' ' ')"
fi

# The pages: those named, else the paint tests' (without WebGL 2, which our
# own driver has not). WebGL 1 is asked for by MLX_WEBGL=1: the driver draws
# it but for mipmaps, cube maps, points and lines, and the browser offers no
# context on it by itself.
if [[ ${#pages[@]} -eq 0 ]]; then
    while read -r name _; do
        case $name in "#"*|""|webgl2*|*@*) continue ;; esac
        pages+=("$repo_root/projects/webkit/tests/paint/$name")
    done < projects/webkit/tests/paint/pages.txt
fi
composed=0
for file in "${pages[@]}"; do
    name=$(basename "$file" .html)
    page "$work/$name-lavapipe" lavapipe "$file" "${settings[@]}" || { bad "$name: exit $? through lavapipe"; continue; }
    status=0
    page "$work/$name-ours" host "$file" MLX_WEBGL=1 "${settings[@]}" || status=$?
    read -r tolerance allow < <(awk -v page="$name.html" '$1 == page { print $2, $3; found = 1; exit } END { if (!found) print 2, 0 }' projects/webkit/tests/paint/pages.txt)
    said=$(compare "$work/$name-ours.png" "$work/$name-lavapipe.png" "$tolerance" "$allow")
    same=$?
    why=$(grep -aE "host card: THE CARD WOULD HANG|the GPU is given up|compositor on the CPU" "$work/$name-ours.log" | sed -n 1p | cut -c 1-300)
    if [[ $status -ne 0 ]]; then
        bad "$name: exit $status with our driver: $(grep -av '^  ' "$work/$name-ours.log" | tail -n 1 | cut -c 1-200)"
    elif [[ $same -ne 0 ]]; then
        bad "$name: $said${why:+ ($why)}"
    elif [[ -n "$why" ]]; then
        bad "$name: our driver did not compose it, the CPU did ($said): $why"
    elif ! grep -aq "compositor on the GPU" "$work/$name-ours.log"; then
        good "$name: $said (nothing to compose)"
    else
        composed=$(( composed + 1 ))
        good "$name: composed by our driver, $said"
    fi
done
echo "     $composed of ${#pages[@]} pages composed by our driver on the host's card"

# Tiles painted by the card too (MLX_PAINTING=gpu, a trial: Ganesh over
# ANGLE's ES 2.0 on our driver; never the default, PORT.md): the picture is
# the one of the tiles the processor painted, within the page's tolerance.
for name in boxes borders composited filters gradient image overflow; do
    file=$repo_root/projects/webkit/tests/paint/$name.html
    [[ -f "$work/$name-ours.png" ]] || continue
    status=0
    page "$work/$name-painted" host "$file" MLX_PAINTING=gpu "${settings[@]}" || status=$?
    read -r tolerance allow < <(awk -v page="$name.html" '$1 == page { print $2, $3; found = 1; exit } END { if (!found) print 2, 0 }' projects/webkit/tests/paint/pages.txt)
    said=$(compare "$work/$name-painted.png" "$work/$name-ours.png" "$tolerance" "$allow")
    same=$?
    if [[ $status -ne 0 ]]; then
        bad "$name, tiles painted by the card: exit $status: $(grep -av '^  ' "$work/$name-painted.log" | tail -n 1 | cut -c 1-200)"
    elif ! grep -aq "compositor's tiles painted on the GPU" "$work/$name-painted.log"; then
        bad "$name: MLX_PAINTING=gpu did not paint its tiles on the card"
    elif [[ $same -ne 0 ]]; then
        bad "$name, tiles painted by the card, against the processor's: $said"
    else
        good "$name: tiles painted by the card (MLX_PAINTING=gpu), against the processor's: $said"
    fi
done

# The ways out.
layers=$repo_root/projects/webkit/tests/paint/composited.html
page "$work/way-cpu" lavapipe "$layers" MLX_COMPOSITING=cpu || bad "composited: exit $? with the CPU's compositor"
page "$work/way-gpu" lavapipe "$layers" || bad "composited: exit $? through lavapipe"
status=0
page "$work/way-compute" compute "$layers" || status=$?
if said=$(compare "$work/way-compute.png" "$work/way-cpu.png") && [[ $status -eq 0 ]] && grep -aq "no graphics ring" "$work/way-compute.log"; then
    good "a card without a graphics ring: the reason said, the CPU's picture"
else
    bad "a card without a graphics ring: exit $status, $said"
fi
for n in $lose; do
    status=0
    page "$work/way-lost" borrowed "$layers" MLX_COMPOSITOR_TRIAL=1 MLX_VULKAN_CARD_LOSE="$n" || status=$?
    given=$(grep -ac "^webkit: the GPU is given up" "$work/way-lost.log")
    lost=$(grep -ac "this submit is lost" "$work/way-lost.log")
    # (The last submits may be lost after the picture was read.)
    against=way-cpu
    [[ $given -eq 0 ]] && against=way-gpu
    if said=$(compare "$work/way-lost.png" "$work/$against.png") && [[ $status -eq 0 && $given -le $lost ]]; then
        good "submit $n: $([[ $lost -eq 0 ]] && echo "not reached" || { [[ $given -eq 0 ]] && echo "lost after the picture" || echo "lost, the CPU goes on"; }), $said"
    else
        bad "submit $n: lost $lost, given up $given times, exit $status, $said"
    fi
done

# What the card or the kernel does not take of one page: a submit, memory.
# The page is begun anew on the card, or goes to the CPU, and its picture is
# the one of that way without a fault.
page "$work/way-ours" host "$layers" || bad "composited: exit $? with our driver"
# faulty WHAT SETTING LINE N...: the page with SETTING=N for each N, LINE the
# host card's line of the fault.
faulty() {
    local what=$1 setting=$2 line=$3 n status hit away anew against said
    shift 3
    for n in "$@"; do
        status=0
        page "$work/way-faulty" host "$layers" "$setting=$n" || status=$?
        hit=$(grep -ac "$line" "$work/way-faulty.log")
        away=$(grep -acE "^webkit: the GPU is given up|it goes on on the processor" "$work/way-faulty.log")
        anew=$(grep -ac "it is begun anew on the graphics card" "$work/way-faulty.log")
        against=way-ours
        [[ $away -eq 0 ]] || against=way-cpu
        if said=$(compare "$work/way-faulty.png" "$work/$against.png") && [[ $status -eq 0 ]]; then
            good "$what $n: $([[ $hit -eq 0 ]] && echo "not reached" || { [[ $away -ne 0 ]] && echo "the CPU goes on" || { [[ $anew -ne 0 ]] && echo "the page begun anew on the card" || echo "the driver goes on"; }; }), $said"
        else
            bad "$what $n: $hit times, begun anew $anew, to the CPU $away, exit $status, $said (against $against)"
        fi
    done
}
faulty "submit refused" MLX_VULKAN_CARD_REFUSE "this submit is refused" $refuse
faulty "no memory" MLX_VULKAN_CARD_NO_MEMORY "host card: no memory" $no_memory
# Voyager's window: forty squares become blue, one a frame.
voyager=$webkit/mlx-out/webkit/mlx/bin/voyager
# window NAME WHAT [ENV=VALUE]...: says how it went; its log in window-NAME.log.
window() {
    local name=$1 what=$2 host status=0 blue
    shift 2
    mkdir -p "$work/$name-runtime" "$work/config/mlx"
    chmod 700 "$work/$name-runtime"
    # (The page's own colours: a dark desktop's page is made dark.)
    echo "color-scheme = light" > "$work/config/mlx/appearance.conf"
    printf 'hold\ntitle steps done\nwait 6000\nshot %s\nclose\n' "$work/$name.ppm" > "$work/$name.script"
    XDG_RUNTIME_DIR=$work/$name-runtime "$work/test-host" "$name" "$work/us.xkb" "$work/$name.script" 1000x700 > "$work/$name-host.log" 2>&1 &
    host=$!
    for _ in $(seq 1 50); do [[ -S "$work/$name-runtime/$name" ]] && break; sleep 0.1; done
    in_place env -i HOME="$work/home" FONTCONFIG_FILE="$work/fonts.conf" XDG_CONFIG_HOME="$work/config" XDG_RUNTIME_DIR="$work/$name-runtime" WAYLAND_DISPLAY="$name" MLX_VULKAN_CARD=host MLX_COMPOSITING=gpu MLX_COMPOSITOR_TRIAL=0 VOYAGER_TRACE=1 MLX_TRACE_COMPOSITOR=1 "$@" \
        timeout 120 nice -n 5 "$voyager" "file://$repo_root/projects/voyager/tests/steps.html" > /dev/null 2> "$work/$name.log" || status=$?
    wait "$host" || status=host
    blue=$(python3 -I -c 'import sys
data = open(sys.argv[1], "rb").read()
width, height = map(int, data.split(maxsplit=3)[1:3])
pixels = data[-width * height * 3:]
print(sum(pixels[k:k + 3] == b"\0\0\xff" for k in range(0, len(pixels), 3)))' "$work/$name.ppm" 2> /dev/null)
    if [[ $status == 0 && ${blue:-0} -eq $(( 40 * 20 * 20 )) ]] && grep -aq "^voyager: title steps done$" "$work/$name.log"; then
        said=$what
        return 0
    fi
    bad "$what: exit $status, ${blue:-no} blue pixels of $(( 40 * 20 * 20 ))"
    return 1
}
if [[ ! -x "$voyager" ]]; then
    echo "     Voyager is not built ($voyager): its window was not looked at"
elif ! command -v xkbcli > /dev/null || ! "${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}" --quiet tools/wayland-test-host/main.mlx -o "$work/test-host"; then
    bad "Voyager's window: no xkbcli, or tools/wayland-test-host does not compile"
else
    xkbcli compile-keymap --layout us > "$work/us.xkb"
    if window fetched "a window of two buffers on a card that takes its time" MLX_VULKAN_CARD_SLOW=20000; then
        # (How many depends on the machine: a frame is shown for several steps
        # where the model of the card draws slowly. The time the log gives a
        # take is how long the engine's frames thread waited for the card,
        # which is its work: the page and its compositor went on. What is
        # "presented" had the compositor's thread wait: a window's first
        # frames, in buffers the card has not seen.)
        fetched=$(grep -ac "^compositor take [0-9.]* ms (fetched in" "$work/fetched.log")
        presented=$(grep -ac "^compositor take [0-9.]* ms (presented" "$work/fetched.log")
        if [[ $fetched -ge 3 && $presented -lt $fetched ]]; then good "$said: every frame's change is seen, $fetched frames fetched while neither the page nor its compositor waited ($presented waited for)"; else bad "$said: $fetched frames were fetched, $presented waited for"; fi
    fi
    if window waited "the same with MLX_COMPOSITOR_PRESENT=wait" MLX_VULKAN_CARD_SLOW=4000 MLX_COMPOSITOR_PRESENT=wait; then
        if grep -aq "(fetched in" "$work/waited.log"; then bad "$said: frames were fetched"; else good "$said: every frame's change is seen, each waited for"; fi
    fi
    if window lost "submit 40 lost while the window's frames are fetched" MLX_VULKAN_CARD_SLOW=4000 MLX_VULKAN_CARD_LOSE=40; then
        good "$said: $(grep -aq "this submit is lost" "$work/lost.log" && echo "the page goes on, every frame's change is seen" || echo "not reached")"
    fi
    # scrolled N: 150 steps of 24 pixels, the N-th submit lost: the rows of
    # projects/voyager/tests/threadscroll.html in the window, each of its own
    # colour, are those from 3600 on, after the wheel and once the card was
    # tried again.
    scrolled() {
        local n=$1 name=scrolled$1 host status=0 shot said lost again
        mkdir -p "$work/$name-runtime"
        chmod 700 "$work/$name-runtime"
        printf 'title ts:0:0:3600\nwait 1500\nshot %s\nwait 13000\nshot %s\nclose\n' "$work/$name-1.ppm" "$work/$name-2.ppm" > "$work/$name.script"
        XDG_RUNTIME_DIR=$work/$name-runtime "$work/test-host" "$name" "$work/us.xkb" "$work/$name.script" 1000x700 > "$work/$name-host.log" 2>&1 &
        host=$!
        for _ in $(seq 1 50); do [[ -S "$work/$name-runtime/$name" ]] && break; sleep 0.1; done
        in_place env -i HOME="$work/home" FONTCONFIG_FILE="$work/fonts.conf" XDG_CONFIG_HOME="$work/config" XDG_RUNTIME_DIR="$work/$name-runtime" WAYLAND_DISPLAY="$name" MLX_VULKAN_CARD=borrowed MLX_VULKAN_CARD_BORROW="$lavapipe" VK_DRIVER_FILES="$manifest" MLX_VULKAN_CARD_LOSE="$n" MLX_COMPOSITING=gpu MLX_COMPOSITOR_TRIAL=0 VOYAGER_TRACE=1 MLX_TRACE_COMPOSITOR=1 MLX_TEST_WHEEL=4000,150,8,24,400,300 \
            timeout 120 nice -n 5 "$voyager" "file://$repo_root/projects/voyager/tests/threadscroll.html?rest=1" > /dev/null 2> "$work/$name.log" || status=$?
        wait "$host" || status=host
        lost=$(grep -ac "this submit is lost" "$work/$name.log")
        again=$(grep -ac "^compositor on the GPU: Vulkan" "$work/$name.log")
        said=$(for shot in "$work/$name-1.ppm" "$work/$name-2.ppm"; do
            python3 -I - "$shot" << 'PY'
import colorsys, sys
try:
    data = open(sys.argv[1], "rb").read()
except OSError:
    print("no picture")
    sys.exit()
width, height = (int(part) for part in data.split(maxsplit=3)[1:3])
pixels = data[-width * height * 3:]
wrong = checked = 0
for line in range(40, height, 4):
    # (The page begins under the toolbar's 40 lines.)
    place = line - 40 + 3600
    if place % 96 < 2 or place % 96 > 93:
        continue
    row = place // 96
    wanted = [round(255 * part) for part in colorsys.hls_to_rgb(row * 37 % 360 / 360, (45 + row % 3 * 10) / 100, 0.7)]
    at = (line * width + 700) * 3
    checked += 1
    wrong += max(abs(a - b) for a, b in zip(wanted, pixels[at:at + 3])) > 3
print("right" if checked and not wrong else "%d of %d places wrong" % (wrong, checked))
PY
        done | paste -sd ,)
        if [[ $status == 0 && $said == right,right && $lost -eq 1 && $again -ge 2 ]]; then
            good "a wheel over a page, submit $n lost meanwhile: it is where the wheel left it, and after the card was tried again"
        elif [[ $status == 0 && $said == right,right && $lost -eq 0 ]]; then
            good "a wheel over a page, submit $n lost: not reached"
        else
            bad "a wheel over a page, submit $n lost ($lost times): exit $status, the page after the wheel and after the card was tried again (begun $again times): $said"
        fi
    }
    if [[ -n "$lavapipe" ]]; then
        scrolled 60
        scrolled 100
    fi
fi
echo "check_voyager_driver.sh: $passed passed, $failed failed"
[[ $failed -eq 0 ]]
