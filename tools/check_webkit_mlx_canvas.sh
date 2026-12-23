#!/usr/bin/env bash
# The card canvas of the Mlx port of WebKit (projects/webkit/PORT.md,
# "Compositing on the card without a graphics ring") without a page:
# webcore-canvas (projects/webkit/tests/card/canvas.cpp) has frames painted
# as the browser has them, by the canvas and by Skia alone, and holds them
# against each other. What check_webkit_mlx_card.sh cannot ask of a page:
# frames that the card refuses in the middle, pictures it has no room for,
# windows and tabs that come and go, drawing at chance, and a card that is
# lost at any of the first submits.
#
# The card is what std.gpu finds, or with `--card host` our own driver over
# a card of the host's, as check_webkit_mlx_card.sh says (and slower: fewer
# frames).
#
#   tools/check_webkit_mlx_canvas.sh [--no-build] [-j N] [--card host] [--frames N] [--program FILE]
#     (--frames: of drawing at chance, 1500, or 60 of the host's card)
set -uo pipefail
repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
work=$(mktemp -d "${TMPDIR:-/tmp}/mlx-webkit-canvas.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; exit 1; }

build=1
jobs=2
card=""
frames=""
program=$repo_root/mlx-out/webkit/mlx/bin/webcore-canvas
while [[ $# -gt 0 ]]; do
    case $1 in
        --no-build) build=0 ;;
        -j) jobs=$2; shift ;;
        --card) card=$2; [[ $card == host ]] || fail "--card host, or none: the machine's own Vulkan driver"; shift ;;
        --frames) frames=$2; shift ;;
        --program) program=$2; build=0; shift ;;
        *) fail "unknown argument $1" ;;
    esac
    shift
done
if [[ $build -eq 1 ]]; then
    targets="libc webkit-mlx-port webkit-mlx-webcore-canvas${card:+ webkit-host-card}"
    ./mlx build $targets -j "$jobs" > "$work/build.log" 2>&1 || { tail -20 "$work/build.log"; fail "./mlx build $targets"; }
fi
[[ -x "$program" ]] || fail "$program is missing"
if [[ -n "$card" ]]; then
    [[ -f mlx-out/lib/host-card/libmlxcard.so ]] || fail "mlx-out/lib/host-card/libmlxcard.so is missing: ./mlx build webkit-host-card"
    echo "{\"file_format_version\": \"1.0.0\", \"ICD\": {\"library_path\": \"$repo_root/mlx-out/lib/host-card/libmlxcard.so\", \"api_version\": \"1.1.0\"}}" > "$work/host-card.json"
    export VK_DRIVER_FILES=$work/host-card.json
fi
[[ -n "${VK_DRIVER_FILES:-}" || -n "$(ls /usr/share/vulkan/icd.d/*.json /etc/vulkan/icd.d/*.json 2> /dev/null)" ]] || fail "no Vulkan driver manifest (mesa-vulkan-drivers for lavapipe)"
[[ -n "$frames" ]] || frames=$([[ -n "$card" ]] && echo 60 || echo 1500)
seams=$([[ -n "$card" ]] && echo 12 || echo 240)

passed=0
failed=0
run() { # run WHAT CHECK ARGUMENT...
    local what=$1 held=$2 status=0
    shift 2
    # (The card shows its own pixels with 0; with all, each frame is held
    # against the processor's by the canvas itself.)
    MLX_COMPOSITING=card MLX_CARD_CHECK=$held timeout 600 "$program" "$@" > "$work/out.txt" 2>&1 || status=$?
    if [[ $status -eq 0 ]] && grep -q "^compositing on the card" "$work/out.txt"; then
        passed=$(( passed + 1 ))
        echo "PASS $what$(sed -n 's/^\([0-9]* frames at chance.*\)/: \1/p' "$work/out.txt")"
    else
        failed=$(( failed + 1 ))
        echo "FAIL $what: exit $status"
        grep -v " so far: " "$work/out.txt" | tail -12
    fi
}
run "pixels of a frame that did not go are not shown later" 0 stale
run "pictures larger than the card has room for, a ground 60000 pixels high" 0 large
run "two windows, tabs opened and closed, small and large" 0 hosts
run "tiles that meet, turned and scaled" 0 seams "$seams"
run "at chance, the card's own pixels" 0 chance "$frames"
run "at chance, each frame held by the canvas" all chance "$frames"
if [[ -n "$card" ]]; then
    for submit in 1 2 3 4 5 6 7 8 9 10 11 12; do
        status=0
        MLX_COMPOSITING=card MLX_CARD_CHECK=0 MLX_TRACE_COMPOSITOR=1 MLX_VULKAN_CARD_LOSE=$submit timeout 600 "$program" lost > "$work/out.txt" 2>&1 || status=$?
        lost=$(grep -c "this submit is lost" "$work/out.txt")
        off=$(grep "card canvas is off" "$work/out.txt" | tail -1)
        # (What the trace says of a frame around the loss: no count that
        # went below zero.)
        grep -q "^card frame.*[0-9]\{13\}" "$work/out.txt" && { status=1; off="$(grep -m1 "^card frame.*[0-9]\{13\}" "$work/out.txt")"; }
        if [[ $status -eq 0 ]] && { [[ $lost -eq 0 ]] || [[ -n "$off" ]]; }; then
            passed=$(( passed + 1 ))
            verdict=PASS
        else
            failed=$(( failed + 1 ))
            verdict=FAIL
        fi
        echo "$verdict submit $submit: $([[ $lost -eq 0 ]] && echo "not reached" || echo "lost, $([[ $verdict == PASS ]] && echo "every frame right" || echo "exit $status"), $off")"
    done
fi
echo "check_webkit_mlx_canvas.sh: $passed of $(( passed + failed )) pass"
[[ $failed -eq 0 ]] || fail "$failed are not as expected"
echo "check_webkit_mlx_canvas.sh: all checks passed"
