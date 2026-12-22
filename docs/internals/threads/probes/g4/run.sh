#!/bin/bash
# usage: run.sh [part1_wait|part2_move]: builds each model of gate G4's
# parts (1) and (2) with this worktree's compiler, runs it (at nice 15, five
# minutes at most), keeps what it printed in NAME.txt beside it, and removes
# the binary. A model runs itself as proposed and with each of its ordering
# rules removed, and exits 0 when the first shows no fault and every other
# is caught.
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here"
status=0
for v in ${@:-part1_wait part2_move}; do
    if ! ./build.sh "$v.mlx" > /dev/null; then
        echo "$v: does not build (see $v.log)"
        status=1
        continue
    fi
    nice -n 15 timeout 300 "./$v" > "$v.txt"
    rc=$?
    rm -f "./$v"
    echo "$v: exits $rc ($(tail -1 "$v.txt"))"
    [ $rc -eq 0 ] || status=1
done
exit $status
