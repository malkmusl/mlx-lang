#!/usr/bin/env bash
# End-to-end check for Lander (projects/desktop/installer):
#   1. builds lander for Linux and for brixOS (verifying brixOS is static);
#   2. runs tests/560_lander_installer_runtime.mlx (headless canvas, Linux
#      validation + PTY sudo prompt + secret wipe, brixOS disk guards +
#      sandboxed format/install) and saves rendered PNG screenshots;
#   3. runs lander in a window under tools/wayland-test-host in both Linux
#      and brixOS modes, capturing screenshots and verifying clean exit.
#
#   tools/check_installer.sh [compiler]
set -euo pipefail
# to_end READER...: drain writer after an early-exit reader to avoid SIGPIPE.
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
[[ -x "$compiler" ]] || { echo "check_installer.sh: no compiler at $compiler" >&2; exit 2; }

work=$(mktemp -d)
trap '[[ -n "${KEEP_WORK:-}" ]] || rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && cat "$2" >&2; exit 1; }

# 1. Build both platforms and confirm brixOS binary is static.
"$compiler" --quiet projects/desktop/installer/main.mlx -o "$work/lander" || fail "lander does not build for Linux"
"$compiler" --quiet --target=x86_64-brixos projects/desktop/installer/main.mlx -o "$work/lander-brixos" || fail "lander does not build for brixOS"
"$work/lander" --help > "$work/help.txt" || fail "lander --help failed"
grep -q '^usage: lander ' "$work/help.txt" || fail "unexpected --help output" "$work/help.txt"

readelf -lW "$work/lander-brixos" > "$work/headers"
if grep -q 'Requesting program interpreter' "$work/headers" || grep -Eq '^ +DYNAMIC ' "$work/headers"; then
    fail "lander-brixos is not static" "$work/headers"
fi
echo "ok   lander builds for Linux and statically for brixOS"

# 2. Headless runtime & state-machine test (+ PNG renders).
mkdir -p "$work/shots"
"$compiler" --quiet tests/560_lander_installer_runtime.mlx -o "$work/lander-test" || fail "560_lander_installer_runtime.mlx does not build"
status=0
"$work/lander-test" "$work/shots" > "$work/test.log" 2>&1 || status=$?
[[ $status -eq 13 ]] || fail "560_lander_installer_runtime.mlx exited $status (expected 13)" "$work/test.log"
for shot in lander-linux-target-en.png lander-linux-options-de.png lander-linux-done-de.png lander-brixos-disks-de.png; do
    [[ -s "$work/shots/$shot" ]] || fail "missing screenshot $shot"
done
echo "ok   headless runtime tests passed (Linux, sudo masking/wipe, brixOS guards/format/install, PNGs)"

# 3. Live Wayland window check under tools/wayland-test-host.
"$compiler" --quiet tools/wayland-test-host/main.mlx -o "$work/test-host" || fail "test-host does not build"
"$compiler" --quiet projects/brix/tools/keymap/main.mlx -o "$work/brix-keymap" || fail "brix-keymap does not build"
"$work/brix-keymap" us "$work/us.xkb" || fail "no keymap generated"

mkdir -p "$work/checkout" "$work/brix/devices" "$work/brix/volumes/disk1" "$work/brix/system/programs"
cat > "$work/checkout/install_mlx" <<'SH'
#!/bin/sh
echo "== Building the MLX Linux suite"
echo "[1/1] done"
echo "MLX installed/updated in /tmp/check"
exit 0
SH
chmod 755 "$work/checkout/install_mlx"
head -c 4096 /dev/zero > "$work/brix/devices/disk1"
cat > "$work/brix/system/programs/install" <<'SH'
#!/bin/sh
echo "installed on $1: it is the system from the next boot on"
exit 0
SH
chmod 755 "$work/brix/system/programs/install"

run_window() {
    local name=$1
    shift
    local runtime host_pid status=0
    cat > "$work/$name.script" <<EOF
wait 700
shot $work/$name.ppm
down 28
up 28
wait 300
shot $work/$name-step2.ppm
close
EOF
    runtime=$(mktemp -d)
    XDG_RUNTIME_DIR=$runtime "$work/test-host" "host-$name" "$work/us.xkb" "$work/$name.script" > "$work/$name.host" 2>&1 &
    host_pid=$!
    for _ in $(seq 1 50); do [[ -S "$runtime/host-$name" ]] && break; sleep 0.1; done
    env -i PATH="$PATH" HOME="$work" XDG_RUNTIME_DIR="$runtime" WAYLAND_DISPLAY="host-$name" LANG=en_US.UTF-8 \
        timeout 30 "$work/lander" "$@" > "$work/$name.log" 2>&1 || status=$?
    wait "$host_pid" || fail "test-host failed ($name)" "$work/$name.host"
    rm -rf -- "$runtime"
    [[ $status -eq 0 ]] || fail "lander exited $status ($name)" "$work/$name.log"
    [[ -s "$work/$name.ppm" && -s "$work/$name-step2.ppm" ]] || fail "missing window screenshot ($name)"
}

run_window linux --mode=linux --checkout "$work/checkout"
run_window brixos --mode=brixos --root-dir "$work/brix"
echo "ok   wayland-test-host windows open, step forward with Enter, render and exit cleanly (Linux & brixOS)"
echo "PASS check_installer"
