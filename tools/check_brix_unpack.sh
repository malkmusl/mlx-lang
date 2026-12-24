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
# - on four processors, three times over: six threads read the large file
#   at the same time, by pread and through mappings of their own, and four
#   threads the program's blob while the process branches twice, each at a
#   chunk nobody has yet: every one of them reads the file's bytes;
# - processes killed wherever they are, forty-eight of them reading the
#   large file and as many touching the program's blob: the chunks are
#   there after it, all of them, and the memory is what one read costs;
# - the calls that need many chunks at once unpack them on their way out
#   too: a file cut to a fifth (ftruncate) costs that fifth, one is cloned
#   (FICLONE), and one goes onto a disk with a snapshot of its directory,
#   and a second program runs meanwhile; the host reads the disk;
# - memory runs out in the middle of a read and of the program: they end
#   with an error, and with the memory back both read as on the host;
# - a damaged chunk (a bit of its packed bytes turned over in the image):
#   the read fails there with an error and the kernel's log names the file
#   and the chunk, the bytes before it read, a mapping of the file fails,
#   a copy of it (cp, FICLONE) and a write to it fail and change nothing, cut
#   before the chunk it is whole, a program whose chunk is damaged ends
#   when it touches it and runs when it does not; and the system goes on;
# - an archive whose records and tables lie: a file on another's bytes is
#   read and nothing of the two given back, a size a byte too large or too
#   small damages the last chunk, a table that is none and a size of 2^64
#   less one fail every read, an offset or packed bytes past the archive's
#   end give a file of no bytes; brix-image --add refuses each of them and
#   a count of files past the end.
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
for name in cat cp mv ln mkdir sync; do "$compiler" --quiet $brix "projects/coreutils/$name/main.mlx" -o "$work/$name"; done
"$compiler" --quiet $brix projects/brix/tools/brixfs/main.mlx -o "$work/brixfs"
"$compiler" --quiet projects/brix/tools/brixfs/main.mlx -o "$work/brixfs.host"
"$compiler" --quiet $brix projects/brix/tools/snapshot/main.mlx -o "$work/snapshot"

# The files: 192 chunks and 777 bytes; a program with a blob of 64 chunks
# and 5 bytes as a segment of its own; 64 KiB exactly and a byte less;
# noise, which does not pack; a second large file for the disk.
CHUNK=262144
"$work/probe" make "$work/big.bin" $((192 * CHUNK + 777))
"$work/probe" make "$work/blob.bin" $((64 * CHUNK + 5))
"$work/probe" graft "$work/chunkprobe" "$work/bigprog" "$work/blob.bin"
head -c 65536 "$work/big.bin" > "$work/edge"
head -c 65535 "$work/big.bin" > "$work/below"
head -c 300000 /dev/urandom > "$work/noise"
"$work/probe" make "$work/moved.bin" $((100 * CHUNK + 99))
head -c 10000001 "$work/big.bin" > "$work/big.cut"
head -c 1300000 "$work/big.bin" > "$work/big.short"
{ cat "$work/edge"; echo more; } > "$work/edge.more"
(( $(stat -c %s "$work/noise") == 300000 )) || fail "the noise file is not 300000 bytes"

files=("flux=$work/flux" "sysinfo=$work/sysinfo" "chunkprobe=$work/chunkprobe" "bigprog=$work/bigprog" "big.bin=$work/big.bin" "edge=$work/edge" "below=$work/below" "noise=$work/noise"
    "brix-image=$work/brix-image.brix" "sha256sum=$work/sha256sum" "kernel=$work/kernel" "moved.bin=$work/moved.bin"
    "cat=$work/cat" "cp=$work/cp" "mv=$work/mv" "ln=$work/ln" "mkdir=$work/mkdir" "sync=$work/sync" "brixfs=$work/brixfs" "snapshot=$work/snapshot")
"$work/brix-image" "$work/kernel" "$work/brix.img" "${files[@]}"
"$work/brix-image" "$work/kernel" "$work/again.img" "${files[@]}"
cmp -s "$work/brix.img" "$work/again.img" || fail "the same files gave another image the second time"
rm -f "$work/again.img"
grep -q -a 'BRIXFS03' "$work/brix.img" || fail "the image's archive is not BRIXFS03"
# (Packed: the image is smaller than the large file and the program.)
image_size=$(stat -c %s "$work/brix.img")
(( image_size < 54 * 1024 * 1024 )) || fail "the image is $image_size bytes: the large files are not packed"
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

# The image that lies (one lie a file), and what --add says to each lie.
cp "$work/brix.img" "$work/evil.img"
lie() {
    cp "$work/brix.img" "$work/lie.img"
    "$work/probe" "${@:1:1}" "$work/lie.img" "${@:2}" || fail "chunkprobe $* on the image"
    [[ -n "${only_add:-}" ]] || "$work/probe" "${@:1:1}" "$work/evil.img" "${@:2}" || fail "chunkprobe $* on the image that lies"
}
refused() {
    local status=0
    "$work/brix-image" --add "$work/lie.img" "$work/out.img" > "$work/said" 2>&1 || status=$?
    (( status == 1 )) && grep -q 'the image to add to' "$work/said" || fail "brix-image --add to an image with $1: status $status, $(cat "$work/said")"
}
kernel_size=$(stat -c %s "$work/kernel")
kernel_last=$(((kernel_size - 1) / CHUNK))
lie record below 0 TO+big.bin
lie record moved.bin 1 $((100 * CHUNK + 100))
lie record kernel 1 $((kernel_size - 1))
lie table brix-image 1 4294967295; refused "a table that is none"
lie record noise 0 18446744073709551000; refused "an offset of 2^64"
lie record sha256sum 1 18446744073709551615; refused "a packed file of 2^64 bytes"
lie record edge 2 99999999999; refused "packed bytes past its end"
only_add=1
lie record noise 1 18446744073709551615; refused "a stored file of 2^64 bytes"
lie record edge 3 1099511627776; refused "a count of 2^40"
lie record edge 3 100000; refused "a count of 100000"
only_add=
want_other=$(sed -n 's/.*sum \([0-9a-f]*\)$/\1/p' <<< "$("$work/probe" extract "$work/evil.img" below "$work/extracted" && "$work/probe" read "$work/extracted")")
[[ -n "$want_other" ]] || fail "the file on another's bytes is not read on the host"
rm -f "$work/lie.img" "$work/out.img"
echo "ok   brix-image --add refuses an archive whose records or tables lie"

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
want_cut=$(sum_of "$("$work/probe" read "$work/big.cut")")
want_short=$(sum_of "$("$work/probe" read "$work/big.short")")
want_moved=$(sum_of "$("$work/probe" read "$work/moved.bin")")
[[ -n "$want_big" && -n "$want_sparse" && -n "$want_map" && -n "$want_few" && -n "$want_all" && -n "$want_cut" && -n "$want_short" && -n "$want_moved" ]] || fail "the host's run of chunkprobe gave no sums"

# boot IMAGE PROCESSORS [QEMU'S OPTION...]
boot() {
    rm -f "$work/input"
    mkfifo "$work/input"
    : > "$work/serial.txt"
    qemu-system-x86_64 -m 512M -smp "$2" -display none -monitor none -no-reboot -cpu max \
        -serial stdio -kernel "$1" "${@:3}" < "$work/input" > "$work/serial.txt" 2>&1 &
    qemu_pid=$!
    exec 3> "$work/input"
    marks=0
    wait_for '^root@brix:[^#]*# $'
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

boot "$work/brix.img" 2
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

# Four processors, everybody at the same chunks. (A line of a branch may
# come after another's text: both write to the one terminal.)
sums() { output | grep -a -o -- "$1[^,]*sum [0-9a-f]*" | grep -c -- "sum $2\$" || true; }
for round in 1 2 3; do
    boot "$work/brix.img" 4
    free_now
    free_start=$free
    run 'chunkprobe race /system/programs/big.bin 6'
    [[ "$(status_of "$marks")" == 0 && "$(sum_of "$(last 'race: ')")" == "$want_map" ]] || fail "six threads at the large file: $(last 'race: ')"
    run 'bigprog own 4'
    [[ "$(status_of "$marks")" == 0 && "$(sum_of "$(last 'race: ')")" == "$want_all" ]] || fail "four threads at the program's blob: $(last 'race: ')"
    (( $(sums 'branch: ' "$want_all") == 2 )) || fail "a branch of the program read its blob otherwise"
    run 'chunkprobe read /system/programs/big.bin'
    [[ "$(sum_of "$(last 'read: ')")" == "$want_big" ]] || fail "the large file after the threads: $(last 'read: ')"
    free_now
    (( free_start - free > 30 && free_start - free < 58 )) || fail "the large file and the program cost $((free_start - free)) MiB on four processors (64 unpacked, less 20 packed)"
    stop
done
echo "ok   four processors, three times: threads and branches at the same chunks at the same time all read the files' bytes, for $((free_start - free)) MiB"

# Killed on their way.
boot "$work/brix.img" 4
free_now
free_start=$free
run 'chunkprobe storm 12 chunkprobe read /system/programs/big.bin'
run 'chunkprobe storm 12 bigprog self 4096'
said '^storm: [1-9][0-9]* of 48 killed on their way' || fail "the storm killed nobody: $(last 'storm: ')"
run 'chunkprobe read /system/programs/big.bin'
[[ "$(sum_of "$(last 'read: ')")" == "$want_big" ]] || fail "the large file after its readers were killed: $(last 'read: ')"
run 'bigprog self 4096'
[[ "$(sum_of "$(last 'self: ')")" == "$want_all" ]] || fail "the program after others of it were killed: $(last 'self: ')"
free_now
(( free_start - free > 30 && free_start - free < 58 )) || fail "after the storm the two files cost $((free_start - free)) MiB"
stop
echo "ok   readers and programs killed while their chunks were unpacked: the files read as before, for $((free_start - free)) MiB"

# Calls that need many chunks; a disk of 256 MiB.
truncate -s 256M "$work/disk.img"
boot "$work/brix.img" 4 -drive "file=$work/disk.img,format=raw,if=virtio"
free_now
free_start=$free
printf 'chunkprobe gap 6000 &\r' >&3
run 'chunkprobe cut /system/programs/big.bin 10000001'
[[ "$(status_of "$marks")" == 0 ]] || fail "the packed file was not cut"
run 'chunkprobe read /system/programs/big.bin'
[[ "$(sum_of "$(last 'read: ')")" == "$want_cut" ]] || fail "the packed file cut to 10000001 bytes: $(last 'read: ')"
free_now
(( free_start - free < 16 )) || fail "cutting the packed file to 10 MB cost $((free_start - free)) MiB: more than those were unpacked"
cost=$((free_start - free))
run 'chunkprobe clone /system/programs/bigprog /temporary/clone && chunkprobe read /temporary/clone'
[[ "$(sum_of "$(last 'read: ')")" == "$(sum_of "$("$work/probe" read "$work/bigprog")")" ]] || fail "the clone of the packed program: $(last 'read: ')"
wait_for 'gap: the longest'
gap=$(whole_ms 'the longest' "$(output | grep -a 'gap: the longest' | tail -n 1)")
(( gap < 1000 )) || fail "a second program stood still for $gap ms while a file was cut and one cloned"
run 'brixfs format /devices/disk0'
[[ "$(status_of "$marks")" == 0 ]] || fail "the disk was not formatted"
printf 'chunkprobe gap 6000 &\r' >&3
run 'mkdir /temporary/tree && ln /system/programs/moved.bin /temporary/tree/moved.bin && snapshot /temporary/tree /volumes/disk0/tree'
[[ "$(status_of "$marks")" == 0 ]] || fail "no snapshot of a directory with a packed file on the disk"
wait_for 'gap: the longest' 2
taking=$(whole_ms 'the longest' "$(output | grep -a 'gap: the longest' | tail -n 1)")
(( taking < 1000 )) || fail "a second program stood still for $taking ms while a snapshot with a packed file of 25 MiB was made on the disk"
run 'chunkprobe read /volumes/disk0/tree/moved.bin'
[[ "$(sum_of "$(last 'read: ')")" == "$want_moved" ]] || fail "the packed file in the snapshot on the disk: $(last 'read: ')"
# (A name in the memory's tree does not go to a disk: refused, and what
# the disk has under the new name stays.)
run 'echo kept > /volumes/disk0/there; mv /system/programs/edge /volumes/disk0/there'
[[ "$(status_of "$marks")" != 0 ]] || fail "a file of the memory's tree was renamed onto the disk"
run 'echo there-$(cat /volumes/disk0/there); sync' 3000
said '^there-kept$' || fail "the rename that was refused took what the disk had there"
stop
"$work/brixfs.host" cat "$work/disk.img" tree/moved.bin > "$work/extracted"
cmp -s "$work/extracted" "$work/moved.bin" || fail "the disk's snapshot holds another file than the packed one"
echo "ok   a packed file cut to a fifth ($cost MiB of memory), one cloned, one in a snapshot on a disk: right, a second program never still for more than $((gap > taking ? gap : taking)) ms"

# Memory that ends in the middle.
boot "$work/brix.img" 2
free_now
free_start=$free
run 'chunkprobe tight 12 chunkprobe read /system/programs/big.bin'
said '^chunkprobe: read error at byte [0-9]*$' || fail "a read of 48 MiB with 12 free did not fail: $(last 'tight: ')"
run 'chunkprobe tight 3 bigprog self 4096'
[[ "$(last 'tight: ')" == *", status "* && "$(last 'tight: ')" != *", status 0" ]] || fail "a program of 16 MiB with 3 free did not end: $(last 'tight: ')"
run 'chunkprobe read /system/programs/big.bin'
[[ "$(sum_of "$(last 'read: ')")" == "$want_big" ]] || fail "the large file once there was memory again: $(last 'read: ')"
run 'bigprog self 4096'
[[ "$(sum_of "$(last 'self: ')")" == "$want_all" ]] || fail "the program once there was memory again: $(last 'self: ')"
if said 'is damaged'; then fail "chunks there was no memory for are called damaged"; fi
free_now
(( free_start - free > 30 && free_start - free < 58 )) || fail "after the memory was out the two files cost $((free_start - free)) MiB"
stop
echo "ok   memory out in the middle of a read and of a program: errors, then with memory both as on the host"

# The damaged image.
boot "$work/bad.img" 2
run 'chunkprobe read /system/programs/edge'
[[ "$(sum_of "$(last 'read: ')")" == "$want_edge" ]] || fail "a packed file after --add: $(last 'read: ')"
run 'chunkprobe read /system/programs/big.bin'
said "^chunkprobe: read error at byte $((5 * CHUNK))\$" || fail "the read of the damaged file did not fail at chunk 5"
said '^archive: big.bin: chunk 5 is damaged' || fail "the kernel's log does not name the damaged chunk"
run 'chunkprobe sparse /system/programs/big.bin 300007'
said "^chunkprobe: read error at byte $((5 * 300007))\$" || fail "one byte in 300007 of the damaged file did not fail in chunk 5"
run 'chunkprobe map /system/programs/big.bin 4096'
said '^chunkprobe: cannot map the file$' || fail "the damaged file was mapped"
run 'cp /system/programs/big.bin /temporary/copied'
[[ "$(status_of "$marks")" != 0 ]] || fail "cp of the damaged file said that it copied it"
run 'echo kept > /temporary/target; chunkprobe clone /system/programs/big.bin /temporary/target'
[[ "$(status_of "$marks")" != 0 ]] && said '^chunkprobe: no clone: 5$' || fail "a clone of the damaged file did not fail as a damaged one: $(last 'chunkprobe: ')"
run 'echo of-$(cat /temporary/target)'
said '^of-kept$' || fail "the clone that failed emptied its target"
run 'chunkprobe append /system/programs/big.bin more'
said '^chunkprobe: not written: 5$' || fail "a write to the damaged file did not fail as one to a damaged one: $(last 'chunkprobe: ')"
run 'chunkprobe cut /system/programs/big.bin 1300000; chunkprobe read /system/programs/big.bin'
[[ "$(sum_of "$(last 'read: ')")" == "$want_short" ]] || fail "the damaged file cut before its damaged chunk: $(last 'read: ')"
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

# The image that lies.
boot "$work/evil.img" 2
free_now
free_start=$free
run 'chunkprobe read /system/programs/big.bin'
[[ "$(sum_of "$(last 'read: ')")" == "$want_big" ]] || fail "a packed file whose bytes another record names too: $(last 'read: ')"
free_now
(( free_start - free > 44 )) || fail "pages another file's bytes are in were given back: the read cost $((free_start - free)) MiB"
run 'chunkprobe read /system/programs/below'
[[ "$(sum_of "$(last 'read: ')")" == "$want_other" ]] || fail "the file on the packed one's bytes: $(last 'read: ')"
run 'chunkprobe read /system/programs/moved.bin'
said "^chunkprobe: read error at byte $((100 * CHUNK))\$" && said '^archive: moved.bin: chunk 100 is damaged' || fail "a chunk that unpacks to a byte less than its file's size: $(last 'read: ')"
run 'chunkprobe read /system/programs/kernel'
said "^chunkprobe: read error at byte $((kernel_last * CHUNK))\$" && said "^archive: kernel: chunk $kernel_last is damaged" || fail "a chunk that unpacks to a byte more: $(last 'read: ')"
refusals=0
for name in brix-image sha256sum; do
    run "chunkprobe read /system/programs/$name"
    refusals=$((refusals + 1))
    (( $(output | grep -a -c '^chunkprobe: read error at byte 0$' || true) == refusals )) || fail "$name, whose table of chunks is none, was read: $(last 'read: ')"
    said "^archive: $name: its table of chunks is damaged" || fail "the kernel's log does not name $name's table"
    run "chunkprobe map /system/programs/$name 4096"
    [[ "$(status_of "$marks")" != 0 ]] || fail "$name, whose table of chunks is none, was mapped"
    run "chunkprobe append /system/programs/$name more"
    [[ "$(status_of "$marks")" != 0 ]] || fail "$name, whose table of chunks is none, was written to"
    run "$name"
    [[ "$(status_of "$marks")" != 0 ]] || fail "$name, whose table of chunks is none, was started"
done
for name in noise edge; do
    run "chunkprobe read /system/programs/$name"
    [[ "$(last 'read: ')" == *" all 0 bytes "* ]] || fail "$name, whose record leaves the archive, has bytes: $(last 'read: ')"
done
run 'bigprog self 4096'
[[ "$(sum_of "$(last 'self: ')")" == "$want_all" ]] || fail "after the lies: $(last 'self: ')"
stop
echo "ok   an archive whose records and tables lie: errors and lines in the log, nothing given back that another file reads, the rest goes on"
echo "ok   brixOS's packed files in chunks"
