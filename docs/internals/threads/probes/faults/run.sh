#!/bin/bash
# usage: run.sh [MODEL...]: builds each model of the faults' design
# (docs/internals/threads/FAULTS.md; default: all five) with this
# worktree's compiler, runs it at nice 15 for five minutes at most, one at
# a time, keeps what it printed in MODEL.txt beside it and removes the
# binary. Each model runs its rules as proposed and with each rule taken
# away; it passes, and exits 13, when the first shows no fault and every
# other is caught. run.sh exits 0 when every model passed.
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here"
models="$*"
[ -z "$models" ] && models="mark table stock holders reap"
status=0
for m in $models; do
    if ! ./build.sh "$m.mlx" > /dev/null; then
        echo "$m: does not build (see $m.log)"
        status=1
        continue
    fi
    timeout 300 nice -n 15 "./$m" > "$m.txt" 2>&1
    rc=$?
    rm -f "./$m"
    if [ $rc -eq 13 ]; then r=passes; else r=FAILS; status=1; fi
    echo "$m: exits $rc, $r ($(tail -1 "$m.txt"))"
done
exit $status
