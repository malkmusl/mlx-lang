#!/usr/bin/env bash
# Installs the Mlx compositor as a desktop session, checks the installation
# and the machine, and shows the session log: the one script to run when
# the session does not come up.
#
#   ./install_compositor.sh              build, install into /usr/bin/mlx, check
#   ./install_compositor.sh --check      only check an installation and the
#                                        machine (no build)
#   ./install_compositor.sh --log        show the last session log
#   ./install_compositor.sh --uninstall  remove the installation
#
# Options:
#   --prefix DIR    programs go to DIR/bin/mlx (default /usr; the
#                   installation puts that directory on PATH)
#   --sessions DIR  where GDM and SDDM read session entries
#                   (default /usr/share/wayland-sessions)
#   --compiler PATH compile with this Mlx compiler (default: ./mlx build,
#                   which builds only what is not current)
#
# Installing into system directories asks for sudo when not run as root.
# The build and the copying are tools/install_compositor_session.sh's; this
# script adds the checks.
set -uo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")" && pwd)
cd "$repo_root"
source tools/lib/mlx_layout.sh

prefix=$mlx_default_prefix
sessions=/usr/share/wayland-sessions
compiler=""
mode=install
while [[ $# -gt 0 ]]; do
    case $1 in
    --prefix) prefix=$2; shift ;;
    --sessions) sessions=$2; shift ;;
    --compiler) compiler=$2; shift ;;
    --check) mode=check ;;
    --log) mode=log ;;
    --uninstall) mode=uninstall ;;
    -h|--help) sed -n '2,/^set -uo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    *) echo "install_compositor.sh: unknown option $1 (see --help)" >&2; exit 2 ;;
    esac
    shift
done

prefix=${prefix%/}
bindir=$(mlx_bindir "$prefix")
log_file="${MLX_SESSION_LOG:-${XDG_CONFIG_HOME:-$HOME/.config}/mlx/compositor.log}"
problems=0

ok() { echo "ok    $*"; }
bad() { echo "FAIL  $*"; problems=$((problems + 1)); }
note() { echo "note  $*"; }

if [[ $mode == log ]]; then
    trace="/tmp/mlx-session-$(id -u).log"
    if [[ -f "$trace" ]]; then
        echo "== $trace (every start of the session launcher)"
        tail -n 20 "$trace"
        echo
    else
        echo "== no $trace: the session launcher (mlx-session) was never started for this user"
        echo
    fi
    if [[ -f "$log_file" ]]; then
        echo "== $log_file"
        cat "$log_file"
        [[ -f "$log_file.old" ]] && echo && echo "(the run before that is in $log_file.old)"
    else
        echo "== no $log_file"
        echo "The session launcher never got far enough to write it, and a compositor"
        echo "started by hand (kepler --backend drm) writes it only since the"
        echo "install that added this line. Reinstall with this script."
    fi
    if command -v coredumpctl > /dev/null 2>&1 && coredumpctl list kepler > /dev/null 2>&1; then
        echo
        echo "== the last core dump of kepler (coredumpctl): the crashing thread comes first"
        coredumpctl info --no-pager kepler 2> /dev/null | tail -n 60 | grep -v "^ *#[0-9]* .*libc.so\|pthread_cond_wait\|libvulkan_radeon\|Stack trace of thread\|^ *$" | to_end head -n 40
    fi
    if command -v journalctl > /dev/null 2>&1; then
        echo
        echo "== the display manager's journal lines about the session (this boot)"
        journalctl -b --no-pager -q -g 'mlx-session|kepler|wayland-sessions|Mlx' 2> /dev/null | grep -v "Stack trace of thread\|#[0-9]* .*(libc.so\|libvulkan_radeon\|^ *$" | tail -n 40 || echo "(not readable: try with sudo, or add yourself to the systemd-journal group)"
    fi
    exit 0
fi

if [[ $mode == uninstall ]]; then
    exec tools/install_compositor_session.sh --prefix "$prefix" --sessions "$sessions" --uninstall
fi

if [[ $mode == install ]]; then
    # System directories need root: sudo, unless we are root already.
    if [[ $(id -u) -ne 0 ]] && { [[ ! -w "$bindir" && ! -w "$(dirname "$bindir")" ]] || [[ ! -w "$sessions" && ! -w "$(dirname "$sessions")" ]]; }; then
        if command -v sudo > /dev/null 2>&1; then
            echo "== Installing into $bindir and $sessions needs root: sudo will ask for your password"
            sudo -v || { echo "install_compositor.sh: sudo failed; run the script as root instead (su -c ./install_compositor.sh)" >&2; exit 1; }
        else
            echo "install_compositor.sh: $bindir is not writable and sudo is not installed; run the script as root" >&2
            exit 1
        fi
    fi
    compiler_args=()
    [[ -n "$compiler" ]] && compiler_args=(--compiler "$compiler")
    echo "== Building and installing"
    if ! tools/install_compositor_session.sh --prefix "$prefix" --sessions "$sessions" "${compiler_args[@]}"; then
        echo "install_compositor.sh: the build or the installation failed (above)" >&2
        exit 1
    fi
    echo
    echo "== Installed files"
    ls -l "$bindir"/kepler "$bindir"/vector "$bindir"/mlx-session "$bindir"/orbit "$bindir"/launch "$bindir"/control "$sessions"/kepler.desktop 2>&1
    echo
fi

echo "== The installation"
for program in kepler vector mlx-session orbit launch control; do
    if [[ -x "$bindir/$program" ]]; then
        ok "$bindir/$program"
    else
        bad "$bindir/$program is missing or not executable"
    fi
done
if [[ -x "$bindir/kepler" ]]; then
    if head -c 4 "$bindir/kepler" | to_end grep -q ELF; then
        ok "kepler is a program ($(sha256sum "$bindir/kepler" | cut -c1-16))"
    else
        bad "$bindir/kepler is not an ELF program"
    fi
    # It parses its arguments and quits at once on an unknown option.
    if "$bindir/kepler" --no-such-option > /dev/null 2>&1; then
        bad "kepler accepted an unknown option"
    else
        ok "kepler runs (it rejects an unknown option)"
    fi
fi
# number FILE OFFSET BYTES: the little-endian number at OFFSET of FILE.
number() {
    local hex reversed="" at
    hex=$(od -An -tx1 -j"$2" -N"$3" "$1" | tr -d ' \n')
    for ((at = ${#hex} - 2; at >= 0; at -= 2)); do reversed+=${hex:at:2}; done
    echo $((16#${reversed:-0}))
}
# needs_c FILE: what in the shared object FILE asks for the C library (an
# interpreter, a DT_NEEDED: what `mlx4 --shared` writes without
# --no-libc), which std.library refuses; nothing when there is none.
needs_c() {
    local file=$1 offset count index header kind dynamic=0 size=0 tag
    offset=$(number "$file" 32 8)
    count=$(number "$file" 56 2)
    for ((index = 0; index < count && index < 64; index++)); do
        header=$((offset + index * 56))
        kind=$(number "$file" "$header" 4)
        if ((kind == 3)); then echo "it names an interpreter (PT_INTERP)"; return; fi
        if ((kind == 2)); then
            dynamic=$(number "$file" $((header + 8)) 8)
            size=$(number "$file" $((header + 32)) 8)
        fi
    done
    for ((index = 0; index < size / 16 && index < 1024; index++)); do
        tag=$(number "$file" $((dynamic + index * 16)) 8)
        if ((tag == 0)); then return; fi
        if ((tag == 1)); then echo "it names a library (DT_NEEDED)"; return; fi
    done
}
modules=${MLX_COMPOSITOR_MODULES:-$HOME/.local/lib/kepler}
for module in libmlx-shell.so libmlx-render.so; do
    if [[ -f "$modules/$module" ]]; then
        if [[ "$(od -An -tx1 -j16 -N2 "$modules/$module" | tr -d ' ')" != "0300" ]]; then
            bad "$modules/$module is not a shared object; rebuild it: tools/build_compositor_modules.sh"
        elif reason=$(needs_c "$modules/$module") && [[ -n "$reason" ]]; then
            bad "$modules/$module needs the C library: $reason, built without --no-libc; kepler refuses it and keeps what runs (at start-up its built-in copy); rebuild it: tools/build_compositor_modules.sh"
        else
            ok "$modules/$module (loaded by the session, again when rebuilt; $(date -r "$modules/$module" '+%F %T'))"
        fi
    else
        note "no $modules/$module: the compositor runs its built-in copy (tools/build_compositor_modules.sh builds it)"
    fi
done
found=$(command -v kepler 2> /dev/null || true)
if [[ -n "$found" ]]; then
    if [[ "$found" == "$bindir/kepler" ]]; then
        ok "kepler is on PATH ($found)"
    else
        note "PATH finds another kepler first: $found (the session uses $bindir/kepler); an earlier install: tools/remove_old_mlx_layout.sh shows its files, with --remove (as root) it removes them"
    fi
else
    note "$bindir is not on this shell's PATH yet: from the next login it is (/etc/profile.d/mlx.sh); the session does not need it"
fi
entry="$sessions/kepler.desktop"
if [[ -f "$entry" ]]; then
    ok "$entry"
    exec_path=$(sed -n 's/^Exec=//p' "$entry")
    try_path=$(sed -n 's/^TryExec=//p' "$entry")
    if [[ -x "$exec_path" && -x "$try_path" ]]; then
        ok "its Exec and TryExec point at an executable ($exec_path)"
    else
        bad "its Exec ($exec_path) or TryExec ($try_path) is not executable; GDM and SDDM hide such entries"
    fi
    if grep -q '^DesktopNames=' "$entry"; then ok "it names its desktop"; fi
else
    bad "$entry is missing: GDM and SDDM offer no Mlx Compositor session"
fi
for other in /usr/local/share/wayland-sessions /usr/share/wayland-sessions; do
    if [[ "$other" != "$sessions" && -f "$other/kepler.desktop" ]]; then
        note "another entry at $other/kepler.desktop (from an earlier install?); remove it if its paths are stale"
    fi
done
if [[ -x "$bindir/mlx-session" ]] && ! sh -n "$bindir/mlx-session" 2> /dev/null; then
    bad "$bindir/mlx-session has a syntax error"
fi

echo
echo "== Display managers"
found_dm=0
for dm in gdm gdm3 sddm lightdm greetd; do
    if command -v "$dm" > /dev/null 2>&1 || [[ -d /etc/$dm ]] || [[ -d /etc/$dm.d ]]; then
        found_dm=1
        case $dm in
        gdm|gdm3) ok "$dm: pick the session with the gear button after choosing your user" ;;
        sddm) ok "sddm: pick the session in the session menu (bottom left)" ;;
        lightdm) note "lightdm: reads /usr/share/wayland-sessions only with a Wayland-capable greeter" ;;
        greetd) note "greetd: its greeter must offer $entry itself" ;;
        esac
    fi
done
[[ $found_dm -eq 0 ]] && note "no display manager found; the session can also be started from a text console: $bindir/mlx-session"
if command -v systemctl > /dev/null 2>&1; then
    active=$(systemctl is-active display-manager.service 2> /dev/null || true)
    [[ -n "$active" ]] && note "display-manager.service is $active"
fi

echo
echo "== This machine"
if [[ -S /run/dbus/system_bus_socket ]]; then
    ok "system bus (logind hands out the devices, no root needed)"
else
    bad "no system bus at /run/dbus/system_bus_socket: without logind the devices are opened directly, which needs the video and input groups"
fi
if command -v loginctl > /dev/null 2>&1; then
    if loginctl list-seats --no-legend 2> /dev/null | to_end grep -q seat0; then ok "logind seat0"; else note "logind lists no seat0"; fi
fi
cards=$(ls /dev/dri/card* 2> /dev/null || true)
if [[ -n "$cards" ]]; then
    with_monitor=0
    for card in $cards; do
        name=$(basename "$card")
        driver=$(basename "$(readlink /sys/class/drm/"$name"/device/driver 2> /dev/null)" 2> /dev/null || true)
        boot=""
        [[ "$(cat /sys/class/drm/"$name"/device/boot_vga 2> /dev/null)" == 1 ]] && boot=", the boot card"
        line="$card (${driver:-unknown driver}$boot):"
        connected=0
        for connector in /sys/class/drm/"$name"-*; do
            [[ -d "$connector" ]] || continue
            status=$(cat "$connector/status" 2> /dev/null || echo unknown)
            if [[ "$status" == connected ]]; then
                connected=$((connected + 1))
                mode=$(head -n 1 "$connector/modes" 2> /dev/null || true)
                line="$line ${connector#*/drm/$name-} $status${mode:+ ($mode)}"
            fi
        done
        [[ $connected -eq 0 ]] && line="$line no connected connector"
        ok "$line"
        [[ $connected -gt 0 ]] && with_monitor=$((with_monitor + 1))
    done
    if [[ $with_monitor -gt 1 ]]; then
        note "monitors on more than one card: the compositor drives one card only, the one with the largest monitor (a BMC's VGA loses); MLX_DRM_CARD=/dev/dri/cardN in the session's environment picks another (see the log's drm: lines)"
    elif [[ $with_monitor -eq 0 ]]; then
        bad "no card has a connected connector"
    fi
else
    bad "no /dev/dri/card*: no DRM card to drive"
fi
groups_now=$(id -Gn 2> /dev/null || true)
for group in video input; do
    if grep -qw "$group" <<< "$groups_now"; then ok "you are in the $group group"; else note "you are not in the $group group (only needed without logind)"; fi
done
icds=$(ls /usr/share/vulkan/icd.d/*.json /etc/vulkan/icd.d/*.json 2> /dev/null | xargs -n1 basename 2> /dev/null | tr '\n' ' ' || true)
if [[ -n "$icds" ]]; then
    ok "Vulkan drivers: $icds"
    grep -q lvp <<< "$icds" && note "lavapipe (lvp) is a CPU device; the compositor prefers a driver with a GPU and takes lavapipe only when none works"
else
    note "no Vulkan driver manifests: the compositor composes on the CPU (mesa-vulkan-drivers provides RADV, ANV and NVK)"
fi
xkb_found=0
for candidate in "${XKB_CONFIG_ROOT:-/usr/share/X11/xkb}" /usr/share/X11/xkb /usr/local/share/X11/xkb; do
    [[ -f "$candidate/rules/evdev" ]] && xkb_found=1
done
[[ -f "$log_file" ]] && grep -q "keyboard: xkb keymap from the XKB data" "$log_file" && xkb_found=1
if [[ $xkb_found -eq 1 ]]; then ok "the XKB data (the keymap)"; else bad "no XKB data (/usr/share/X11/xkb): keyboards will have no keymap (install xkb-data or xkeyboard-config)"; fi
if [[ -f "$log_file" ]]; then
    note "last session log: $log_file ($(date -r "$log_file" '+%Y-%m-%d %H:%M')); show it with: $0 --log"
    if grep -q "first frame on screen" "$log_file"; then ok "the last session showed a frame"; fi
    if grep -q "modeset failed" "$log_file"; then bad "the last session could not set the mode: $(grep -m1 'modeset failed' "$log_file")"; fi
    if grep -q "crashed:" "$log_file"; then bad "the last session crashed: $(grep -m1 'crashed:' "$log_file")"; fi
    if grep -q "killed by signal 15 " "$log_file"; then
        note "the last session was ended from outside (SIGTERM: the display manager on logout, or a VT switch that closed it)"
    elif grep -q "killed by signal" "$log_file"; then
        bad "$(grep -m1 'killed by signal' "$log_file")"
    fi
else
    note "no session log yet at $log_file (written when the session starts)"
fi

echo
if [[ $problems -eq 0 ]]; then
    echo "Everything checks out. Log out, pick \"Mlx Compositor\" at the login screen,"
    echo "and if the screen stays black, switch to a text console (Ctrl+Alt+F3),"
    echo "log in, and run: $0 --log"
else
    echo "$problems problem(s) above."
    exit 1
fi
