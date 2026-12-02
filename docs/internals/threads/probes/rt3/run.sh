#!/bin/bash
# usage: run.sh : builds park.mlx as written and with one rule off each, runs every variant three times
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here"
variant() {
    name="$1"; from="$2"; to="$3"
    sed "s/$from/$to/" park.mlx > "park_$name.mlx"
    ./build.sh "park_$name.mlx" > /dev/null
    for run in 1 2 3; do
        timeout 300 "./park_$name" 2> "park_$name.$run.txt"
        echo "park_$name run $run: exits $?"
    done
}
variant all_on "NOTHING_TO_REPLACE" "NOTHING_TO_REPLACE"
variant no_rescan "^const RESCAN: bool = true" "const RESCAN: bool = false"
variant no_push_test "^const PUSH_TEST: bool = true" "const PUSH_TEST: bool = false"
variant no_retire_rescan "^const RETIRE_RESCAN: bool = true" "const RETIRE_RESCAN: bool = false"
variant no_inline "^const INLINE: bool = true" "const INLINE: bool = false"
sed -e "s/^const PUSH_TEST: bool = true/const PUSH_TEST: bool = false/" -e "s/^const INLINE: bool = true/const INLINE: bool = false/" park.mlx > park_round2_push.mlx
./build.sh park_round2_push.mlx > /dev/null
for run in 1 2 3; do timeout 300 ./park_round2_push 2> park_round2_push.$run.txt; echo "park_round2_push run $run: exits $?"; done
sed -e "s/^const RESCAN: bool = true/const RESCAN: bool = false/" -e "s/^const RETIRE_RESCAN: bool = true/const RETIRE_RESCAN: bool = false/" park.mlx > park_no_second_look.mlx
./build.sh park_no_second_look.mlx > /dev/null
for run in 1 2 3; do timeout 300 ./park_no_second_look 2> park_no_second_look.$run.txt; echo "park_no_second_look run $run: exits $?"; done
