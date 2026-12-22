#!/usr/bin/env bash
# The desktop's one notion of an app on the host (Linux):
# tests/454_desktop_apps_runtime.mlx runs over data directories made
# here, the repository's bundles (projects/desktop/apps: Vector.app,
# Polaris.app, Control.app) beside desktop entries of foreign software,
# and finds each app by the id its program gives its windows, by its
# entry's file name and by its StartupWMClass, its name and its icon's
# file, and what a dock's pin stands for; the pins file is written into a
# home that has no .config yet. A program in no PATH directory is looked
# for on volumes made here (brixOS's /volumes: a self-contained program's
# disk, as Voyager's), and a bundle's own program in the bundle
# (Marker.app/marker: brixOS starts it from there first, as
# /system/share/apps/Voyager.app/voyager). Which apps can be started is
# asked with a PATH made here (bin: polaris, control, firefox and office,
# not vector, nautilus or marker-pen): the one search for a program
# (apps.mlx's programPlace: PATH, then the volumes), the apps offered
# (startable), a program that comes while the test runs (nautilus), a
# start that says it found none, and starts that work, polaris writing
# down what it was started with. The same on brixOS, on its screen:
# tools/check_brix_apps.sh.
#
#   tests/run_desktop_apps.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

mkdir -p "$work/share/apps" "$work/share/applications" "$work/share/icons/hicolor/64x64/apps" "$work/home"
for app in Vector Polaris Control; do cp -r "projects/desktop/apps/$app.app" "$work/share/apps/"; done
printf '[Desktop Entry]\nType=Application\nName=Files\nExec=nautilus --new-window %%U\nIcon=org.gnome.Nautilus\n' > "$work/share/applications/org.gnome.Nautilus.desktop"
printf '[Desktop Entry]\nType=Application\nName=Firefox\nExec=firefox %%u\nIcon=firefox\nStartupWMClass=Navigator\n' > "$work/share/applications/firefox.desktop"
printf '[Desktop Entry]\nType=Application\nName=Polaris again\nExec=/usr/bin/polaris\n' > "$work/share/applications/polaris.desktop"
# Two apps of one program (both count), and a bundle (its app.ini with
# carriage returns, and blanks around its id) beside a desktop entry of
# another program that goes by the bundle's name.
printf '[Desktop Entry]\nType=Application\nName=Office Writer\nExec=office --writer %%U\n' > "$work/share/applications/office-writer.desktop"
printf '[Desktop Entry]\nType=Application\nName=Office Calc\nExec=office --calc %%U\n' > "$work/share/applications/office-calc.desktop"
mkdir -p "$work/share/apps/Marker.app"
printf '[Desktop Entry]\r\nType=Application\r\nName=Marker\r\nExec=marker\r\nId= org.example.marker \r\n' > "$work/share/apps/Marker.app/app.ini"
printf '[Desktop Entry]\nType=Application\nName=Marker Pen\nExec=marker-pen\n' > "$work/share/applications/marker.desktop"
# Marker.app's own program (brixOS starts it from the bundle), a file in
# it that cannot run and a directory; a bundle elsewhere whose path has a
# blank in it.
printf '#!/bin/sh\n' > "$work/share/apps/Marker.app/marker"
chmod 755 "$work/share/apps/Marker.app/marker"
printf 'notes\n' > "$work/share/apps/Marker.app/notes"
chmod 644 "$work/share/apps/Marker.app/notes"
mkdir -p "$work/share/apps/Marker.app/lib" "$work/bundles/Blank Name.app"
printf '#!/bin/sh\n' > "$work/bundles/Blank Name.app/blank"
chmod 755 "$work/bundles/Blank Name.app/blank"
cp projects/desktop/apps/Voyager.app/icon.png "$work/share/icons/hicolor/64x64/apps/firefox.png"
# Volumes: an empty one, a program's disk (voyager/voyager, its lib/
# beside it), and one where notes/notes cannot run and folder/folder is a
# directory.
mkdir -p "$work/volumes/boot" "$work/volumes/disk0/voyager/lib" "$work/volumes/data/notes" "$work/volumes/data/folder/folder" "$work/volumes/data/lib"
printf '#!/bin/sh\n' > "$work/volumes/disk0/voyager/voyager"
chmod 755 "$work/volumes/disk0/voyager/voyager"
printf 'notes\n' > "$work/volumes/data/notes/notes"
chmod 644 "$work/volumes/data/notes/notes"
# The run's PATH: polaris (it writes down what it is started with),
# control, firefox and office; a file that cannot run and a directory,
# which are no programs; nautilus aside, moved in by the test. polaris is
# on a volume too: PATH is asked first.
mkdir -p "$work/bin/folder" "$work/held" "$work/volumes/disk0/polaris"
cat > "$work/bin/polaris" <<'STUB'
#!/bin/sh
{ printf 'polaris'; for word in "$@"; do printf ' [%s]' "$word"; done; printf '\n'; } >> "$STARTED"
STUB
for program in control firefox office; do printf '#!/bin/sh\n' > "$work/bin/$program"; done
printf '#!/bin/sh\n' > "$work/held/nautilus"
printf '#!/bin/sh\n' > "$work/volumes/disk0/polaris/polaris"
chmod 755 "$work/bin/polaris" "$work/bin/control" "$work/bin/firefox" "$work/bin/office" "$work/held/nautilus" "$work/volumes/disk0/polaris/polaris"
printf 'notes\n' > "$work/bin/notes"
chmod 644 "$work/bin/notes"
: > "$work/started"

if ! "$compiler" --quiet tests/454_desktop_apps_runtime.mlx -o "$work/test"; then
    echo "FAIL 454_desktop_apps_runtime did not compile"
    exit 1
fi
status=0
env -i HOME="$work/home" XDG_DATA_DIRS="$work/share" VOLUMES="$work/volumes" BUNDLES="$work/bundles" PATH="$work/bin" BIN="$work/bin" HELD="$work/held" STARTED="$work/started" "$work/test" || status=$?
if [[ $status -ne 13 ]]; then
    echo "FAIL 454_desktop_apps_runtime exited $status"
    exit 1
fi
# The three starts that had a program (launch, launchWith with a path
# that needs quoting, an action): each is nobody's child, so what polaris
# wrote is waited for.
tries=0
until (( $(wc -l < "$work/started") >= 3 )) || (( tries++ >= 100 )); do sleep 0.1; done
[[ $(sort "$work/started") == $'polaris\npolaris [--action]\npolaris [/some where/it\'s here.txt]' ]] || { echo "FAIL the starts with a program did not run it as asked: $(cat "$work/started")"; exit 1; }
[[ $(cat "$work/home/.config/mlx/dock") == $'terminal\nPolaris\norg.mlx.settings' ]] || { echo "FAIL the pins file is not what was pinned: $(cat "$work/home/.config/mlx/dock" 2>&1)"; exit 1; }
echo "ok   454_desktop_apps_runtime: an app found by the id its program gives its windows, by its entry's file name and by its StartupWMClass; two desktop entries of one program both count; its name; its icon's file (a bundle's own, a theme's); what a pin and a dropped entry stand for (the entry at the dropped path, where two answer to its name); unpinning takes every pin of an app; the pins file written into a home without .config; a program in no PATH directory on a volume (VOLUME/PROGRAM/PROGRAM); a bundle's own program (NAME.app/PROGRAM) and its Exec line from the bundle; the one search for a program (PATH, then a volume; a path; no file that cannot run and no directory); which apps can be started (those with a program in the run's PATH, one more when its program comes), a start without its program says so and starts nothing, launch, launchWith and an action start polaris; the volumes' number changes when one comes and is the same again when it went"
