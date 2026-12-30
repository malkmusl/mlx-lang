#!/usr/bin/env bash
# The file manager's work on files beside its window's loop
# (projects/desktop/shared/transfers.mlx in projects/desktop/files), in a
# real window under tools/wayland-test-host, on a folder of 40,000 files
# in 40 folders:
#   - pasted with Ctrl+V the folder is copied whole while the window
#     goes on drawing: its status bar says how far the copy is (the bar's
#     picture during the copy is not the one after it);
#   - pasted twice at once, the second copy waits for the first: both are
#     whole, under the names two pastes one after the other give;
#   - Cancel in the status bar ends the copy: nothing of the half copied
#     folder is left, the source is whole;
#   - a folder cut and pasted into another folder is moved whole, and
#     cancelled or not nothing of it is lost;
#   - the window closed during a copy ends within a moment, and nothing
#     half copied is left; nothing is started after the close;
#   - a folder that changed is read again beside the window with the
#     selection kept by name, and a folder opened lists every entry;
#   - what is clicked while a folder is read again stays selected;
#   - a folder of pictures gets its thumbnails made beside the window
#     (projects/desktop/shared/thumbs.mlx), a file that is no picture its
#     mark.
# The program is built for brixOS too (not run here).
#
#   tools/check_files_work.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (head), and after it the
# rest of the pipe: its writer writes all it has (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
[[ -x "$compiler" ]] || { echo "check_files_work.sh: no compiler at $compiler" >&2; exit 2; }

work=$(mktemp -d)
trap '[[ -n "${KEEP_WORK:-}" ]] || rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && cat "$2" >&2; exit 1; }

"$compiler" --quiet tools/wayland-test-host/main.mlx -o "$work/test-host" || fail "the test host does not build"
"$compiler" --quiet projects/brix/tools/keymap/main.mlx -o "$work/brix-keymap" || fail "the keymap tool does not build"
"$work/brix-keymap" us "$work/us.xkb" || fail "no keymap (the host's XKB data)"
"$compiler" --quiet projects/desktop/files/main.mlx -o "$work/polaris" || fail "projects/desktop/files/main.mlx does not build"
"$compiler" --quiet --target=x86_64-brixos projects/desktop/files/main.mlx -o "$work/polaris.brixos" || fail "projects/desktop/files/main.mlx does not build for brixOS"
echo "ok   the file manager builds for Linux and for brixOS"

# A home with the folder Tree (40,000 files in 40 folders) in NAME/Here,
# and an empty NAME/Here/Into.
home() {
    local base=$work/$1 folder
    mkdir -p "$base/Here/Into" "$base/Here/Tree"
    for folder in $(seq -w 1 40); do
        mkdir "$base/Here/Tree/d$folder"
        (cd "$base/Here/Tree/d$folder" && seq -f 'f%05g' 1 1000 | xargs touch)
    done
}
count() { [[ -e "$1" ]] || { echo 0; return; }; find "$1" -type f | wc -l; }

# The file manager on NAME/Here in a window (940 by 580) under the host,
# which plays the script on standard input. The time it took to end after
# the script's `close` is not known here; the whole run has 40 seconds.
window() {
    local name=$1 runtime host_pid status=0
    cat > "$work/$name.script"
    runtime=$(mktemp -d)
    XDG_RUNTIME_DIR=$runtime "$work/test-host" host-files "$work/us.xkb" "$work/$name.script" 1100x700 > "$work/$name.host" 2>&1 &
    host_pid=$!
    for _ in $(seq 1 50); do [[ -S "$runtime/host-files" ]] && break; sleep 0.1; done
    env -i PATH="$PATH" HOME="$work/$name" XDG_RUNTIME_DIR="$runtime" WAYLAND_DISPLAY=host-files LANG=en_US.UTF-8 ${window_env:-} \
        timeout 40 "$work/polaris" "$work/$name/Here" > "$work/$name.log" 2>&1 || status=$?
    wait "$host_pid" || true
    rm -rf -- "$runtime"
    [[ $status -eq 0 ]] || fail "the file manager exited with status $status ($name)" "$work/$name.log"
}

# The entries lie in the grid by name: Into at (272, 100), Tree at
# (390, 100). Cancel is at the right end of the status bar.
select_tree='pointer 390 100
press 272
release 272
wait 300'
copy='down 29
down 46
up 46
up 29
wait 300'
cut='down 29
down 45
up 45
up 29
wait 300'
paste='down 29
down 47
up 47
up 29'
# The status bar of a shot (its lowest 40 rows), as a checksum.
bar() { tail -c $((940 * 40 * 3)) "$1" | cksum; }

home paste
window paste <<SCRIPT
wait 1500
$select_tree
$copy
$paste
wait 200
shot $work/paste-during.ppm
wait 400
$paste
wait 9000
shot $work/paste-after.ppm
close
SCRIPT
[[ $(count "$work/paste/Here/Tree") -eq 40000 ]] || fail "the source of a copy is not whole"
[[ $(count "$work/paste/Here/Tree 2") -eq 40000 ]] || fail "Ctrl+V did not copy the folder whole ($(count "$work/paste/Here/Tree 2") of 40000 files; $(ls "$work/paste/Here" | tr '\n' ' '))"
[[ $(count "$work/paste/Here/Tree 3") -eq 40000 ]] || fail "a second Ctrl+V during the first copy did not copy the folder whole after it ($(ls "$work/paste/Here" | tr '\n' ' '))"
[[ $(ls "$work/paste/Here" | wc -l) -eq 4 ]] || fail "something else was made: $(ls "$work/paste/Here" | tr '\n' ' ')"
[[ "$(bar "$work/paste-during.ppm")" != "$(bar "$work/paste-after.ppm")" ]] || fail "the status bar during the copy is the one after it: no progress was drawn"
echo "ok   a folder of 40,000 files pasted twice at once: both copies whole, one after the other, the status bar saying how far"

home cancel
window cancel <<SCRIPT
wait 1500
$select_tree
$copy
$paste
wait 250
pointer 902 563
press 272
release 272
wait 2500
close
SCRIPT
[[ $(count "$work/cancel/Here/Tree") -eq 40000 ]] || fail "the source of a cancelled copy is not whole"
[[ ! -e "$work/cancel/Here/Tree 2" ]] || fail "a cancelled copy left $(count "$work/cancel/Here/Tree 2") files of the half copied folder"
echo "ok   Cancel during the copy: nothing of the half copied folder is left"

home move
window move <<SCRIPT
wait 1500
$select_tree
$cut
pointer 272 100
press 272
release 272
press 272
release 272
wait 800
$paste
wait 6000
close
SCRIPT
moved=$(count "$work/move/Here/Into/Tree"); left=$(count "$work/move/Here/Tree")
[[ $moved -eq 40000 && $left -eq 0 && ! -e "$work/move/Here/Tree" ]] || fail "a folder cut and pasted: $moved files at the target, $left at the source"
echo "ok   a folder cut and pasted into another folder is moved whole"

home close
start=$(date +%s%N)
window close <<SCRIPT
wait 1500
$select_tree
$copy
$paste
wait 250
close
SCRIPT
[[ $(count "$work/close/Here/Tree") -eq 40000 ]] || fail "the source of a copy the window closed on is not whole"
[[ ! -e "$work/close/Here/Tree 2" ]] || fail "a window closed during a copy left $(count "$work/close/Here/Tree 2") files of the half copied folder"
took=$(( ($(date +%s%N) - start) / 1000000 ))
# (Of these, 2,350 ms are the script before its close and the host's start.)
[[ $took -le 4500 ]] || fail "the window closed during a copy took $took ms from its start to its end"
echo "ok   the window closed during a copy: ended at once, nothing half copied left"

# Closed later in the copy, when the window has read its folder again
# for the copy's first change: ending the copy changes the folder once
# more (the half copied tree goes), and the loop still has a tick to hand
# out after the close. Nothing is started then: no task runs while the
# program ends, and the leak check names no block of the works, of a
# reading or of the file work.
home late
window_env=MLX_LEAK_CHECK=1
window late <<SCRIPT
wait 1500
$select_tree
$copy
$paste
wait 1200
close
SCRIPT
window_env=
[[ $(count "$work/late/Here/Tree") -eq 40000 ]] || fail "the source of a copy the window closed on is not whole"
[[ ! -e "$work/late/Here/Tree 2" || $(count "$work/late/Here/Tree 2") -eq 40000 ]] || fail "a window closed late in a copy left $(count "$work/late/Here/Tree 2") files of the half copied folder"
! grep -q 'task/beside.mlx\|filemanager-shared/reading.mlx\|shared/transfers.mlx\|shared/thumbs.mlx' "$work/late.log" || fail "work was started after the window had closed, or left memory behind" "$work/late.log"
echo "ok   the window closed late in a copy: nothing is started after the close, no memory of the work is left"

# Pictures: a folder of six PNG files and one that is none, with an empty
# thumbnail cache. The window's tick does not ask for them: each one made
# reaches the loop as EVENT_WORK.
mkdir -p "$work/pictures/Here"
python3 - "$work/pictures/Here" <<'PY'
import sys, zlib, struct
def chunk(kind, data): return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
for number in range(6):
    width, height = 700 + number * 100, 600
    row = b'\x00' + bytes((x * 255 // width, (x // 7) & 255, 90, 255)[c] for x in range(width) for c in range(4))
    head = chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 6, 0, 0, 0))
    open('%s/p%d.png' % (sys.argv[1], number), 'wb').write(b'\x89PNG\r\n\x1a\n' + head + chunk(b'IDAT', zlib.compress(row * height, 1)) + chunk(b'IEND', b''))
open(sys.argv[1] + '/words.png', 'w').write('no picture')
PY
window pictures <<SCRIPT
wait 4000
shot $work/pictures.ppm
close
SCRIPT
made=$(find "$work/pictures/.cache/thumbnails/normal" -name '*.png' | wc -l)
marked=$(find "$work/pictures/.cache/thumbnails/fail/mlx" -name '*.png' | wc -l)
[[ $made -eq 6 && $marked -eq 1 ]] || fail "six pictures and a file that is none: $made thumbnails in the cache, $marked marked as failed"
[[ -z "$(find "$work/pictures/.cache/thumbnails" -name '*.tmp')" ]] || fail "a half written thumbnail was left"
echo "ok   a folder of six pictures: their thumbnails are made beside the window and are in the cache, the file that is none is marked"

# Reading a folder: Many (3,000 files) and three files beside it. b.txt
# is selected; another program then makes 0-first.txt, which sorts before
# it and takes its place in the grid. The folder is read again beside the
# window and b.txt is still the selected one: Delete puts it into the
# trash, not what lies where it lay. Then Many is opened, everything in
# it selected and put into the trash: every one of its entries was
# listed.
mkdir -p "$work/reading/Here/Many"
(cd "$work/reading/Here/Many" && seq -f 'm%04g' 1 3000 | xargs touch)
touch "$work/reading/Here/b.txt" "$work/reading/Here/c.txt" "$work/reading/Here/d.txt"
(sleep 4; touch "$work/reading/Here/0-first.txt") &
window reading <<SCRIPT
wait 1500
pointer 390 100
press 272
release 272
wait 300
shot $work/reading-1.ppm
wait 5000
shot $work/reading-2.ppm
down 111
up 111
wait 1500
pointer 272 100
press 272
release 272
wait 60
press 272
release 272
wait 2000
down 29
down 30
up 30
up 29
wait 300
down 111
up 111
wait 6000
close
SCRIPT
wait
trash="$work/reading/.local/share/Trash/files"
cmp -s "$work/reading-1.ppm" "$work/reading-2.ppm" && fail "the file another program made did not show"
[[ -e "$trash/b.txt" && -e "$work/reading/Here/0-first.txt" && -e "$work/reading/Here/c.txt" ]] || fail "the selection did not stay on b.txt when the folder was read again: $(ls "$trash" | to_end head -3 | tr '\n' ' ')"
[[ $(count "$trash") -eq 3001 && $(count "$work/reading/Here/Many") -eq 0 ]] || fail "not every entry of the folder of 3,000 was listed: $(count "$trash") in the trash, $(count "$work/reading/Here/Many") left"
echo "ok   a folder read again keeps its selection by name; a folder of 3,000 opened lists every entry"

# What is clicked while the folder is read again stays the selection.
# a.txt is selected, F5 reads the folder (8,000 files) again, and b.txt is
# clicked before the new list is there: Delete then takes b.txt. (The
# selection is kept by name when the new list arrives, not when it was
# asked for: else the click is undone and a.txt goes.)
mkdir -p "$work/clicked/Here"
(cd "$work/clicked/Here" && seq -f 'm%05g' 1 8000 | xargs touch && touch a.txt b.txt)
window clicked <<SCRIPT
wait 1500
pointer 272 100
press 272
release 272
wait 300
down 63
up 63
pointer 390 100
press 272
release 272
wait 1500
down 111
up 111
wait 1500
close
SCRIPT
trash="$work/clicked/.local/share/Trash/files"
[[ -e "$trash/b.txt" && ! -e "$trash/a.txt" && -e "$work/clicked/Here/a.txt" ]] || fail "a click while the folder was read again did not stay the selection: in the trash: $(ls "$trash" 2> /dev/null | tr '\n' ' ')"
echo "ok   what is clicked while the folder is read again is what Delete takes"

echo "PASS check_files_work"
