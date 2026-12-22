#!/usr/bin/env bash
# brixOS's packed files in chunks ("BRIXFS03": projects/brix/chunks.mlx,
# brix-image, kernel/archive.mlx's Store): the format's test on the host
# (tests/559_brix_chunks_runtime.mlx), then end to end in QEMU with a file
# of 48 MiB and a program of 16 MiB that brix-image packs
# (projects/brix/tools/chunkprobe makes them, reads them and says what the
# host's run of the same call on the same bytes said):
# - brix-image: the same files give the same image twice; every file of
#   the image, unpacked on the host (chunkprobe extract), is the file it
#   was given; --add keeps the packed files of the image it adds to (they
#   read the same after it, on the host and in brixOS);
# - a first read of the large file gives its first byte at once (not after
#   the whole file was unpacked), every byte as on the host (read by 64 KiB,
#   one byte in 300007 by pread, one a page through a mapping: node_map),
#   and while it is read a second program on the second processor never
#   stands still for long (the chunks are unpacked with the kernel let go);
# - the memory the read cost is less than the file's size by most of its
#   packed bytes: the pages the chunks were packed in are free again;
# - files at the edge of packing (64 KiB exactly, a byte less, noise that
#   does not pack) read as on the host; a packed file that is written to
#   becomes a file of its own with the bytes it had and the ones added;
# - the program runs from its packed file: started, it touches five of
#   its 16 MiB's chunks and costs about those, not its size; all of its
#   bytes are the file's;
# - brix-image run in brixOS (reading the kernel and the large file from
#   their packed files) makes of the same files the image the host makes,
#   byte for byte;
# - a damaged chunk (a bit of its packed bytes turned over in the image):
#   the read fails there with an error and the kernel's log names the file
#   and the chunk, the bytes before it read, a mapping of the file fails,
#   a program whose chunk is damaged ends when it touches it and runs when
#   it does not; and the system goes on.
#
#   tools/check_brix_unpack.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}

if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip brixOS's packed files: no qemu-system-x86_64"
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
fail() { echo "FAIL $1" >&2; [[ -f "$work/serial.txt" ]] && cat -v "$work/serial.txt" | tail -n 30 >&2; exit 1; }

# The format on the host: round trips at the chunks' and the packing's
# edges, a damaged chunk, a damaged table (exit 13: every check held).
"$compiler" --quiet tests/559_brix_chunks_runtime.mlx -o "$work/chunks-test"
status=0
"$work/chunks-test" || status=$?
(( status == 13 )) || fail "tests/559_brix_chunks_runtime.mlx: its check $status failed"
echo "ok   the chunks' format on the host (tests/559_brix_chunks_runtime.mlx)"

brix=--target=x86_64-brixos
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix projects/brix/tools/sysinfo/main.mlx -o "$work/sysinfo"
"$compiler" --quiet $brix projects/brix/tools/chunkprobe/main.mlx -o "$work/chunkprobe"
"$compiler" --quiet projects/brix/tools/chunkprobe/main.mlx -o "$work/probe"
"$compiler" --quiet $brix projects/brix/image/main.mlx -o "$work/brix-image.brix"
"$compiler" --quiet $brix projects/coreutils/sha256sum/main.mlx -o "$work/sha256sum"
"$compiler" --quiet projects/coreutils/sha256sum/main.mlx -o "$work/sha256sum.host"

# The files: 192 chunks and 777 bytes; a program with a blob of 64 chunks
# and 5 bytes as a segment of its own; 64 KiB exactly and a byte less;
# noise, which does not pack.
CHUNK=262144
"$work/probe" make "$work/big.bin" $((192 * CHUNK + 777))
"$work/probe" make "$work/blob.bin" $((64 * CHUNK + 5))
"$work/probe" graft "$work/chunkprobe" "$work/bigprog" "$work/blob.bin"
head -c 65536 "$work/big.bin" > "$work/edge"
head -c 65535 "$work/big.bin" > "$work/below"
head -c 300000 /dev/urandom > "$work/noise"
{ cat "$work/edge"; echo more; } > "$work/edge.more"
(( $(stat -c %s "$work/noise") == 300000 )) || fail "the noise file is not 300000 bytes"

files=("flux=$work/flux" "sysinfo=$work/sysinfo" "chunkprobe=$work/chunkprobe" "bigprog=$work/bigprog" "big.bin=$work/big.bin" "edge=$work/edge" "below=$work/below" "noise=$work/noise"
    "brix-image=$work/brix-image.brix" "sha256sum=$work/sha256sum" "kernel=$work/kernel")
"$work/brix-image" "$work/kernel" "$work/brix.img" "${files[@]}"
"$work/brix-image" "$work/kernel" "$work/again.img" "${files[@]}"
cmp -s "$work/brix.img" "$work/again.img" || fail "the same files gave another image the second time"
rm -f "$work/again.img"
grep -q -a 'BRIXFS03' "$work/brix.img" || fail "the image's archive is not BRIXFS03"
# (Packed: the image is smaller than the large file and the program.)
image_size=$(stat -c %s "$work/brix.img")
(( image_size < 44 * 1024 * 1024 )) || fail "the image is $image_size bytes: the large files are not packed"
# What the image holds, unpacked on the host: the files as they were
# given (the packed ones and the ones stored as they are).
held() {
    "$work/probe" extract "$1" "$2" "$work/extracted" || fail "$2 is not read out of $(basename "$1")"
    cmp -s "$work/extracted" "$3" || fail "$2 in $(basename "$1") is not the file it was made of"
}
for name in big.bin bigprog edge below noise chunkprobe; do held "$work/brix.img" "$name" "$work/$name"; done
# The image to damage: the first with a file added (--add keeps the
# packed files as they are), then a bit of chunk 5 of the large file and
# of chunk 9 of the program turned over.
"$work/brix-image" --add "$work/brix.img" "$work/bad.img" "marker=$work/below"
for name in big.bin bigprog edge; do held "$work/bad.img" "$name" "$work/$name"; done
held "$work/bad.img" marker "$work/below"
"$work/probe" damage "$work/bad.img" big.bin 5
"$work/probe" damage "$work/bad.img" bigprog 9
if "$work/probe" extract "$work/bad.img" big.bin "$work/extracted" > /dev/null 2>&1; then fail "the damaged chunk unpacks on the host"; fi
if "$work/probe" damage "$work/bad.img" below 0 2> /dev/null > /dev/null; then fail "a file below 64 KiB is packed"; fi
if "$work/probe" damage "$work/bad.img" noise 0 2> /dev/null > /dev/null; then fail "noise is packed"; fi
echo "ok   brix-image packs in chunks (BRIXFS03), the same image twice; its files unpack to what they were, also after --add; a damaged chunk does not"

# What the host says of the same bytes.
sum_of() { sed -n 's/.*sum \([0-9a-f]*\)$/\1/p' <<< "$1"; }
want_big=$(sum_of "$("$work/probe" read "$work/big.bin")")
want_sparse=$(sum_of "$("$work/probe" sparse "$work/big.bin" 300007)")
want_map=$(sum_of "$("$work/probe" map "$work/big.bin" 4096)")
want_edge=$(sum_of "$("$work/probe" read "$work/edge")")
want_below=$(sum_of "$("$work/probe" read "$work/below")")
want_noise=$(sum_of "$("$work/probe" read "$work/noise")")
want_more=$(sum_of "$("$work/probe" read "$work/edge.more")")
want_few=$(sum_of "$("$work/probe" sparse "$work/blob.bin" 4194304)")
want_all=$(sum_of "$("$work/probe" sparse "$work/blob.bin" 4096)")
[[ -n "$want_big" && -n "$want_sparse" && -n "$want_map" && -n "$want_few" && -n "$want_all" ]] || fail "the host's run of chunkprobe gave no sums"

boot() {
    rm -f "$work/input"
    mkfifo "$work/input"
    : > "$work/serial.txt"
    qemu-system-x86_64 -m 512M -smp 2 -display none -monitor none -no-reboot -cpu max \
        -serial stdio -kernel "$1" < "$work/input" > "$work/serial.txt" 2>&1 &
    qemu_pid=$!
    exec 3> "$work/input"
    marks=0
}
stop() {
    exec 3>&-
    kill "$qemu_pid" 2> /dev/null || true
    wait "$qemu_pid" 2> /dev/null || true
    qemu_pid=
}
output() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
# Whether a line of the output matches $1.
said() { output | to_end grep -a -q -- "$1"; }
# wait_for PATTERN [COUNT [TENTHS]]: COUNT lines of the output that match,
# within TENTHS tenths of a second (1200).
wait_for() {
    local tries=0 want=${2:-1}
    while (( $(output | grep -a -c -- "$1" || true) < want )); do
        tries=$((tries + 1))
        (( tries < ${3:-1200} )) || fail "no \"$1\" on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}
# run COMMAND [TENTHS]: a command typed, and waited for to its end (a mark
# of its own after it: a program in the background may write over the
# prompt).
run() {
    marks=$((marks + 1))
    printf '%s; echo done-%s-$?\r' "$1" "$marks" >&3
    wait_for "^done-$marks-" 1 "${2:-1200}"
}
status_of() { output | sed -n "s/^done-$1-\\([0-9]*\\)\$/\\1/p" | tail -n 1; }
# The last line of the output that begins with $1, and what follows $2 in it.
last() { output | grep -a -- "^$1" | tail -n 1; }
# How many MiB are free now, in `free` (not by $(...): run counts its marks).
free_now() {
    run sysinfo
    free=$(output | sed -n 's/^memory: [0-9]* MiB, \([0-9]*\) free.*/\1/p' | tail -n 1)
    [[ -n "$free" ]] || fail "sysinfo said no free memory"
}
whole_ms() { sed -n "s/.*$1 \\([0-9]*\\)\\.[0-9]* ms.*/\\1/p" <<< "$2"; }

boot "$work/brix.img"
wait_for '^root@brix:[^#]*# $'
free_now
free_start=$free

# The large file's first read, a second program looking at the clock.
printf 'chunkprobe gap 8000 &\r' >&3
run 'chunkprobe read /system/programs/big.bin'
wait_for 'gap: the longest'
line=$(last 'read: ')
[[ "$(sum_of "$line")" == "$want_big" ]] || fail "the large file read otherwise than on the host: $line"
first=$(whole_ms 'first byte after' "$line")
[[ -n "$first" ]] && (( first < 1000 )) || fail "the large file's first byte took $first ms"
gap=$(whole_ms 'the longest' "$(output | grep -a 'gap: the longest' | tail -n 1)")
[[ -n "$gap" ]] && (( gap < 1000 )) || fail "a second program stood still for $gap ms while the large file was read"
echo "ok   a packed file of 48 MiB: its first byte after $first ms, every byte as on the host, a second program never still for more than $gap ms"

free_now
free_read=$free
cost=$((free_start - free_read))
(( cost > 20 && cost < 42 )) || fail "reading 48 MiB packed into 15 cost $cost MiB (the unpacked chunks less the pages they were packed in: about 34)"
echo "ok   the read cost $cost MiB of memory: the pages its chunks were packed in are free again"

run 'chunkprobe sparse /system/programs/big.bin 300007'
[[ "$(sum_of "$(last 'sparse: ')")" == "$want_sparse" ]] || fail "one byte in 300007 of the large file: $(last 'sparse: ')"
run 'chunkprobe map /system/programs/big.bin 4096'
[[ "$(sum_of "$(last 'map: ')")" == "$want_map" ]] || fail "the large file mapped: $(last 'map: ')"
free_now
(( free_read - free < 2 )) || fail "reading and mapping the file again cost memory"
run 'chunkprobe read /system/programs/edge'
[[ "$(sum_of "$(last 'read: ')")" == "$want_edge" ]] || fail "the file of 64 KiB: $(last 'read: ')"
run 'chunkprobe read /system/programs/below'
[[ "$(sum_of "$(last 'read: ')")" == "$want_below" ]] || fail "the file of a byte less than 64 KiB: $(last 'read: ')"
run 'chunkprobe read /system/programs/noise'
[[ "$(sum_of "$(last 'read: ')")" == "$want_noise" ]] || fail "the file of noise: $(last 'read: ')"
run 'echo more >> /system/programs/edge'
run 'chunkprobe read /system/programs/edge'
[[ "$(sum_of "$(last 'read: ')")" == "$want_more" ]] || fail "the packed file written to: $(last 'read: ')"
echo "ok   one byte in 300007, a mapping, files at the edge of packing and a packed file written to: as on the host"

# The program that runs from its packed file.
free_now
free_before=$free
run 'chunkprobe time bigprog self 4194304'
[[ "$(sum_of "$(last 'self: ')")" == "$want_few" ]] || fail "the program's blob, five bytes of it: $(last 'self: ')"
started=$(whole_ms 'time:' "$(last 'time: ')")
free_now
free_few=$free
(( free_before - free_few < 6 )) || fail "a program of 16 MiB that touched five chunks cost $((free_before - free_few)) MiB"
run 'bigprog self 4096'
[[ "$(sum_of "$(last 'self: ')")" == "$want_all" ]] || fail "the program's blob, a byte a page: $(last 'self: ')"
free_now
free_all=$free
(( free_few - free_all < 14 )) || fail "the program's 16 MiB packed into 5 cost $((free_few - free_all)) MiB when all were touched"
run 'bigprog self 4096'
[[ "$(sum_of "$(last 'self: ')")" == "$want_all" ]] || fail "the program's blob a second time: $(last 'self: ')"
free_now
(( free_all - free < 2 )) || fail "the program's second run cost memory"
echo "ok   a program of 16 MiB runs from its packed file: started and five chunks touched in $started ms for $((free_before - free_few)) MiB, all of it for $((free_few - free_all)) more"

# brix-image in brixOS: of the same files (the kernel and the large file
# read from their packed files) the image the host makes.
small=("flux=FROM/flux" "chunkprobe=FROM/chunkprobe" "below=FROM/below" "noise=FROM/noise" "big.bin=FROM/big.bin")
"$work/brix-image" "$work/kernel" "$work/small.img" "${small[@]//FROM/$work}"
want_image=$("$work/sha256sum.host" "$work/small.img")
want_image=${want_image%% *}
(( ${#want_image} == 64 )) || fail "the host's sha256sum gave no sum"
run "brix-image /system/programs/kernel /temporary/small.img ${small[*]//FROM//system/programs}" 6000
[[ "$(status_of "$marks")" == 0 ]] || fail "brix-image in brixOS failed"
run 'sha256sum /temporary/small.img' 3000
said "^$want_image " || fail "the image brix-image made in brixOS is not the one the host makes of the same files"
echo "ok   brix-image in brixOS makes of the same files the host's image, byte for byte ($(stat -c %s "$work/small.img") bytes)"
stop

# The damaged image.
boot "$work/bad.img"
wait_for '^root@brix:[^#]*# $'
run 'chunkprobe read /system/programs/edge'
[[ "$(sum_of "$(last 'read: ')")" == "$want_edge" ]] || fail "a packed file after --add: $(last 'read: ')"
run 'chunkprobe read /system/programs/big.bin'
said "^chunkprobe: read error at byte $((5 * CHUNK))\$" || fail "the read of the damaged file did not fail at chunk 5"
said '^archive: big.bin: chunk 5 is damaged' || fail "the kernel's log does not name the damaged chunk"
run 'chunkprobe sparse /system/programs/big.bin 300007'
said "^chunkprobe: read error at byte $((5 * 300007))\$" || fail "one byte in 300007 of the damaged file did not fail in chunk 5"
run 'chunkprobe map /system/programs/big.bin 4096'
said '^chunkprobe: cannot map the file$' || fail "the damaged file was mapped"
run 'bigprog self 4194304'
[[ "$(sum_of "$(last 'self: ')")" == "$want_few" ]] || fail "the damaged program, where it is whole: $(last 'self: ')"
selfs=$(output | grep -a -c '^self: ' || true)
run 'bigprog self 4096'
(( $(output | grep -a -c '^self: ' || true) == selfs )) || fail "the damaged program ran through its damaged chunk"
[[ "$(status_of "$marks")" != 0 ]] || fail "the damaged program ended well"
said '^archive: bigprog: chunk 9 is damaged' || fail "the kernel's log does not name the program's damaged chunk"
run 'chunkprobe read /system/programs/below'
[[ "$(sum_of "$(last 'read: ')")" == "$want_below" ]] || fail "after the damaged reads: $(last 'read: ')"
(( $(output | grep -a -c 'is damaged') == 2 )) || fail "a damaged chunk is said more than once, or another is"
stop
echo "ok   a damaged chunk: the read fails there, the log names it, the program that touches it ends, the rest goes on"
echo "ok   brixOS's packed files in chunks"
