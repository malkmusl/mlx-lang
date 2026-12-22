#!/bin/bash
# usage: run.sh [joinword|steal|deque|work|help|rt3]... : builds the gate G3
# models as written and with one rule off each, runs each once (they are
# exhaustive: one run takes every interleaving of the model), each bounded to
# 300 s, and prints the exit codes (13: every state passes; 2: a fault, with
# its interleaving in the .txt; 3: the room for states was full). With no
# argument it runs all of them, rt3 last: rt3 is ../rt3/run.sh, the park model
# with its join round on host threads, every variant three times (up to an
# hour on a loaded machine). The variants' sources are written next to the models
# (their imports are relative); the programs and their output go to $OUT
# (default: here).
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here"
out="${OUT:-$here}"
mkdir -p "$out"
models="${*:-joinword steal deque work help rt3}"
variant() {
    model="$1"; name="$2"; rule="$3"
    if [ -z "$rule" ]; then cp "$model.mlx" "${model}_$name.mlx"
    else sed "s/^const $rule: bool = true/const $rule: bool = false/" "$model.mlx" > "${model}_$name.mlx"; fi
    ./build.sh "${model}_$name.mlx" > /dev/null
    start=$(date +%s.%N)
    nice -n 15 timeout 300 "$out/${model}_$name" > "$out/${model}_$name.txt" 2>&1
    code=$?
    end=$(date +%s.%N)
    printf "%s: exits %s (%.1f s)\n" "${model}_$name" "$code" "$(echo "$end - $start" | bc)"
}
for model in $models; do
    case "$model" in
    rt3)
        OUT="$out" ../rt3/run.sh
        ;;
    joinword)
        variant joinword all_on
        variant joinword no_join_counts JOIN_COUNTS
        variant joinword no_bit_cas BIT_CAS
        variant joinword no_finish_xchg FINISH_XCHG
        variant joinword no_finish_wake FINISH_WAKE
        variant joinword no_recheck RECHECK
        variant joinword no_finish_last FINISH_LAST
        ;;
    steal)
        variant steal all_on
        variant steal no_entry_gen ENTRY_GEN
        variant steal no_type_stable TYPE_STABLE
        variant steal no_keep_buffer KEEP_BUFFER
        variant steal no_keep_index KEEP_INDEX
        variant steal no_claim_first CLAIM_FIRST
        variant steal no_take_claims TAKE_CLAIMS
        variant steal no_push_order PUSH_ORDER
        variant steal no_pop_order POP_ORDER
        variant steal no_steal_order STEAL_ORDER
        # the wider bound: three steals a thief, room for 2^23 states kept
        # whole (some 400 MB) behind an index of 2^24
        sed -e "s/^const ATTEMPTS: u8 = 2/const ATTEMPTS: u8 = 3/" -e "s/^const TABLE: usize = 1 << 22/const TABLE: usize = 1 << 24/" -e "s/^const CAP: usize = 1 << 21/const CAP: usize = 1 << 23/" steal.mlx > steal_wide.mlx
        variant steal_wide all_on
        ;;
    deque)
        # section 6: a second grow, half thefts, the slot handed to another thread
        variant deque all_on
        variant deque no_keep_buffer KEEP_BUFFER
        variant deque no_keep_all KEEP_ALL
        variant deque no_keep_index KEEP_INDEX
        variant deque no_give_last GIVE_LAST
        variant deque no_half_single HALF_SINGLE
        variant deque no_half_claims HALF_CLAIMS
        ;;
    work)
        # section 6: the WORK flag, S4's groups
        variant work all_on
        variant work no_push_sets PUSH_SETS
        variant work no_clear_first CLEAR_FIRST
        variant work no_look_sets LOOK_SETS
        variant work no_blocker_test BLOCKER_TEST
        variant work no_retire_other RETIRE_OTHER
        # the check of the follow-up: scenario C (the other group's worker
        # running at the blocker's test) hangs with RETIRE_OTHER alone; the
        # owner's other choice, a retirement that tests every group, alone
        variant work no_park_tests PARK_TESTS
        sed -e "s/^const RETIRE_OTHER: bool = true/const RETIRE_OTHER: bool = false/" -e "s/^const PARK_TESTS: bool = true/const PARK_TESTS: bool = false/" -e "s/^const RETIRE_TESTS: bool = false/const RETIRE_TESTS: bool = true/" work.mlx > work_retire_tests.mlx
        variant work_retire_tests all_on
        ;;
    help)
        # section 6: the join's step 3. As written it exits 2 in scenario B
        # (the finding G3.10); scenario A alone, and both without step 3, 13
        variant help all_on
        variant help scenario_a SCENARIO_B
        variant help no_help HELP
        variant help no_help_claims HELP_CLAIMS
        variant help no_help_recheck HELP_RECHECK
        ;;
    esac
done
