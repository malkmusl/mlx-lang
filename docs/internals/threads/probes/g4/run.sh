#!/bin/bash
# usage: run.sh [MODEL...]: builds each of gate G4's models (default: all
# twelve: the six of the first round, the five of the follow-up, and the
# look before the halt that came after the gate) with
# this worktree's compiler, runs it at nice 15 for five minutes at most,
# one at a time, keeps what it printed in MODEL.txt beside it and removes
# the binary. Each model runs its rules as proposed and with each rule
# taken away; it passes when the first shows no fault and every other is
# caught. part1_wait and part2_move then exit 0, the others exit 13.
# run.sh exits 0 when every model passed.
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here"
models="$*"
[ -z "$models" ] && models="part1_wait part2_move part3_spin part4_pcid part4_end part5_idle f7_take r5_on r1_event l1_relend open_cases part6_look"
status=0
for m in $models; do
    case $m in
        part1_wait|part2_move) want=0 ;;
        *) want=13 ;;
    esac
    if ! ./build.sh "$m.mlx" > /dev/null; then
        echo "$m: does not build (see $m.log)"
        status=1
        continue
    fi
    timeout 300 nice -n 15 "./$m" > "$m.txt" 2>&1
    rc=$?
    rm -f "./$m"
    if [ $rc -eq $want ]; then r=passes; else r=FAILS; status=1; fi
    echo "$m: exits $rc, $r ($(tail -1 "$m.txt"))"
done
exit $status
