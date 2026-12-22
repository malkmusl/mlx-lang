#!/bin/bash
# usage: run.sh [VARIANT...] : builds park.mlx as written and with one rule off each (or
# two, where named), runs every variant three times, each run bounded to 300 s.
# The variants' sources are written here; the programs and their output go
# to $OUT (default: here).
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here"
out="${OUT:-$here}"
mkdir -p "$out"
# (run.sh NAME... runs only those variants.)
only=" $* "
variant() {
    name="$1"; shift
    if [ "$only" != "  " ] && [[ "$only" != *" $name "* ]]; then return; fi
    args=()
    for rule in "$@"; do args+=(-e "s/^const $rule: bool = true/const $rule: bool = false/"); done
    if [ ${#args[@]} -eq 0 ]; then cp park.mlx "park_$name.mlx"; else sed "${args[@]}" park.mlx > "park_$name.mlx"; fi
    ./build.sh "park_$name.mlx" > /dev/null
    for run in 1 2 3; do
        nice -n 15 timeout 300 "$out/park_$name" 2> "$out/park_$name.$run.txt"
        echo "park_$name run $run: exits $?"
    done
}
variant all_on
variant no_rescan RESCAN
variant no_push_test PUSH_TEST
variant no_retire_rescan RETIRE_RESCAN
variant no_inline INLINE
variant round2_push PUSH_TEST INLINE
variant no_second_look RESCAN RETIRE_RESCAN
# gate G3: the join round's rules
variant no_join_counts JOIN_COUNTS
variant no_bit_cas BIT_CAS
variant no_finish_xchg FINISH_XCHG
variant no_finish_wake FINISH_WAKE
variant no_recheck RECHECK
