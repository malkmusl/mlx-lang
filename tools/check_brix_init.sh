#!/usr/bin/env bash
# brixOS's init and boot screen (projects/init/brixos.mlx,
# projects/desktop/splash/brixos.mlx): the kernel starts impulse as the
# first process; it reads the services of /system/settings/init/services,
# shows the boot on the screen with ignition while they start, starts
# them with their roles (a oneshot writing to the console and to its log
# file, the serial console's shell, a sleeper), holds the screen for the
# splash's minimum before mlx-console takes it, answers impulsectl over
# its FIFO (status, stop, start, a message for the screen), shows the
# shutdown on the screen and powers the machine off through system_power,
# its NVMe disk told first (QEMU's own trace says that the notification
# came: kernel/nvme.mlx, beginShutdown). The screen is dumped through
# QEMU's monitor: the splash's picture while the services start, then
# mlx-console's prompt, pixel for pixel what the host draws for it.
#
#   tools/check_brix_init.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
fonts=/usr/share/fonts/truetype/dejavu
if ! command -v qemu-system-x86_64 > /dev/null; then
    echo "skip: no qemu-system-x86_64"
    exit 0
fi
if ! command -v python3 > /dev/null; then
    echo "skip: no python3 for QEMU's monitor"
    exit 0
fi
if [[ ! -f $fonts/DejaVuSansMono.ttf || ! -f $fonts/DejaVuSans.ttf ]]; then
    echo "skip: no DejaVu fonts in $fonts"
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

brix=--target=x86_64-brixos
mkdir -p "$work/bin" "$work/services"
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/flux"
"$compiler" --quiet $brix projects/console/brixos.mlx -o "$work/mlx-console"
"$compiler" --quiet $brix projects/init/brixos.mlx -o "$work/impulse"
"$compiler" --quiet $brix projects/init/tool.mlx -o "$work/impulsectl"
"$compiler" --quiet $brix projects/desktop/splash/brixos.mlx -o "$work/ignition"
"$compiler" --quiet projects/brix/tools/screen/main.mlx -o "$work/screen"
for program in cat echo ls sleep; do
    "$compiler" --quiet $brix "projects/coreutils/$program/main.mlx" -o "$work/bin/$program"
done
cp projects/brix/settings/init/services/serial-shell.service "$work/services/"
# The console as the screen service here (the shipped image has the
# desktop there and the console disabled).
grep -v '^disabled = ' projects/brix/settings/init/services/console.service > "$work/services/console.service"
cat > "$work/services/hello.service" <<'EOF'
description = a oneshot saying hello on the console
type = oneshot
exec = echo hello-from-the-oneshot
log = console
EOF
cat > "$work/services/logged.service" <<'EOF'
description = a oneshot writing to its log file
type = oneshot
exec = echo a-line-for-the-log
after = hello
EOF
cat > "$work/services/sleeper.service" <<'EOF'
description = sleeps, to be stopped and started
exec = sleep 3600
EOF
entries=()
for service in "$work"/services/*.service; do entries+=("settings/init/services/$(basename "$service")=$service"); done
"$work/brix-image" "$work/kernel" "$work/brix.img" "flux=$work/flux" "mlx-console=$work/mlx-console" "impulse=$work/impulse" "impulsectl=$work/impulsectl" "ignition=$work/ignition" "fonts/DejaVuSansMono.ttf=$fonts/DejaVuSansMono.ttf" "fonts/DejaVuSans.ttf=$fonts/DejaVuSans.ttf" "${entries[@]}" "$work/bin/"
echo "ok   the kernel, impulse, impulsectl, ignition, mlx-console, the screen tool and a boot image with five services build"

# The QEMU monitor on a socket: screen dumps.
monitor() {
    python3 - "$work/monitor" "$@" <<'PY'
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
    time.sleep(0.12)
    drain()
PY
}
# How many pixels of a PPM dump are not nearly black (the splash's night
# is dark blue with lit letters and rings; the console's prompt is a few
# hundred light pixels on a dark grey).
bright() {
    python3 - "$1" <<'PY'
import sys
data = open(sys.argv[1], "rb").read()
parts = data.split(b"\n", 3)
width, height = map(int, parts[1].split())
pixels = parts[3]
count = 0
blue = 0
for i in range(0, width * height * 3, 3):
    r, g, b = pixels[i], pixels[i + 1], pixels[i + 2]
    if r + g + b > 180: count += 1
    if b > r + 20 and b > g + 10: blue += 1
print(count, blue)
PY
}

rm -f "$work/input"
mkfifo "$work/input"
: > "$work/serial.txt"
truncate -s 4M "$work/nvme.img"
qemu-system-x86_64 -m 256M -display none -monitor "unix:$work/monitor,server,nowait" -no-reboot -cpu max -serial stdio \
    -drive id=nvm,file="$work/nvme.img",format=raw,if=none -device nvme,serial=brixnvme,drive=nvm \
    -trace pci_nvme_del_sq -trace pci_nvme_del_cq -trace pci_nvme_mmio_shutdown_set -D "$work/trace.txt" \
    -kernel "$work/brix.img" < "$work/input" > "$work/serial.txt" 2>&1 &
qemu_pid=$!
exec 3> "$work/input"
output() { sed 's/\x1b\[K//g' "$work/serial.txt" | tr '\r' '\n'; }
wait_for() {
    local tries=0 want=${2:-1}
    while (( $(output | grep -c -- "$1" || true) < want )); do
        (( tries++ < 600 )) || fail "no \"$1\" (x$want) on the serial line"
        kill -0 "$qemu_pid" 2> /dev/null || fail "QEMU ended"
        sleep 0.1
    done
}
for (( i = 0; i < 100; i++ )); do [[ -S $work/monitor ]] && break; sleep 0.1; done
wait_for '^impulse: brixOS.s init$'
wait_for '^impulse: services defined: 5$'
echo "ok   the kernel starts impulse as the first process; it reads the five services"
# Before the first service starts the init asks the kernel for the graphics
# card's engines (system_graphics); QEMU has no card of ours, and its log
# says what the kernel answered.
wait_for "^impulse: the graphics card's engines: no card here whose engines the kernel brings up\$"
# (On the line the serial shell's prompt may have started: both come
# up at once, and which prints first is the scheduler's.)
wait_for 'hello-from-the-oneshot$'
output | awk '/^impulse: the graphics card.s engines: / { if (!asked) asked = NR } /hello-from-the-oneshot$/ { if (!service) service = NR } END { exit !(asked && service && asked < service) }' || fail "the init's line about the card's engines does not come before its first service's"
echo "ok   the init asks for the graphics card's engines before a service starts; without a card of ours the kernel answers that there is none, and the init says so"
echo "ok   a oneshot with log = console writes to the serial console through the init"
# (The splash's notes land on the serial line beside the prompt.)
wait_for '^root@brix:[^#]*# '
# A line for the screen from the shell, while the splash is still up.
printf 'impulsectl message hello from the shell\r' >&3
wait_for '^ignition: message: hello from the shell$'
echo "ok   impulsectl message puts a line on the boot screen through the init"
# The splash is on the screen while the services start (the console is
# held back for its minimum): a night of blue with lit pixels, not the
# console's dark grey.
lit=0
blue=0
for (( i = 0; i < 20; i++ )); do
    monitor "screendump $work/splash.ppm"
    sleep 0.2
    read -r lit blue < <(bright "$work/splash.ppm")
    (( blue > 100000 && lit > 2000 )) && break
    sleep 0.3
done
(( blue > 100000 )) || fail "the boot screen is not on the display ($blue blue pixels, $lit lit)"
(( lit > 2000 )) || fail "the boot screen shows nothing lit ($lit pixels)"
echo "ok   ignition draws the boot screen on the framebuffer while the services start ($blue blue, $lit lit pixels)"
wait_for '^ignition: told to quit, the picture stays$'
# What its frames cost, said when it ends: on a machine where the
# animation stutters this line tells drawing from the copy to the display
# from a splash kept waiting.
wait_for '^ignition: [0-9]*x[0-9]*, [0-9]* frames in [0-9.]* s ([0-9.]* a second); a frame: [0-9.]* ms to draw, [0-9.]* ms to the display, [0-9.]* ms at most$'
echo "ok   the splash says what its frames cost when it ends: $(output | grep -a '^ignition: [0-9]*x[0-9]*, ' | to_end head -1 | sed 's/^ignition: //')"
# Then mlx-console takes the screen: its prompt, pixel for pixel.
same() {
    local dump=$1 text=$2 what=$3
    local tries=0
    while true; do
        monitor "screendump $dump"
        sleep 0.3
        if "$work/screen" "$dump" "$fonts/DejaVuSansMono.ttf" 16 "$text" > "$work/screen.txt" 2>&1; then break; fi
        (( tries++ < 60 )) || fail "the screen is not $what: $(cat "$work/screen.txt")"
        sleep 0.5
    done
}
same "$work/console.ppm" 'root@brix:~# ' "mlx-console's prompt after the splash"
echo "ok   the splash is told to quit and mlx-console takes the screen (screen = yes): its prompt, pixel for pixel"
printf 'impulsectl status\r' >&3
wait_for '^console  *running  *[0-9]* *0 *[0-9]*s *mlx-console on the screen$'
wait_for '^hello  *done  *-  *0 *-  *a oneshot saying hello on the console$'
wait_for '^logged  *done  *-  *0 *-  *a oneshot writing to its log file$'
wait_for '^serial-shell  *running  *[0-9]* *0 *[0-9]*s *flux on the serial console$'
wait_for '^sleeper  *running  *[0-9]* *0 *[0-9]*s *sleeps, to be stopped and started$'
echo "ok   impulsectl status over the control FIFO: the oneshots done, the others running"
printf 'cat /temporary/logs/logged.log\r' >&3
wait_for '^a-line-for-the-log$'
echo "ok   a service's output goes to its log file (/temporary/logs/NAME.log)"
printf 'impulsectl stop sleeper; impulsectl status\r' >&3
wait_for '^impulse: sleeper: stopped$'
wait_for '^sleeper  *stopped  *-  *0 *-  *sleeps, to be stopped and started$'
printf 'impulsectl start sleeper; impulsectl status\r' >&3
wait_for '^sleeper  *running  *[0-9]* *0 *[0-9]*s *sleeps, to be stopped and started$' 2
echo "ok   impulsectl stop ends a service (terminate to its group) and start runs it again"
printf 'impulsectl message\r' >&3
wait_for '^impulsectl: error: no boot screen is up$'
printf 'impulsectl poweroff\r' >&3
wait_for '^impulse: poweroff$'
# The shutdown on the screen: the splash in its shutdown mode says each
# service stopping, and the display shows its night again (the console
# ended), before the machine goes.
wait_for '^ignition: up, shutdown, on the display$'
wait_for '^ignition: stopping serial-shell$'
lit=0
blue=0
for (( i = 0; i < 20; i++ )); do
    monitor "screendump $work/shutdown.ppm" || break
    sleep 0.2
    read -r lit blue < <(bright "$work/shutdown.ppm" 2> /dev/null || echo 0 0)
    (( blue > 100000 )) && break
    sleep 0.2
done
(( blue > 100000 )) || fail "the shutdown screen is not on the display ($blue blue pixels, $lit lit)"
echo "ok   the shutdown is on the screen: ignition in its shutdown mode, told what stops ($blue blue pixels)"
wait_for '^ignition: told to quit$'
wait_for '^brixOS: powering off$'
for (( i = 0; i < 100; i++ )); do kill -0 "$qemu_pid" 2> /dev/null || break; sleep 0.1; done
kill -0 "$qemu_pid" 2> /dev/null && fail "QEMU did not power off"
qemu_pid=
echo "ok   impulsectl poweroff stops the services and the kernel powers the machine off (system_power)"
output | to_end grep -q '^brixOS: the NVMe disks shut down (1 of 1)$' || fail "the kernel does not say that the NVMe disk was shut down"
# (Some builds of QEMU have no traces to a file: the kernel's line alone.)
if [[ -s $work/trace.txt ]]; then
    seen=$(grep -o 'pci_nvme_del_sq\|pci_nvme_del_cq\|pci_nvme_mmio_shutdown_set' "$work/trace.txt" | tr '\n' ' ')
    [[ $seen == 'pci_nvme_del_sq pci_nvme_del_cq pci_nvme_mmio_shutdown_set ' ]] || fail "the NVMe controller saw \"$seen\", not its queues deleted and then the shutdown"
fi
echo "ok   the NVMe disk's queues deleted, its controller told of the shutdown and waited for, before the power goes"
echo PASS
