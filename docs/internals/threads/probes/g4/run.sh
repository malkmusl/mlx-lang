#!/bin/bash
# usage: run.sh [MODEL...]: builds and runs gate G4's models of parts 3 to 5
# (default: all four), each under nice and bounded to 300 seconds; each
# model runs its rules as written and with each rule taken away, and exits
# 13 when every run found what it must. Output in MODEL.txt beside it.
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here"
models="$*"
[ -z "$models" ] && models="part3_spin part4_pcid part4_end part5_idle"
failed=0
for m in $models; do
    [ -f "$m.mlx" ] || continue
    ./build.sh "$m.mlx" > "$m.build.txt"
    if [ ! -x "$m" ]; then cat "$m.build.txt"; failed=1; continue; fi
    timeout 300 nice -n 15 "./$m" > "$m.txt" 2>&1
    rc=$?
    echo "$m: exits $rc"
    [ $rc -eq 13 ] || failed=1
done
exit $failed
