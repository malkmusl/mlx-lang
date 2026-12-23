#!/usr/bin/env bash
# The Mlx port of WebKit: frames composed on the card without a graphics
# ring (projects/webkit/PORT.md, "Compositing on the card without a
# graphics ring"). webcore-dump paints each page three times: with
# MLX_COMPOSITING=cpu; with MLX_COMPOSITING=card, where the canvas holds its
# first frames against the processor's itself (and shows the processor's);
# and with MLX_CARD_CHECK=0 besides, which shows the card's own pixels: that
# picture is compared with the first. What the canvas says of its frames
# (MLX_TRACE_COMPOSITOR) tells how each came to be: composed by the kernels,
# or left to the processor, and for which call. The pages:
# projects/webkit/tests/card, those of the paint check, and the tests of
# tests/layout/compositing.txt.
#
# A page passes when the canvas was not turned off and its pictures differ
# by more than 12 in at most 24 pixels (the strays of hard edges: PORT.md;
# how many there may be the canvas itself knows better). A page that is not
# painted the same twice by the processor alone is painted up to four times
# by each: it passes when the card's picture is one of the processor's. The
# check fails, too, when no page at all was composed on the card: then
# nothing was looked at.
#
# The card is what std.gpu finds: here a Vulkan driver of the machine's
# (lavapipe: VK_DRIVER_FILES=/usr/share/vulkan/icd.d/lvp_icd.json). With
# `--card host` it is our own driver for the RX 580, the one that brixOS has
# inside libmlxwebport.so, over a card of the host's (./mlx build
# webkit-host-card: projects/webkit/tests/card/host_driver.mlx), which holds
# its streams to the kernel's rules and interprets the shaders it compiled:
# the pages of tests/card and tests/paint then, and at the end a page with
# no MLX_COMPOSITING (graphics refused, the canvas takes over) and a device
# that is lost at each of the first submits (the line, and the processor's
# picture). A model of the card, not the card.
#
#   tools/check_webkit_mlx_card.sh [--no-build] [-j N] [--card host] [--keep DIR] [--part N/M] [PAGE...]
#     (--part 1/3: every third page, from the first)
set -uo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
work=$(mktemp -d "${TMPDIR:-/tmp}/mlx-webkit-card.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; exit 1; }

build=1
jobs=2
keep=""
part=1
parts=1
card=""
chosen=()
while [[ $# -gt 0 ]]; do
    case $1 in
        --no-build) build=0 ;;
        -j) jobs=$2; shift ;;
        --keep) keep=$2; shift ;;
        --card) card=$2; [[ $card == host ]] || fail "--card host, or none: the machine's own Vulkan driver"; shift ;;
        --part) part=${2%/*}; parts=${2#*/}; shift ;;
        -*) fail "unknown argument $1" ;;
        *) chosen+=("$1") ;;
    esac
    shift
done
if [[ $build -eq 1 ]]; then
    targets="libc webkit-mlx-port webkit-mlx-webcore-dump${card:+ webkit-host-card}"
    ./mlx build $targets -j "$jobs" > "$work/build.log" 2>&1 || { tail -20 "$work/build.log"; fail "./mlx build $targets"; }
fi
program=$repo_root/mlx-out/webkit/mlx/bin/webcore-dump
[[ -x "$program" ]] || fail "$program is missing"
if [[ -n "$card" ]]; then
    [[ -f mlx-out/lib/host-card/libmlxcard.so ]] || fail "mlx-out/lib/host-card/libmlxcard.so is missing: ./mlx build webkit-host-card"
    echo "{\"file_format_version\": \"1.0.0\", \"ICD\": {\"library_path\": \"$repo_root/mlx-out/lib/host-card/libmlxcard.so\", \"api_version\": \"1.1.0\"}}" > "$work/host-card.json"
    VK_DRIVER_FILES=$work/host-card.json
fi
[[ -n "${VK_DRIVER_FILES:-}" || -n "$(ls /usr/share/vulkan/icd.d/*.json /etc/vulkan/icd.d/*.json 2> /dev/null)" ]] || fail "no Vulkan driver manifest (mesa-vulkan-drivers for lavapipe)"

layout=projects/webkit/tests/layout
ahem=$repo_root/$layout/LayoutTests/resources/Ahem.ttf
cat > "$work/fonts.conf" << EOF2
<?xml version="1.0"?>
<fontconfig>
    <dir>/usr/share/fonts</dir>
    <include>$repo_root/$layout/fonts.conf</include>
</fontconfig>
EOF2
mkdir -p "$work/home" "$work/tmp"
[[ -n "$keep" ]] && mkdir -p "$keep"

pages=("${chosen[@]}")
if [[ ${#pages[@]} -eq 0 ]]; then
    for page in projects/webkit/tests/card/*.html projects/webkit/tests/paint/*.html; do
        [[ $page == */webgl* ]] || pages+=("$page")
    done
    [[ -n "$card" ]] || while read -r test _; do
        case $test in "#"*|"") continue ;; esac
        pages+=("$layout/LayoutTests/$test")
    done < "$layout/compositing.txt"
fi

paint() { # paint MODE PAGE OUT [FLAG...]
    local mode=$1 page=$2 out=$3 held=1
    [[ $mode == bare ]] && { mode=card; held=0; }
    shift 3
    env -i HOME="$work/home" TMPDIR="$work/tmp" TZ=US/Pacific FONTCONFIG_FILE="$work/fonts.conf" ${VK_DRIVER_FILES:+VK_DRIVER_FILES="$VK_DRIVER_FILES"} ${lose:+MLX_VULKAN_CARD_LOSE="$lose"} \
        ${mode:+MLX_COMPOSITING="$mode"} MLX_CARD_CHECK=$held MLX_TRACE_COMPOSITOR=1 timeout 120 "$program" --test --size 800x600 --timeout 30 --font "$ahem" --png "$out" "$@" "$repo_root/$page"
}

lose=""
passed=0
failed=0
composed=0
index=0
for page in "${pages[@]}"; do
    index=$(( index + 1 ))
    (( (index - 1) % parts == part - 1 )) || continue
    name=$(tr '/' '_' <<< "${page#projects/webkit/tests/}")
    name=${name%.*}
    status=1
    varies=0
    rm -f "$work"/cpu*.png
    for try in 1 2 3 4; do
        if ! paint cpu "$page" "$work/cpu$try.png" > /dev/null 2> "$work/cpu.txt"; then
            status=2
            break
        fi
        cmp -s "$work/cpu1.png" "$work/cpu$try.png" || varies=1
        for picture in "$work"/cpu?.png; do
            status=0
            cp "$picture" "$work/cpu.png"
            paint card "$page" "$work/held.png" --reference "$picture" --tolerance 12 --allow 0 > /dev/null 2> "$work/card.txt" || status=1
            paint bare "$page" "$work/card.png" --reference "$picture" --tolerance 12 --allow 24 > /dev/null 2> "$work/bare.txt" || status=1
            [[ $status -eq 0 ]] && break
        done
        [[ $status -eq 0 ]] && break
        grep -q "card canvas is off" "$work/card.txt" && break
    done
    if [[ $status -eq 2 ]]; then
        echo "FAIL $page: the processor's own painting: $(grep -v '^  ' "$work/cpu.txt" | tail -1)"
        failed=$(( failed + 1 ))
        continue
    fi
    note=""
    [[ $varies -eq 1 ]] && note="; the processor's own pictures of it differ (try $try)"
    if [[ -n "$keep" ]]; then
        cp "$work/cpu.png" "$keep/$name-cpu.png"
        cp "$work/card.png" "$keep/$name-card.png"
    fi
    result=$(grep -o "[0-9]* pixels differ from.*" "$work/bare.txt" | sed 's/ from .* by more than [0-9]*//' | tail -1)
    frames=$(grep -c "^card frame composed" "$work/card.txt")
    left=$(grep "^card frame left" "$work/card.txt" | sed -n 's/.*does not know /does not know /p' | sort | uniq -c | sort -rn | sed 's/^ *\([0-9]*\) /\1 x /' | paste -sd ';')
    held=$(grep -o "[0-9]* pixels differ, by [0-9]* at most.*" "$work/card.txt" | grep -v "^0 " | sort -t' ' -k5 -rn | sed -n 1p)
    off=$(grep "card canvas is off" "$work/card.txt" | tail -1)
    [[ $frames -gt 0 ]] && composed=$(( composed + 1 ))
    if [[ $status -eq 0 && -z "$off" ]]; then
        passed=$(( passed + 1 ))
        verdict=PASS
    else
        failed=$(( failed + 1 ))
        verdict=FAIL
    fi
    echo "$verdict $page: ${result:-exit $status: $(grep -v '^  ' "$work/card.txt" | tail -1)}; $frames composed on the card${left:+, left to the processor: $left}${held:+; held against it: $held}${off:+; $off}$note"
done
if [[ -n "$card" && ${#chosen[@]} -eq 0 && $part -eq $parts ]]; then
    # (The first four submits are the painter's own test picture; a frame of
    # this page is one or two.)
    page=projects/webkit/tests/paint/composited.html
    paint cpu "$page" "$work/cpu.png" > /dev/null 2>&1
    # (As a browser is started, with no word of the compositor: ANGLE is
    # refused by a card without graphics, and the canvas takes over.)
    status=0
    paint "" "$page" "$work/card.png" > /dev/null 2> "$work/card.txt" || status=$?
    if [[ $status -eq 0 ]] && cmp -s "$work/cpu.png" "$work/card.png" && grep -q "no Vulkan device" "$work/card.txt" && grep -q "^card frame composed" "$work/card.txt"; then
        passed=$(( passed + 1 ))
        echo "PASS no switch: graphics refused, $(grep "^compositing on the card" "$work/card.txt")"
    else
        failed=$(( failed + 1 ))
        echo "FAIL no switch: exit $status, $(grep -i "compositing on\|compositor on" "$work/card.txt" | tail -1)"
    fi
    for lose in 1 2 3 4 5 6; do
        status=0
        paint card "$page" "$work/card.png" > /dev/null 2> "$work/card.txt" || status=$?
        off=$(grep "card canvas is off" "$work/card.txt" | tail -1)
        lost=$(grep -c "this submit is lost" "$work/card.txt")
        if [[ $status -eq 0 ]] && cmp -s "$work/cpu.png" "$work/card.png" && { [[ $lost -eq 0 ]] || [[ -n "$off" ]]; }; then
            passed=$(( passed + 1 ))
            verdict=PASS
        else
            failed=$(( failed + 1 ))
            verdict=FAIL
        fi
        echo "$verdict submit $lose: $([[ $lost -eq 0 ]] && echo "not reached" || echo "lost, exit $status, $off")"
    done
    lose=""
fi
echo "check_webkit_mlx_card.sh: $passed of $(( passed + failed )) pages pass, $composed of them with frames composed on the card"
[[ $failed -eq 0 ]] || fail "$failed pages are not the processor's"
[[ $composed -gt 0 ]] || fail "no frame was composed on the card"
echo "check_webkit_mlx_card.sh: all checks passed"
