#!/usr/bin/env bash
# Every brixOS check once, and which of them pass.
#
# Runs each tools/check_brix*.sh, one after another (their QEMU runs
# measure times: two at once on a small machine fail each other), each
# with a time limit, and says "pass", "skip", "FAIL" or "TIMEOUT" for it.
# A check that fails is run a second time before it counts: QEMU under a
# busy host misses a deadline now and then, and a second run that passes
# says so ("on its second run"). A check that says "skip" and nothing
# else did not run (what it needs is not built): that is not a pass.
#
# tools/brix_checks.expected is the list a change is held against: the
# checks that passed at the commit its first line names. Without
# --record this script exits 0 when every check listed there as passing
# passes; a check that passes and is listed as failing or skipped is
# said (record again), one that is new is said too. With --record the file is
# written from this run.
#
#   tools/check_brix_all.sh [--record] [NAME...]
#
# NAME: a check without "tools/" and ".sh" (check_brix_smp); with names
# only those run, and --record changes only their lines. The limit a
# check has is BRIX_CHECK_LIMIT seconds (2400). Each check's output is
# kept in mlx-out/brix-checks/NAME.log (NAME.2.log for a second run).
set -uo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"

expected=tools/brix_checks.expected
limit=${BRIX_CHECK_LIMIT:-2400}
logs=mlx-out/brix-checks
record=0
names=()
for argument in "$@"; do
    case "$argument" in
        --record) record=1 ;;
        -*) echo "check_brix_all.sh: unknown option $argument" >&2; exit 2 ;;
        *) names+=("$argument") ;;
    esac
done

if [ ${#names[@]} -eq 0 ]; then
    for script in tools/check_brix*.sh; do
        name=$(basename "$script" .sh)
        [ "$name" = check_brix_all ] && continue
        names+=("$name")
    done
fi
mkdir -p "$logs"

# One run of check $1 into log $2: "pass", "skip", "fail N" or "timeout".
# A check that ends well having said "skip" and no "ok" did not run (what
# it needs is not built, or not on this machine): that is not a pass.
run_once() {
    timeout --kill-after=10 "$limit" bash "tools/$1.sh" > "$2" 2>&1
    local status=$?
    if [ $status -eq 0 ]; then
        if grep -a '^skip' "$2" > /dev/null && ! grep -a '^ok ' "$2" > /dev/null; then echo skip; else echo pass; fi
    elif [ $status -eq 124 ] || [ $status -eq 137 ]; then echo timeout
    else echo "fail $status"
    fi
}

# What the expected file says of check $1: "pass", "fail" or "" (not
# listed).
listed() {
    [ -f "$expected" ] || return 0
    awk -v name="$1" '$1 == name { print $2 }' "$expected"
}

declare -A outcome
declare -A note
passed=0
failed=0
skipped=0
for name in "${names[@]}"; do
    if [ ! -f "tools/$name.sh" ]; then
        echo "check_brix_all.sh: no tools/$name.sh" >&2
        exit 2
    fi
    started=$(date +%s)
    result=$(run_once "$name" "$logs/$name.log")
    note[$name]=""
    if [ "$result" != pass ] && [ "$result" != skip ]; then
        first=$result
        result=$(run_once "$name" "$logs/$name.2.log")
        if [ "$result" = pass ]; then note[$name]=" (on its second run; the first: $first)"; fi
    fi
    seconds=$(( $(date +%s) - started ))
    case "$result" in
        pass)
            outcome[$name]=pass
            passed=$((passed + 1))
            echo "pass     $name (${seconds} s)${note[$name]}"
            ;;
        skip)
            outcome[$name]=skip
            skipped=$((skipped + 1))
            echo "skip     $name ($(grep -a -m 1 '^skip' "$logs/$name.log" | cut -c1-120))"
            ;;
        timeout)
            outcome[$name]=fail
            failed=$((failed + 1))
            echo "TIMEOUT  $name (more than ${limit} s, twice)"
            ;;
        *)
            outcome[$name]=fail
            failed=$((failed + 1))
            echo "FAIL     $name (exit ${result#fail }, twice; $logs/$name.2.log)"
            ;;
    esac
done

if [ $record -eq 1 ]; then
    # The lines of the checks that did not run now are kept.
    kept=$(mktemp)
    if [ -f "$expected" ]; then
        while read -r name state rest; do
            case "$name" in ''|'#'*) continue ;; esac
            [ -n "${outcome[$name]:-}" ] && continue
            [ -f "tools/$name.sh" ] || continue
            echo "$name $state" >> "$kept"
        done < "$expected"
    fi
    for name in "${names[@]}"; do echo "$name ${outcome[$name]}" >> "$kept"; done
    {
        echo "# The brixOS checks and whether each passes, at $(git rev-parse --short HEAD) (tools/check_brix_all.sh --record)."
        sort "$kept"
    } > "$expected"
    rm -f "$kept"
    echo "recorded: $passed pass, $failed fail, $skipped skipped ($expected)"
    exit 0
fi

# Held against the list.
worse=0
for name in "${names[@]}"; do
    was=$(listed "$name")
    now=${outcome[$name]}
    if [ -z "$was" ]; then
        echo "note: $name is not in $expected ($now now): record it"
    elif [ "$was" = pass ] && [ "$now" != pass ]; then
        echo "WORSE: $name passed at the recorded commit and now: $now"
        worse=$((worse + 1))
    elif [ "$was" != pass ] && [ "$now" = pass ]; then
        echo "note: $name did not pass at the recorded commit ($was) and passes now: record it"
    fi
done
if [ $worse -ne 0 ]; then
    echo "check_brix_all.sh: $worse of the checks that passed do not pass now"
    exit 1
fi
echo "check_brix_all.sh: every check that passed at the recorded commit passes ($passed pass, $failed fail, $skipped skipped)"
