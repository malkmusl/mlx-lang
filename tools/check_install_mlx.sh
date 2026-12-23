#!/usr/bin/env bash
# Exercises the unified installer and real component installers in an isolated
# checkout and staged root. Compiler fixtures avoid building WebKit or changing
# the host; both the build-graph and supplied-compiler paths are covered.
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
fixture="$work/checkout with spaces"
stage="$work/staged root"
mkdir -p "$fixture" "$stage" "$work/home"
export HOME="$work/home"
export XDG_CONFIG_HOME="$HOME/.config"
export FIXTURE_LOG="$work/compiler.log"
export FIXTURE_VERSION=1
unset MLX_COMPILER

fail() { echo "FAIL $*" >&2; exit 1; }
run() {
    local status=0
    "$@" > "$work/install.log" 2>&1 || status=$?
    if [[ $status -ne 0 ]]; then
        cat "$work/install.log" >&2
        fail "command failed ($status): $*"
    fi
}
assert_link() {
    [[ -L "$1" && "$(readlink -- "$1")" == "$2" ]] || fail "wrong link: $1 (expected $2)"
}

cp -a --parents install_mlx tools/install_{compositor_session,network,login,splash}.sh \
    tools/build_lib{pulse,pipewire}.sh tools/lib/mlx_{build,layout}.sh "$fixture/"
cp -a --parents projects/desktop/{login,ipc,splash}/examples projects/network/examples \
    projects/desktop/splash/initcpio projects/desktop/{login,ipc,splash}/README.md \
    projects/network/README.md projects/desktop/{audio,permissions,capture,notifications}/*.in \
    projects/desktop/{settings,files}/*.in projects/desktop/{settings,files}/*.png \
    projects/observatory/*.desktop.in projects/observatory/*.png \
    projects/voyager/*.desktop.in projects/voyager/*.png \
    projects/desktop/compositor/session/mlx-session \
    projects/desktop/compositor/session/kepler.desktop.in \
    projects/desktop/apps/{Pulsar,Comet,Nebula,Lander}.app "$fixture/"

cat > "$fixture/mlx" <<'COMPILER'
#!/usr/bin/env bash
set -euo pipefail
printf '%s ' "$@" >> "$FIXTURE_LOG"
printf '\n' >> "$FIXTURE_LOG"
write_program() {
    mkdir -p "$(dirname "$1")"
    printf '#!/bin/sh\n# fixture version %s; source %s\nexit 0\n' "$FIXTURE_VERSION" "$2" > "$1"
    chmod 755 "$1"
}
if [[ ${1:-} == build ]]; then
    [[ ${FIXTURE_FAIL_BUILD:-0} == 0 ]] || exit 23
    for arg in "$@"; do
        if [[ "$arg" == webkit-mlx-voyager ]]; then
            [[ ${FIXTURE_FAIL_VOYAGER:-0} == 0 ]] || exit 24
            write_program mlx-out/webkit/mlx/bin/voyager voyager
        fi
    done
    for program in kepler vector flux mlx-console orbit horizon launch control polaris \
        pulsar comet nebula lander mlx-observatory mlx-profile mlx-capture synapse mlx-ipc \
        resonance mlx-audio scope beacon mlx-notify nexus mlx-net sentinel aurora \
        umbra ignition ignitionctl; do
        write_program "mlx-out/bin/$program" "$program"
    done
    mkdir -p mlx-out/lib
    for library in libpulse.so.0 libpulse-simple.so.0 libpulse-mainloop-glib.so.0 \
        libasound_module_pcm_pulse.so libasound_module_ctl_pulse.so libpipewire-0.3.so.0 \
        mlx-capture.so; do
        printf 'fixture library %s\n' "$FIXTURE_VERSION" > "mlx-out/lib/$library"
    done
    exit 0
fi
source_file=""
output=""
while [[ $# -gt 0 ]]; do
    case $1 in
        -o) output=$2; shift 2 ;;
        *.mlx) source_file=$1; shift ;;
        *) shift ;;
    esac
done
[[ -n "$output" && -n "$source_file" ]]
write_program "$output" "$source_file"
COMPILER
chmod 755 "$fixture/mlx"
cp "$fixture/mlx" "$work/compiler fixture"
installer="$fixture/install_mlx"

run "$installer" --help
for option in --prefix --destdir --compiler --unknown; do
    if "$installer" "$option" > "$work/invalid.log" 2>&1; then
        fail "accepted invalid argument: $option"
    fi
done
if "$installer" --destdir relative > "$work/invalid.log" 2>&1; then
    fail "accepted a relative staging root"
fi
[[ ! -e "$FIXTURE_LOG" ]] || fail "invalid arguments started a build"

system="$stage/etc/systemd/system"
mkdir -p "$system" "$stage/etc/mlx"
ln -s /usr/lib/systemd/system/sddm.service "$system/display-manager.service"
ln -s /custom/NetworkManager.service "$system/NetworkManager.service"
ln -s /custom/plymouth.service "$system/plymouth-start.service"
printf '# keep this network configuration\n' > "$stage/etc/mlx/network.conf"
run "$installer" --destdir "$stage" --prefix /opt/mlx --no-enable-login
bindir="$stage/opt/mlx/bin/mlx"
for program in kepler vector flux mlx-console mlx-session orbit horizon launch control \
    polaris pulsar comet nebula lander mlx-observatory mlx-codemap mlx-profile mlx-capture \
    synapse mlx-ipc resonance mlx-audio scope beacon mlx-notify voyager nexus mlx-net \
    sentinel aurora umbra ignition ignitionctl install_mlx; do
    [[ -x "$bindir/$program" ]] || fail "missing executable: $program"
done
for app in pulsar comet nebula lander; do
    entry="$stage/opt/mlx/share/applications/org.mlx.$app.desktop"
    grep -q "^Exec=/opt/mlx/bin/mlx/$app" "$entry" || fail "wrong launcher for $app"
    [[ -f "$stage/opt/mlx/share/icons/hicolor/128x128/apps/org.mlx.$app.png" ]] || fail "missing icon: $app"
done
grep -qx 'build desktop client-libraries network login splash webkit-mlx-voyager ' "$FIXTURE_LOG" || fail "incomplete build selection"
[[ ! -d "$HOME/.local" && ! -d "$XDG_CONFIG_HOME" ]] || fail "staging wrote per-user files"
assert_link "$system/display-manager.service" /usr/lib/systemd/system/sddm.service
assert_link "$system/NetworkManager.service" /custom/NetworkManager.service
assert_link "$system/plymouth-start.service" /custom/plymouth.service
[[ ! -d "$system/multi-user.target.wants" ]] || fail "services enabled without permission"
run "$bindir/install_mlx" --help

export FIXTURE_VERSION=2
run "$bindir/install_mlx" --destdir "$stage"
for program in kepler pulsar comet nebula lander voyager nexus sentinel ignition; do
    grep -q 'fixture version 2;' "$bindir/$program" || fail "not updated: $program"
done
grep -qx '# keep this network configuration' "$stage/etc/mlx/network.conf" || fail "configuration overwritten"
assert_link "$system/display-manager.service" /etc/systemd/system/sentinel.service
assert_link "$system/sddm.service" /dev/null
grep -qx 'ExecStart=/opt/mlx/bin/mlx/sentinel --greeter /opt/mlx/bin/mlx/kepler /opt/mlx/bin/mlx/aurora' \
    "$system/sentinel.service" || fail "default login does not start Aurora"

export FIXTURE_VERSION=3
cd "$work"
run "$installer" --destdir "$stage" --prefix /opt/mlx --compiler "./compiler fixture"
for pair in pulsar:projects/desktop/pulsar/main.mlx comet:projects/desktop/comet/main.mlx \
    nebula:projects/nebula/main.mlx lander:projects/desktop/installer/main.mlx \
    nexus:projects/network/main.mlx \
    sentinel:projects/desktop/login/main.mlx ignition:projects/desktop/splash/main.mlx; do
    grep -q "fixture version 3; source ${pair#*:}" "$bindir/${pair%%:*}" || fail "wrong supplied-compiler source: $pair"
done
grep -q 'compiler\\ fixture' "$bindir/install_mlx" || fail "update command forgot the supplied compiler"

cp "$bindir/voyager" "$work/voyager-before"
: > "$FIXTURE_LOG"
export FIXTURE_VERSION=4 FIXTURE_FAIL_VOYAGER=1
run "$installer" --destdir "$stage" --prefix /opt/mlx --without-voyager
cmp -s "$work/voyager-before" "$bindir/voyager" || fail "excluded Voyager was modified"
if grep -q webkit-mlx-voyager "$FIXTURE_LOG"; then fail "excluded Voyager was built"; fi
unset FIXTURE_FAIL_VOYAGER

run "$installer" --destdir "$stage" --prefix /opt/mlx --enable-network --enable-login --enable-splash
assert_link "$system/NetworkManager.service" /dev/null
assert_link "$system/display-manager.service" /etc/systemd/system/sentinel.service
assert_link "$system/plymouth-start.service" /dev/null
run "$installer" --destdir "$stage" --prefix /opt/mlx
assert_link "$system/NetworkManager.service" /dev/null
assert_link "$system/display-manager.service" /etc/systemd/system/sentinel.service
assert_link "$system/plymouth-start.service" /dev/null
for component in splash login network; do
    run "$fixture/tools/install_$component.sh" --destdir "$stage" --disable
done
assert_link "$system/NetworkManager.service" /custom/NetworkManager.service
assert_link "$system/display-manager.service" /usr/lib/systemd/system/sddm.service
assert_link "$system/plymouth-start.service" /custom/plymouth.service

export FIXTURE_FAIL_BUILD=1
if "$installer" --destdir "$work/failed-root" > "$work/failure.log" 2>&1; then
    fail "a failed build was reported as success"
fi
[[ ! -e "$work/failed-root" ]] || fail "a failed build installed files"
unset FIXTURE_FAIL_BUILD
export FIXTURE_FAIL_VOYAGER=1
if "$installer" --destdir "$work/failed-root" --compiler "$work/compiler fixture" > "$work/failure.log" 2>&1; then
    fail "a failed supplied-compiler Voyager build was ignored"
fi
[[ ! -e "$work/failed-root" ]] || fail "a failed Voyager build installed files"
unset FIXTURE_FAIL_VOYAGER

run "$fixture/tools/install_compositor_session.sh" --destdir "$stage" --prefix /opt/mlx --uninstall
for app in pulsar comet nebula lander; do
    [[ ! -e "$bindir/$app" && ! -e "$stage/opt/mlx/share/applications/org.mlx.$app.desktop" \
        && ! -e "$stage/opt/mlx/share/icons/hicolor/128x128/apps/org.mlx.$app.png" ]] || fail "uninstall left $app"
done
echo "ok   unified install/update, supplied compiler, launchers, staging, preserved configuration, explicit reversible activation and build failures"
