#!/usr/bin/env bash
# Voyager on brixOS in QEMU, with screenshots (projects/webkit/PORT.md,
# "On brixOS"): the build's boot image (mlx-out/bin/brix/brix.img) boots
# to the desktop, kepler as the screen service (desktop.service enabled,
# the login disabled, its log on the serial line), and Voyager linked for
# brixOS starts on the CPU compositor (QEMU has no card of ours), with
# VOYAGER_TRACE and MLX_NETWORK_TRACE (each request, the page's end and
# its console's messages, "CONSOLE ...", on the serial line) and
# JSC_usePollingTraps (VMTraps by polling: JavaScriptCore stops its
# thread without a signal), and opens URL.
#
# Where the image carries Voyager.app whole (the build's brix.img does
# where WebKit's tree is: /system/share/apps/Voyager.app with voyager,
# its libraries in lib/ and cldr.dat in share/), Voyager starts from
# there as a user starts it, no disk needed: Super opens the launcher,
# "voyager" is typed and Enter starts the bundle's program
# (projects/desktop/shared/apps.mlx), the desktop's environment carrying
# the settings above (desktop.service's env lines, MLX_COMPOSITING=cpu);
# when its start page (voyager://about) is up, Ctrl+L and URL typed into
# its address bar and Enter open the page. BRIX_VOYAGER_DISK, or an image
# without Voyager.app (brix-lean.img), starts it from the serial shell
# from the disk of tools/brix_voyager_disk.sh instead
# (/volumes/disk0/voyager, its libraries through $ORIGIN/lib,
# --no-gpu-compositing), with URL on its command line. The screen is
# dumped through QEMU's monitor as PNG every few minutes, when the trace
# says the page loaded (or failed), and a while after that; a crash
# report of Voyager's ends the wait.
#
# The guest reaches the site directly (QEMU's user network). Where TLS
# is intercepted on the way, the interceptor's CA must be in the guest's
# trust store: the image is copied with brix-image --add, its
# settings/certificates being projects/brix/settings/certificates and the
# PEM file $BRIX_EXTRA_CA_FILE (default $SSL_CERT_FILE) after it. That
# copy lives in a temporary directory (TMPDIR) for the run and is
# deleted with it; nothing of it goes into the output directory. A disk
# is used with QEMU's snapshot=on: the run's writes (the profile, the
# cache) are dropped, and the disk stays as it was made.
#
#   tools/brix_voyager_shots.sh [OUTDIR [URL]]
#
# OUTDIR (default mlx-out/shots/voyager-brix) gets 00-desktop.png, from
# the image's Voyager.app launcher.png (the launcher with "voyager"
# typed) and started.png (Voyager's start page), NN-MMm.png (every
# BRIX_VOYAGER_EVERY minutes, default 5), loaded.png and final.png, for a
# page that loaded scrolled.png (twelve lines further down: Down on QEMU's
# keyboard, which kepler gives Voyager, WebKit's 40 pixels a line; GitHub's
# narrow layout has a repository's files under its About), serial.txt (the
# serial line: the desktop's log, Voyager's trace, a crash report),
# klog.txt (the kernel's log at the end) and, after a crash, frames.txt
# (the report's frames in the stripped program named from its twin in
# mlx-out/webkit/brix/symbols). URL defaults to
# https://github.com/malkmusl/mlx-lang. Also:
#   BRIX_VOYAGER_DISK     Voyager from this disk (made or brought up to
#                         date first by brix_voyager_disk.sh;
#                         mlx-out/brix/voyager-disk.img for an image
#                         without Voyager.app), not from the image
#   BRIX_VOYAGER_IMAGE    the boot image (mlx-out/bin/brix/brix.img)
#   BRIX_VOYAGER_TIMEOUT  minutes to wait for the page (60)
#   BRIX_VOYAGER_SETTLE   seconds from the page's end to the last shot (120)
#   BRIX_VOYAGER_MEMORY   QEMU's -m (6G: the program's 690 MB are read or
#                         unpacked into memory and its segments copied)
#   BRIX_VOYAGER_SMP      processors (4)
#   BRIX_VOYAGER_CPU      QEMU's -cpu (max). brixOS's kernel turns on
#                         AVX's state where CPUID says XSAVE (CR4.OSXSAVE,
#                         XCR0) and keeps each thread's YMM registers, so
#                         JavaScriptCore's JIT may use AVX (YARR's SIMD
#                         searches look at CPUID's AVX bit alone).
#                         max,-avx,-avx2,-fma,-f16c is a CPU without AVX
#   BRIX_VOYAGER_SIZE     the window from the disk (1000x680, on the
#                         1024x768 desktop; from the launcher Voyager
#                         takes its own)
#   BRIX_VOYAGER_ENV      more NAME=VALUE words for Voyager's environment
#   BRIX_VOYAGER_LIBRARIES  a directory of libraries (files named by their
#                         sonames) to use over the disk's: they go into the
#                         image's /system/share/voyager/lib and are copied
#                         over /volumes/disk0/voyager/lib before Voyager
#                         starts (into the snapshot: the disk stays as it
#                         was made), to try a library without a new disk
#                         (with the disk only)
# QEMU without KVM is slow: loading Voyager takes a minute or more (the
# kernel unpacks the image's 690 MB in about 15 s), a page more.
# Exits 0 when the page loaded and Voyager still ran at the last shot,
# 1 otherwise (the shots are written either way).
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
out=${1:-mlx-out/shots/voyager-brix}
url=${2:-https://github.com/malkmusl/mlx-lang}
image=${BRIX_VOYAGER_IMAGE:-mlx-out/bin/brix/brix.img}
disk=${BRIX_VOYAGER_DISK:-}
extra_ca=${BRIX_EXTRA_CA_FILE:-${SSL_CERT_FILE:-}}
timeout_minutes=${BRIX_VOYAGER_TIMEOUT:-60}
every_minutes=${BRIX_VOYAGER_EVERY:-5}
settle=${BRIX_VOYAGER_SETTLE:-120}
memory=${BRIX_VOYAGER_MEMORY:-6G}
smp=${BRIX_VOYAGER_SMP:-4}
cpu=${BRIX_VOYAGER_CPU:-max}
size=${BRIX_VOYAGER_SIZE:-1000x680}
symbols=mlx-out/webkit/brix/symbols/voyager

for tool in qemu-system-x86_64 python3; do
    command -v "$tool" > /dev/null || { echo "FAIL no $tool" >&2; exit 1; }
done
[[ $url != *"'"* ]] || { echo "FAIL a URL with a quote in it" >&2; exit 1; }
[[ -f $image ]] || { echo "FAIL no boot image at $image (./mlx build brix)" >&2; exit 1; }
[[ -x mlx-out/bin/brix-image ]] || { echo "FAIL no mlx-out/bin/brix-image (./mlx build brix)" >&2; exit 1; }
if [[ -n $extra_ca && ! -r $extra_ca ]]; then
    echo "FAIL the extra CA file $extra_ca cannot be read" >&2
    exit 1
fi
# Voyager from the image's Voyager.app, or from a disk: the one named,
# made or brought up to date (nothing to do while it is).
if [[ -z $disk ]] && LC_ALL=C grep -qaF 'share/apps/Voyager.app/voyager' "$image"; then
    source=image
else
    source=disk
    disk=${disk:-mlx-out/brix/voyager-disk.img}
    tools/brix_voyager_disk.sh --no-build "$disk"
fi

mkdir -p "$out"
work=$(mktemp -d)
qemu_pid=
cleanup() {
    exec 3>&- 2> /dev/null || true
    [[ -n "$qemu_pid" ]] && kill "$qemu_pid" 2> /dev/null || true
    [[ -n "$qemu_pid" ]] && wait "$qemu_pid" 2> /dev/null || true
    # The image with the extra CA goes with the rest.
    rm -rf -- "$work"
}
trap cleanup EXIT
# The serial line with the line editor's redraws taken out.
output() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
keep_serial() { [[ -f "$work/serial.txt" ]] && output > "$out/serial.txt" || true; }
fail() { echo "FAIL $1" >&2; keep_serial; output 2> /dev/null | tail -n 30 >&2 || true; exit 1; }

# The trust store, the services and Voyager's start in a copy of the image.
cp projects/brix/settings/certificates "$work/certificates"
if [[ -n $extra_ca ]]; then
    cat "$extra_ca" >> "$work/certificates"
fi
services=projects/brix/settings/init/services
sed -e 's/^exec = kepler$/exec = kepler --verbose/' -e '/^disabled = yes$/d' -e '$a log = console' -e '$a env = MLX_COMPOSITOR_LOG=-' "$services/desktop.service" > "$work/desktop.service"
grep -q '^exec = kepler --verbose$' "$work/desktop.service" || fail "desktop.service is not the shipped one"
if [[ $source == image ]]; then
    # What the launcher's Voyager is started with: the desktop's
    # environment (each word of BRIX_VOYAGER_ENV a line too).
    for word in VOYAGER_TRACE=1 MLX_NETWORK_TRACE=1 JSC_usePollingTraps=true MLX_COMPOSITING=cpu ${BRIX_VOYAGER_ENV:-}; do
        echo "env = $word" >> "$work/desktop.service"
    done
fi
{ cat "$services/login.service"; echo 'disabled = yes'; } > "$work/login.service"
libraries=()
copy=
if [[ -n ${BRIX_VOYAGER_LIBRARIES:-} ]]; then
    [[ $source == disk ]] || fail "BRIX_VOYAGER_LIBRARIES goes with a disk (BRIX_VOYAGER_DISK)"
    for library in "$BRIX_VOYAGER_LIBRARIES"/*.so*; do
        libraries+=("share/voyager/lib/$(basename "$library")=$library")
        copy="$copy /system/share/voyager/lib/$(basename "$library")"
    done
    (( ${#libraries[@]} > 0 )) || fail "no libraries in $BRIX_VOYAGER_LIBRARIES"
    copy="cp$copy /volumes/disk0/voyager/lib/ || exit 1"
fi
start=()
if [[ $source == disk ]]; then
    start=("share/voyager/run=$work/run")
fi
cat > "$work/run" <<EOF
# Voyager from the disk of tools/brix_voyager_disk.sh, on the desktop.
cd /volumes/disk0
$copy
export XDG_RUNTIME_DIR=/temporary WAYLAND_DISPLAY=wayland-mlx XDG_DATA_DIRS=/system/share HOME=/volumes/disk0/home
export VOYAGER_TRACE=1 MLX_NETWORK_TRACE=1 JSC_usePollingTraps=true ${BRIX_VOYAGER_ENV:-}
exec /volumes/disk0/voyager/voyager --no-gpu-compositing --size $size --profile /volumes/disk0/profile '$url'
EOF
mlx-out/bin/brix-image --add "$image" "$work/brix.img" "settings/certificates=$work/certificates" \
    "settings/init/services/desktop.service=$work/desktop.service" "settings/init/services/login.service=$work/login.service" \
    "${start[@]}" "${libraries[@]}" > /dev/null
echo "ok   a copy of $image: the desktop as the screen service, $(grep -c 'BEGIN CERTIFICATE' "$work/certificates") certificates in its trust store, Voyager $(if [[ $source == image ]]; then echo "from its Voyager.app, by the launcher"; else echo "from $disk, by /system/share/voyager/run"; fi)"
(( ${#libraries[@]} == 0 )) || echo "     with ${#libraries[@]} libraries of $BRIX_VOYAGER_LIBRARIES over those of the disk"

# The QEMU monitor on a socket.
monitor() {
    python3 -I - "$work/monitor" "$@" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(sys.argv[1])
s.settimeout(0.5)
def drain():
    try:
        while s.recv(4096): pass
    except socket.timeout:
        pass
drain()
for command in sys.argv[2:]:
    s.sendall((command + "\n").encode())
    time.sleep(0.3)
    drain()
PY
}
# shot NAME: the screen as OUTDIR/NAME.png (QEMU's own PNG; else its
# PPM, converted here).
shot() {
    local file
    file=$(realpath -m "$out/$1.png")
    rm -f "$file"
    monitor "screendump -f png $file"
    for _ in $(seq 1 50); do [[ -s $file ]] && break; sleep 0.1; done
    if [[ ! -s $file ]]; then
        monitor "screendump $work/screen.ppm"
        for _ in $(seq 1 50); do [[ -s $work/screen.ppm ]] && break; sleep 0.1; done
        python3 -I - "$work/screen.ppm" "$file" <<'PY'
import struct, sys, zlib
data = open(sys.argv[1], "rb").read()
magic, size, depth, pixels = data.split(b"\n", 3)
width, height = map(int, size.split())
rows = b"".join(b"\x00" + pixels[y * width * 3:(y + 1) * width * 3] for y in range(height))
def chunk(kind, body): return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xffffffff)
open(sys.argv[2], "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows, 6)) + chunk(b"IEND", b""))
PY
        rm -f "$work/screen.ppm"
    fi
    [[ -s $file ]] && echo "     shot $out/$1.png" || echo "     no shot $1 (the monitor wrote nothing)"
}

rm -f "$work/input"
mkfifo "$work/input"
: > "$work/serial.txt"
drive=()
[[ $source == disk ]] && drive=(-drive "file=$disk,format=raw,if=virtio,snapshot=on")
qemu-system-x86_64 -m "$memory" -smp "$smp" -accel tcg,thread=multi -cpu "$cpu" -vga std -display none \
    -monitor "unix:$work/monitor,server,nowait" -no-reboot -serial stdio \
    -kernel "$work/brix.img" -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
    "${drive[@]}" < "$work/input" > "$work/serial.txt" 2>&1 &
qemu_pid=$!
exec 3> "$work/input"
# wait_for PATTERN [COUNT [TENTHS]]: COUNT lines matching PATTERN within
# TENTHS tenths of a second (a minute unless given).
wait_for() {
    local tries=0 want=${2:-1} most=${3:-600}
    while (( $(output | grep -c -- "$1" || true) < want )); do
        (( tries++ < most )) || fail "no \"$1\" (x$want) on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}
for _ in $(seq 1 100); do [[ -S $work/monitor ]] && break; sleep 0.1; done
booted=$SECONDS
wait_for '^brixOS: net0 is 10.0.2.15, gateway 10.0.2.2, name server 10.0.2.3 (DHCP)$' 1 3000
[[ $source == image ]] || wait_for '^brixOS: /devices/disk0, ' 1 3000
wait_for '^root@brix:[^#]*# ' 1 3000
wait_for '^layer: horizon ' 1 6000
sleep 5
echo "ok   brixOS is up with the desktop ($(( SECONDS - booted )) s): net0 by DHCP,$([[ $source == image ]] || echo " the disk,") the serial shell, kepler with its top bar"
shot 00-desktop

# keys TEXT: TEXT typed on QEMU's keyboard (a URL's characters).
keys() {
    local text=$1 names=() c i
    for (( i = 0; i < ${#text}; i++ )); do
        c=${text:i:1}
        case $c in
            [a-z0-9]) names+=("sendkey $c") ;;
            [A-Z]) names+=("sendkey shift-${c,,}") ;;
            .) names+=("sendkey dot") ;;
            /) names+=("sendkey slash") ;;
            :) names+=("sendkey shift-semicolon") ;;
            -) names+=("sendkey minus") ;;
            _) names+=("sendkey shift-minus") ;;
            =) names+=("sendkey equal") ;;
            \?) names+=("sendkey shift-slash") ;;
            \&) names+=("sendkey shift-7") ;;
            %) names+=("sendkey shift-5") ;;
            \#) names+=("sendkey shift-3") ;;
            +) names+=("sendkey shift-equal") ;;
            *) fail "no key for \"$c\" in the URL" ;;
        esac
    done
    monitor "${names[@]}"
}
if [[ $source == image ]]; then
    # As a user starts it: the launcher (Super), its name, Enter; then
    # the URL in its address bar (Ctrl+L) once its start page is up.
    monitor "sendkey meta_l"
    sleep 5
    keys voyager
    sleep 5
    shot launcher
    monitor "sendkey ret"
    started=$SECONDS
    echo "ok   Voyager started from the launcher (Super, \"voyager\", Enter): /system/share/apps/Voyager.app/voyager"
    wait_for '^voyager: tab [0-9]* loaded: voyager://about' 1 18000
    echo "ok   its start page is up ($(( SECONDS - started )) s; $(output | grep -o 'vfs: share/apps/Voyager.app/voyager unpacked .*' | to_end head -n 1))"
    sleep 10
    shot started
    monitor "sendkey ctrl-l"
    sleep 2
    keys "$url"
    monitor "sendkey ret"
    echo "ok   $url typed into its address bar"
else
    printf 'flux /system/share/voyager/run &\r' >&3
    started=$SECONDS
    echo "ok   Voyager started from the serial shell: $url"
fi
# The wait: the page's end, a crash, QEMU's end or the time.
state=timeout
shots=1
next=$(( started + every_minutes * 60 ))
seen=0
while (( SECONDS - started < timeout_minutes * 60 )); do
    if ! kill -0 "$qemu_pid" 2> /dev/null; then state=qemu; break; fi
    text=$(output)
    if grep 'voyager: tab [0-9]* loaded: ' <<< "$text" | to_end grep -qv 'loaded: voyager:'; then state=loaded; break; fi
    if grep -q 'voyager: tab [0-9]* failed: ' <<< "$text"; then state=failed; break; fi
    if grep -qE 'voyager: (crashed|failed): |voyager: the page has no main frame|voyager: .* is no URL' <<< "$text"; then state=crashed; break; fi
    # Progress: the trace's lines so far.
    lines=$(grep -c '^voyager: \|status [0-9][0-9][0-9]' <<< "$text" || true)
    if (( lines != seen )); then
        seen=$lines
        echo "     $(( (SECONDS - started) / 60 ))m: $(grep '^voyager: \|status [0-9][0-9][0-9]' <<< "$text" | tail -n 1 | cut -c1-160)"
    fi
    if (( SECONDS >= next )); then
        shot "$(printf '%02d-%02dm' "$shots" $(( (SECONDS - started) / 60 )))"
        shots=$(( shots + 1 ))
        next=$(( next + every_minutes * 60 ))
    fi
    sleep 2
done
minutes=$(( (SECONDS - started) / 60 ))
case $state in
    loaded)
        echo "ok   $(output | grep -o 'voyager: tab [0-9]* loaded: .*' | grep -v 'loaded: voyager:' | to_end head -n 1) ($minutes min)"
        shot loaded
        sleep "$settle"
        # (A crash while the page settles fails the run too.)
        if (( $(output | grep -cE 'voyager: (crashed|failed): ' || true) > 0 )); then
            echo "FAIL Voyager ended after the page loaded: $(output | grep -oE 'voyager: (crashed|failed): .*' | to_end head -n 1)"
            state=ended
        fi
        ;;
    failed) echo "FAIL $(output | grep -o 'voyager: tab [0-9]* failed: .*' | to_end head -n 1) ($minutes min)" ;;
    crashed)
        sleep 15
        echo "FAIL Voyager ended ($minutes min): $(output | grep -oE 'voyager: (crashed|failed): .*|voyager: the page has no main frame|voyager: .* is no URL' | to_end head -n 1)"
        ;;
    qemu) echo "FAIL QEMU ended ($minutes min)" ;;
    timeout) echo "FAIL no end of the page in $timeout_minutes minutes" ;;
esac
if kill -0 "$qemu_pid" 2> /dev/null; then
    shot final
    if [[ $state == loaded ]]; then
        keys=()
        for _ in $(seq 1 12); do keys+=("sendkey down"); done
        monitor "${keys[@]}"
        sleep 30
        shot scrolled
    fi
    # The kernel's log: what the run did through the Linux layer.
    printf 'echo @@ klog; cat /devices/klog; echo @@ klog ended\r' >&3
    for _ in $(seq 1 600); do (( $(output | grep -c '^@@ klog ended$' || true) > 0 )) && break; sleep 0.1; done
    output | sed -n '/^@@ klog$/,/^@@ klog ended$/p' | sed '1d;$d' > "$out/klog.txt"
    calls=$(grep -E '^linux call: (voyager|libmlxc\.so\.1|flux) ' "$out/klog.txt" | sort | uniq -c | sort -rn | to_end head -n 20 || true)
    if [[ -n $calls ]]; then
        echo "     the Linux layer was called:"
        echo "$calls" | sed 's/^/       /'
    else
        echo "ok   no call of the Linux layer from voyager, mlxlibc or flux"
    fi
fi
keep_serial

# A crash report's frames in the stripped program (voyager+0xOFFSET, an
# offset in the file) named from its twin with the symbol table: "at" the
# faulting instruction, "from" a return address (named by the byte before
# it, the call's).
if grep -qE '(at|from) voyager\+0x[0-9a-f]+' "$out/serial.txt" && [[ -f $symbols ]]; then
    grep -oE '(at|from) voyager\+0x[0-9a-f]+' "$out/serial.txt" | awk '!seen[$0]++' > "$work/frames"
    cat > "$work/frames.py" <<'PY'
import bisect, struct, sys
def elf(path):
    f = open(path, "rb")
    head = f.read(64)
    phoff, shoff = struct.unpack_from("<QQ", head, 0x20)
    phentsize, phnum, shentsize, shnum, shstrndx = struct.unpack_from("<HHHHH", head, 0x36)
    f.seek(phoff)
    loads = []
    for i in range(phnum):
        kind, flags, offset, vaddr, paddr, filesz = struct.unpack("<IIQQQQ", f.read(phentsize)[:40])
        if kind == 1: loads.append((offset, vaddr, filesz))
    f.seek(shoff)
    sections = [struct.unpack("<IIQQQQIIQQ", f.read(shentsize)) for _ in range(shnum)]
    return f, loads, sections
_, loads, _ = elf(sys.argv[1])
f, _, sections = elf(sys.argv[2])
symtab = next(s for s in sections if s[1] == 2)
strtab = sections[symtab[6]]
f.seek(symtab[4])
data = f.read(symtab[5])
functions = []
for name, info, other, shndx, value, size in struct.iter_unpack("<IBBHQQ", data):
    if info & 15 == 2 and value: functions.append((value, size, name))
functions.sort()
starts = [entry[0] for entry in functions]
def name(offset):
    f.seek(strtab[4] + offset)
    text = b""
    while not text.endswith(b"\0"): text += f.read(256)
    return text.split(b"\0")[0].decode(errors="replace")
for line in open(sys.argv[3]):
    kind, word = line.split()
    offset = int(word.split("+0x")[1], 16)
    vaddr = next((v + offset - o for o, v, s in loads if o <= offset < o + s), None)
    if vaddr is None:
        print(kind, word, "(in no segment)")
        continue
    look = vaddr - 1 if kind == "from" else vaddr
    at = bisect.bisect_right(starts, look) - 1
    if at < 0 or look >= functions[at][0] + max(functions[at][1], 1):
        print(kind, word, "0x%x" % vaddr, "(in no function)")
        continue
    print(kind, word, "0x%x" % vaddr, "%s+0x%x" % (name(functions[at][2]), vaddr - functions[at][0]))
PY
    python3 -I "$work/frames.py" mlx-out/webkit/brix/bin/voyager "$symbols" "$work/frames" > "$out/frames.txt" || true
    echo "     the crash's frames named from $symbols: $out/frames.txt"
    head -n 30 "$out/frames.txt" | sed 's/^/       /'
fi
[[ $state == loaded ]] || exit 1
echo "PASS Voyager on brixOS showed $url (shots in $out)"
