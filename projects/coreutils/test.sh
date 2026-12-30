#!/usr/bin/env bash
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/../.." && pwd)
bin_dir=${MLX_COREUTILS_BIN_DIR:-"$repo_root/mlx-out/bin/coreutils"}
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    exit 1
}

compare_wc() {
    local path=$1
    local mlx_lines mlx_words mlx_bytes mlx_name
    local gnu_lines gnu_words gnu_bytes gnu_name
    read -r mlx_lines mlx_words mlx_bytes mlx_name < <(LC_ALL=C "$bin_dir/wc" "$path")
    read -r gnu_lines gnu_words gnu_bytes gnu_name < <(LC_ALL=C /usr/bin/wc "$path")
    [[ "$mlx_lines" == "$gnu_lines" && "$mlx_words" == "$gnu_words" &&
       "$mlx_bytes" == "$gnu_bytes" && "$mlx_name" == "$gnu_name" ]]
}

compare_wc_flags() {
    LC_ALL=C "$bin_dir/wc" "$@" > "$work_dir/actual" || return 1
    LC_ALL=C /usr/bin/wc "$@" > "$work_dir/expected" || return 1
    cmp "$work_dir/actual" "$work_dir/expected"
}

compare_basename() {
    "$bin_dir/basename" "$@" > "$work_dir/actual"
    /usr/bin/basename "$@" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected"
}

compare_dirname() {
    "$bin_dir/dirname" "$@" > "$work_dir/actual"
    /usr/bin/dirname "$@" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected"
}

compare_head() {
    "$bin_dir/head" "$@" > "$work_dir/actual" || return 1
    /usr/bin/head "$@" > "$work_dir/expected" || return 1
    cmp "$work_dir/actual" "$work_dir/expected"
}

compare_tail() {
    "$bin_dir/tail" "$@" > "$work_dir/actual" || return 1
    /usr/bin/tail "$@" > "$work_dir/expected" || return 1
    cmp "$work_dir/actual" "$work_dir/expected"
}

compare_uname() {
    "$bin_dir/uname" "$@" > "$work_dir/actual" || return 1
    /usr/bin/uname "$@" > "$work_dir/expected" || return 1
    # Debian's and Fedora's uname are patched to print the machine for -p
    # and -i (GNU's own prints "unknown", and -a leaves unknown out): the
    # expected -a without those two then.
    if [[ "$(/usr/bin/uname -p)" != unknown ]]; then
        local machine
        machine=$(/usr/bin/uname -m)
        if [[ "$*" == -a ]]; then
            sed -i "s/ $machine $machine $machine / $machine /" "$work_dir/expected"
        elif [[ "$*" == *-p* || "$*" == *-i* ]]; then
            # The fields in uname's order, -p and -i as GNU prints them.
            local field fields=()
            for field in s n r v m p i o; do
                [[ " $* " == *" -$field "* ]] || continue
                if [[ $field == p || $field == i ]]; then fields+=(unknown); else fields+=("$(/usr/bin/uname "-$field")"); fi
            done
            echo "${fields[*]}" > "$work_dir/expected"
        fi
    fi
    cmp "$work_dir/actual" "$work_dir/expected"
}

compare_printenv() {
    local mlx_status gnu_status
    set +e
    /usr/bin/env -i ALPHA=one EMPTY= ZED=last "$bin_dir/printenv" "$@" > "$work_dir/actual"
    mlx_status=$?
    /usr/bin/env -i ALPHA=one EMPTY= ZED=last /usr/bin/printenv "$@" > "$work_dir/expected"
    gnu_status=$?
    set -e
    [[ "$mlx_status" -eq "$gnu_status" ]] || return 1
    cmp "$work_dir/actual" "$work_dir/expected"
}

compare_echo() {
    "$bin_dir/echo" "$@" > "$work_dir/actual"
    /usr/bin/echo "$@" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected"
}

compare_cat() {
    LC_ALL=C "$bin_dir/cat" "$@" > "$work_dir/actual" || return 1
    LC_ALL=C /usr/bin/cat "$@" > "$work_dir/expected" || return 1
    cmp "$work_dir/actual" "$work_dir/expected"
}

compare_yes() {
    set +o pipefail
    "$bin_dir/yes" "$@" | /usr/bin/head -c 4096 > "$work_dir/actual"
    local mlx_reader_status=${PIPESTATUS[1]}
    /usr/bin/yes "$@" | /usr/bin/head -c 4096 > "$work_dir/expected"
    local gnu_reader_status=${PIPESTATUS[1]}
    set -o pipefail
    [[ "$mlx_reader_status" -eq 0 && "$gnu_reader_status" -eq 0 ]] || return 1
    cmp "$work_dir/actual" "$work_dir/expected"
}

"$bin_dir/true" || fail 'true returned a failure status'
"$bin_dir/true" ignored operands || fail 'true rejected ignored operands'
"$bin_dir/true" --help > "$work_dir/actual" || fail 'true --help failed'
grep -q '^Usage: true' "$work_dir/actual" || fail 'true --help output differs'
"$bin_dir/true" --version > "$work_dir/actual" || fail 'true --version failed'
grep -q '^mlx true ' "$work_dir/actual" || fail 'true --version output differs'
if "$bin_dir/false"; then
    fail 'false returned success'
elif [[ $? -ne 1 ]]; then
    fail 'false did not return status 1'
fi
if "$bin_dir/false" ignored operands; then
    fail 'false accepted ignored operands with success'
elif [[ $? -ne 1 ]]; then
    fail 'false ignored operands changed status'
fi
"$bin_dir/false" --help > "$work_dir/actual" || fail 'false --help failed'
grep -q '^Usage: false' "$work_dir/actual" || fail 'false --help output differs'
"$bin_dir/false" --version > "$work_dir/actual" || fail 'false --version failed'
grep -q '^mlx false ' "$work_dir/actual" || fail 'false --version output differs'

"$bin_dir/echo" alpha beta > "$work_dir/actual"
/usr/bin/echo alpha beta > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'echo output differs'

"$bin_dir/echo" -n alpha beta > "$work_dir/actual"
/usr/bin/echo -n alpha beta > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'echo -n output differs'

"$bin_dir/echo" -- alpha > "$work_dir/actual"
/usr/bin/echo -- alpha > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'echo -- output differs'
compare_echo -e 'one\ntwo' || fail 'echo newline escape differs'
compare_echo -ne 'tab\tvalue' || fail 'echo combined options differ'
compare_echo -n -e 'hex=\x41 octal=\0102' || fail 'echo numeric escapes differ'
compare_echo -e 'alert=\a back=\b escape=\e form=\f return=\r vertical=\v slash=\\' || fail 'echo control escapes differ'
compare_echo -e 'stop\cignored' trailing || fail 'echo stop escape differs'
compare_echo -e -E 'literal\nvalue' || fail 'echo escape disabling differs'
compare_echo -unknown value || fail 'echo unknown option operand differs'

printf 'alpha beta\ngamma\n' > "$work_dir/a"
printf 'delta\n' > "$work_dir/b"
"$bin_dir/cat" "$work_dir/a" "$work_dir/b" > "$work_dir/actual"
/usr/bin/cat "$work_dir/a" "$work_dir/b" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'cat file output differs'

printf 'middle\n' | "$bin_dir/cat" "$work_dir/a" - "$work_dir/b" > "$work_dir/actual"
printf 'alpha beta\ngamma\nmiddle\ndelta\n' > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'cat stdin output differs'

printf 'stdin through --\n' | "$bin_dir/cat" -- > "$work_dir/actual"
printf 'stdin through --\n' > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'cat -- stdin output differs'

printf '\nfirst\n\n\nsecond\tcolumn\n' > "$work_dir/cat-flags-a"
printf 'third\n\001\177\200\377\n' > "$work_dir/cat-flags-b"
compare_cat -n "$work_dir/cat-flags-a" "$work_dir/cat-flags-b" || fail 'cat line numbering differs'
compare_cat -b "$work_dir/cat-flags-a" || fail 'cat nonblank numbering differs'
compare_cat -s "$work_dir/cat-flags-a" || fail 'cat blank squeezing differs'
compare_cat -E "$work_dir/cat-flags-a" || fail 'cat end markers differ'
compare_cat -T "$work_dir/cat-flags-a" || fail 'cat tab markers differ'
compare_cat -v "$work_dir/cat-flags-b" || fail 'cat nonprinting output differs'
compare_cat -A "$work_dir/cat-flags-a" "$work_dir/cat-flags-b" || fail 'cat show-all differs'
compare_cat -benstuvET "$work_dir/cat-flags-a" || fail 'cat combined flags differ'
compare_cat --number --squeeze-blank --show-ends "$work_dir/cat-flags-a" || fail 'cat long flags differ'
if "$bin_dir/cat" --unknown "$work_dir/cat-flags-a" >/dev/null 2>&1; then
    fail 'cat accepted an unknown option'
fi

"$bin_dir/wc" "$work_dir/a" > "$work_dir/actual"
read -r lines words bytes name < "$work_dir/actual"
[[ "$lines" == 2 && "$words" == 3 && "$bytes" == 17 && "$name" == "$work_dir/a" ]] || \
    fail 'wc default counts differ'

printf 'one two\nthree' | "$bin_dir/wc" -l -w -c > "$work_dir/actual"
read -r lines words bytes < "$work_dir/actual"
[[ "$lines" == 1 && "$words" == 3 && "$bytes" == 13 ]] || fail 'wc stdin counts differ'

"$bin_dir/wc" -c "$work_dir/a" "$work_dir/b" > "$work_dir/actual"
read -r bytes name < <(tail -n 1 "$work_dir/actual")
[[ "$bytes" == 23 && "$name" == total ]] || fail 'wc total differs'

# Words as GNU coreutils 9.11 counts them (older wc, 9.4 for one, differ:
# it let 0xA0 join words and controls start none): white space is 9 to 13,
# the space and, in the C locale, 0xA0; in UTF-8 Unicode's spaces and the
# no-break ones; anything else, a control or an encoding error too, is part
# of a word.
printf 'a b\tc\nd\ve\ff\rg\240h\n' > "$work_dir/whitespace"
[[ "$(LC_ALL=C "$bin_dir/wc" < "$work_dir/whitespace" | tr -s ' ')" == ' 2 8 16' ]] || fail 'wc whitespace classification differs'
printf '\001 x\177y \200' > "$work_dir/words"
[[ "$(LC_ALL=C "$bin_dir/wc" -w < "$work_dir/words")" == 3 ]] || fail 'wc counts controls as no word'
printf 'a\302\240b \342\200\203c \377d\302' > "$work_dir/words"
[[ "$(LC_ALL=C.UTF-8 "$bin_dir/wc" -w < "$work_dir/words")" == 4 && "$(LC_ALL=C.UTF-8 "$bin_dir/wc" -m < "$work_dir/words")" == 8 ]] || fail 'wc UTF-8 words or characters differ'
printf 'ab\tcd\n12345\nlast' > "$work_dir/wc-flags"
compare_wc_flags -m "$work_dir/wc-flags" || fail 'wc character count differs'
compare_wc_flags -L "$work_dir/wc-flags" || fail 'wc maximum line length differs'
compare_wc_flags -lwmcL "$work_dir/wc-flags" || fail 'wc combined counts differ'
compare_wc_flags --lines --words --chars --bytes --max-line-length "$work_dir/wc-flags" || fail 'wc long count flags differ'
printf 'x\342\202\254y\n' > "$work_dir/wc-utf8"
LC_ALL=C.UTF-8 "$bin_dir/wc" -m "$work_dir/wc-utf8" > "$work_dir/actual"
LC_ALL=C.UTF-8 /usr/bin/wc -m "$work_dir/wc-utf8" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'wc UTF-8 character count differs'
printf '%s\0%s\0' "$work_dir/a" "$work_dir/b" > "$work_dir/wc-files0"
compare_wc_flags -c --files0-from="$work_dir/wc-files0" || fail 'wc files0 input differs'
compare_wc_flags -c --total=always "$work_dir/a" || fail 'wc always total differs'
compare_wc_flags -c --total=only "$work_dir/a" "$work_dir/b" || fail 'wc only total differs'
compare_wc_flags -c --total=never "$work_dir/a" "$work_dir/b" || fail 'wc never total differs'
LC_ALL=C "$bin_dir/wc" --debug -l "$work_dir/a" > "$work_dir/actual" 2> "$work_dir/wc-debug"
grep -q 'wc:' "$work_dir/wc-debug" || fail 'wc --debug emitted no strategy diagnostic'
if "$bin_dir/wc" --files0-from="$work_dir/wc-files0" "$work_dir/a" >/dev/null 2>&1; then
    fail 'wc combined files0 and operands'
fi

dd if=/dev/urandom of="$work_dir/random" bs=64K count=1 status=none
# Words of 9.11 from any wc: every byte that is not white space (9 to 13,
# the space, 0xA0) as an 'x', 0xA0 as a space.
read -r random_lines random_words random_bytes _ < <(LC_ALL=C "$bin_dir/wc" "$work_dir/random")
expected_words=$(LC_ALL=C tr -c ' \t\n\v\f\r\240' 'x' < "$work_dir/random" | LC_ALL=C tr '\240' ' ' | LC_ALL=C /usr/bin/wc -w)
[[ "$random_lines" == "$(LC_ALL=C /usr/bin/wc -l < "$work_dir/random")" && "$random_bytes" == 65536 && "$random_words" == "$expected_words" ]] || fail 'wc binary input counts differ'

"$bin_dir/pwd" -P > "$work_dir/actual"
/usr/bin/pwd -P > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'pwd -P output differs'

ln -s "$repo_root" "$work_dir/logical"
(
    cd "$work_dir/logical"
    PWD="$work_dir/logical" "$bin_dir/pwd" -L
) > "$work_dir/actual"
printf '%s/logical\n' "$work_dir" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'pwd -L output differs'

(
    umask 000
    "$bin_dir/mkdir" -m 750 "$work_dir/mode-dir"
)
[[ "$(stat -c %a "$work_dir/mode-dir")" == 750 ]] || fail 'mkdir -m mode differs'

(
    umask 077
    "$bin_dir/mkdir" -m 'u=rwx,g=rx,o=' "$work_dir/mode-symbolic"
    "$bin_dir/mkdir" -m 000 "$work_dir/mode-zero"
    "$bin_dir/mkdir" -p -m 750 "$work_dir/mode-parents/child"
)
[[ "$(stat -c %a "$work_dir/mode-symbolic")" == 750 ]] || fail 'mkdir symbolic mode differs'
[[ "$(stat -c %a "$work_dir/mode-zero")" == 0 ]] || fail 'mkdir zero mode differs'
[[ "$(stat -c %a "$work_dir/mode-parents")" == 700 ]] || fail 'mkdir parent mode should follow umask'
[[ "$(stat -c %a "$work_dir/mode-parents/child")" == 750 ]] || fail 'mkdir final parent mode differs'
(
    umask 027
    "$bin_dir/mkdir" -m '=rw' "$work_dir/mode-implicit-who"
)
[[ "$(stat -c %a "$work_dir/mode-implicit-who")" == 640 ]] || fail 'mkdir implicit symbolic who ignored umask'
"$bin_dir/mkdir" -Z "$work_dir/mode-context-default"
"$bin_dir/mkdir" --context=mlx-test "$work_dir/mode-context-explicit" 2> "$work_dir/mkdir-context-warning"
[[ -d "$work_dir/mode-context-default" && -d "$work_dir/mode-context-explicit" ]] || fail 'mkdir context flags failed'
if [[ ! -e /sys/fs/selinux/enforce && ! -e /sys/fs/smackfs ]]; then
    grep -q 'warning: ignoring --context' "$work_dir/mkdir-context-warning" || fail 'mkdir omitted unsupported context warning'
fi

"$bin_dir/mkdir" -p "$work_dir/parents/child/leaf"
[[ -d "$work_dir/parents/child/leaf" ]] || fail 'mkdir -p did not create parents'

"$bin_dir/rmdir" "$work_dir/mode-dir"
[[ ! -e "$work_dir/mode-dir" ]] || fail 'rmdir did not remove an empty directory'

(
    cd "$work_dir"
    "$bin_dir/rmdir" -p parents/child/leaf
)
[[ ! -e "$work_dir/parents" ]] || fail 'rmdir -p did not remove parents'

compare_basename /usr/bin/sort || fail 'basename path output differs'
compare_basename /usr/bin/sort sort || fail 'basename suffix output differs'
compare_basename / || fail 'basename root output differs'
compare_basename /a/b/// || fail 'basename trailing slash output differs'
compare_basename -a foo/bar baz.txt / || fail 'basename -a output differs'
compare_basename -s .txt foo.txt bar.txt || fail 'basename -s output differs'
compare_basename -s.txt foo.txt bar.txt || fail 'basename attached suffix output differs'
compare_basename -- -strange || fail 'basename -- output differs'
"$bin_dir/basename" -az foo/bar baz > "$work_dir/actual"
/usr/bin/basename -az foo/bar baz > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'basename -z output differs'

compare_dirname /usr/bin/sort || fail 'dirname path output differs'
compare_dirname /usr/bin/ / /a foo ./foo ../foo a//b// || fail 'dirname multiple path output differs'
compare_dirname -- -strange || fail 'dirname -- output differs'
"$bin_dir/dirname" -z /usr/bin/sort foo > "$work_dir/actual"
/usr/bin/dirname -z /usr/bin/sort foo > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'dirname -z output differs'

printf '01\n02\n03\n04\n05\n06\n07\n08\n09\n10\n11\n12\n' > "$work_dir/head-a"
printf 'alpha\nbeta\ngamma\n' > "$work_dir/head-b"
compare_head "$work_dir/head-a" || fail 'head default output differs'
compare_head -n 2 "$work_dir/head-a" || fail 'head -n output differs'
compare_head -n2 "$work_dir/head-a" || fail 'head attached line count differs'
compare_head --lines=3 "$work_dir/head-a" || fail 'head --lines output differs'
compare_head -n 0 "$work_dir/head-a" || fail 'head zero line count differs'
compare_head -c 7 "$work_dir/head-a" || fail 'head -c output differs'
compare_head --bytes=5 "$work_dir/head-a" || fail 'head --bytes output differs'
compare_head -n -2 "$work_dir/head-a" || fail 'head negative line count differs'
compare_head --lines=-3 "$work_dir/head-a" || fail 'head long negative line count differs'
compare_head -c -7 "$work_dir/head-a" || fail 'head negative byte count differs'
compare_head -c 1K "$work_dir/head-a" || fail 'head binary suffix count differs'
compare_head -c 0 "$work_dir/head-a" || fail 'head zero byte count differs'
compare_head -n 1 "$work_dir/head-a" "$work_dir/head-b" || fail 'head multiple-file headers differ'
compare_head -q -n 1 "$work_dir/head-a" "$work_dir/head-b" || fail 'head quiet output differs'
compare_head -v -n 1 "$work_dir/head-a" || fail 'head verbose output differs'
printf 'left\nright\nlast\n' | to_end "$bin_dir/head" -n 2 > "$work_dir/actual"
printf 'left\nright\nlast\n' | to_end /usr/bin/head -n 2 > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'head stdin output differs'
printf 'one\0two\0three\0' > "$work_dir/head-zero"
"$bin_dir/head" -z -n 2 "$work_dir/head-zero" > "$work_dir/actual"
/usr/bin/head -z -n 2 "$work_dir/head-zero" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'head zero-terminated output differs'
if "$bin_dir/head" -n 18446744073709551616 "$work_dir/head-a" >/dev/null 2>&1; then
    fail 'head accepted an overflowing count'
fi
if "$bin_dir/head" "$work_dir/missing-head-input" >/dev/null 2>&1; then
    fail 'head accepted a missing input file'
fi

printf 'tee stdin\nsecond line\n' | "$bin_dir/tee" > "$work_dir/actual"
printf 'tee stdin\nsecond line\n' > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'tee stdout output differs'

printf 'one target\n' | "$bin_dir/tee" "$work_dir/tee-a" > "$work_dir/actual"
printf 'one target\n' > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'tee stdout with target differs'
cmp "$work_dir/tee-a" "$work_dir/expected" || fail 'tee target output differs'

printf 'multiple targets\n' | "$bin_dir/tee" "$work_dir/tee-a" "$work_dir/tee-b" > "$work_dir/actual"
cmp "$work_dir/tee-a" "$work_dir/actual" || fail 'tee first multiple target differs'
cmp "$work_dir/tee-b" "$work_dir/actual" || fail 'tee second multiple target differs'

printf 'before\n' > "$work_dir/tee-append"
printf 'after\n' | "$bin_dir/tee" -a "$work_dir/tee-append" > "$work_dir/actual"
printf 'before\nafter\n' > "$work_dir/expected"
cmp "$work_dir/tee-append" "$work_dir/expected" || fail 'tee append output differs'

(
    cd "$work_dir"
    printf 'dash target\n' | "$bin_dir/tee" -- -output >/dev/null
)
printf 'dash target\n' > "$work_dir/expected"
cmp "$work_dir/-output" "$work_dir/expected" || fail 'tee -- target differs'
if printf 'error path\n' | "$bin_dir/tee" "$work_dir/missing/target" >"$work_dir/actual" 2>/dev/null; then
    fail 'tee accepted an unopenable output'
fi
printf 'error path\n' > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'tee lost stdout after an output-open error'
for tee_mode in -i -p --output-error=warn --output-error=warn-nopipe --output-error=exit --output-error=exit-nopipe; do
    printf 'mode output\n' | "$bin_dir/tee" "$tee_mode" > "$work_dir/actual"
    printf 'mode output\n' | /usr/bin/tee "$tee_mode" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "tee $tee_mode output differs"
done
if "$bin_dir/tee" --output-error=invalid </dev/null >/dev/null 2>&1; then
    fail 'tee accepted an invalid output-error mode'
fi
set +e
set +o pipefail
/usr/bin/yes x | "$bin_dir/tee" -p | /usr/bin/head -c 1 >/dev/null
tee_pipe_status=${PIPESTATUS[1]}
set -o pipefail
set -e
[[ "$tee_pipe_status" -eq 0 ]] || fail 'tee -p did not handle a closed pipe'

compare_yes || fail 'yes default output differs'
compare_yes hello || fail 'yes single-string output differs'
compare_yes hello mlx world || fail 'yes joined-string output differs'
compare_yes -- -value || fail 'yes -- output differs'
set +e
/usr/bin/timeout 1 "$bin_dir/yes" -n >/dev/null 2>&1
yes_invalid_status=$?
set -e
[[ "$yes_invalid_status" -eq 1 ]] || fail 'yes accepted an unknown option'

"$bin_dir/sleep" 0
"$bin_dir/sleep" 0s 0m 0h 0d
sleep_started=$(date +%s%N)
"$bin_dir/sleep" 0.02s 0.01s
sleep_elapsed=$(( $(date +%s%N) - sleep_started ))
[[ "$sleep_elapsed" -ge 20000000 && "$sleep_elapsed" -lt 2000000000 ]] || fail 'sleep decimal duration differs'
if "$bin_dir/sleep" invalid >/dev/null 2>&1; then
    fail 'sleep accepted an invalid duration'
fi
if "$bin_dir/sleep" 18446744073709551615d >/dev/null 2>&1; then
    fail 'sleep accepted an overflowing duration'
fi

printf '01\n02\n03\n04\n05\n06\n07\n08\n09\n10\n11\n12\n' > "$work_dir/tail-a"
printf 'alpha\nbeta\ngamma' > "$work_dir/tail-b"
compare_tail "$work_dir/tail-a" || fail 'tail default output differs'
compare_tail -n 2 "$work_dir/tail-a" || fail 'tail -n output differs'
compare_tail -n2 "$work_dir/tail-b" || fail 'tail attached line count differs'
compare_tail -2 "$work_dir/tail-a" || fail 'tail historical line count differs'
compare_tail --lines=3 "$work_dir/tail-b" || fail 'tail --lines output differs'
compare_tail -n 0 "$work_dir/tail-a" || fail 'tail zero line count differs'
compare_tail -c 7 "$work_dir/tail-a" || fail 'tail -c output differs'
compare_tail --bytes=5 "$work_dir/tail-b" || fail 'tail --bytes output differs'
compare_tail -n +2 "$work_dir/tail-a" || fail 'tail line start offset differs'
compare_tail --lines=+3 "$work_dir/tail-b" || fail 'tail attached line start differs'
compare_tail -c +3 "$work_dir/tail-a" || fail 'tail byte start offset differs'
compare_tail -c 1K "$work_dir/tail-a" || fail 'tail binary suffix count differs'
compare_tail -n 2KB "$work_dir/tail-b" || fail 'tail decimal suffix count differs'
compare_tail -q -n 1 "$work_dir/tail-a" "$work_dir/tail-b" || fail 'tail quiet output differs'
compare_tail -v -n 1 "$work_dir/tail-a" || fail 'tail verbose output differs'
printf 'left\nright\nlast' | "$bin_dir/tail" -n 2 > "$work_dir/actual"
printf 'left\nright\nlast' | /usr/bin/tail -n 2 > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'tail stdin output differs'
printf 'one\0two\0three' > "$work_dir/tail-zero"
"$bin_dir/tail" -z -n 2 "$work_dir/tail-zero" > "$work_dir/actual"
/usr/bin/tail -z -n 2 "$work_dir/tail-zero" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'tail zero-terminated output differs'
if "$bin_dir/tail" -n 18446744073709551616 "$work_dir/tail-a" >/dev/null 2>&1; then
    fail 'tail accepted an overflowing count'
fi
if "$bin_dir/tail" "$work_dir/missing-tail-input" >/dev/null 2>&1; then
    fail 'tail accepted a missing input file'
fi
timeout 3 "$bin_dir/tail" --pid=999999 -f -s 0.01 "$work_dir/tail-a" > "$work_dir/actual"
/usr/bin/tail --pid=999999 -f -s 0.01 "$work_dir/tail-a" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'tail descriptor follow output differs'
timeout 3 "$bin_dir/tail" --debug --pid=999999 -F -s 0.01 "$work_dir/tail-b" > "$work_dir/actual" 2> "$work_dir/tail-debug"
/usr/bin/tail --pid=999999 -F -s 0.01 "$work_dir/tail-b" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'tail name follow output differs'
grep -q 'tail:' "$work_dir/tail-debug" || fail 'tail --debug emitted no strategy diagnostic'
printf 'follow-start\n' > "$work_dir/tail-follow"
(
    sleep 0.05
    printf 'follow-next\n' >> "$work_dir/tail-follow"
    sleep 0.05
) &
tail_writer=$!
timeout 3 "$bin_dir/tail" --pid="$tail_writer" -f -s.01 "$work_dir/tail-follow" > "$work_dir/actual"
printf 'follow-start\nfollow-next\n' > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'tail did not stream appended data'

compare_uname || fail 'uname default output differs'
compare_uname -a || fail 'uname -a output differs'
compare_uname -snrvm || fail 'uname combined output differs'
compare_uname -p -i -o || fail 'uname extended fields differ'
compare_uname --kernel-name --nodename --kernel-release --kernel-version --machine --operating-system || \
    fail 'uname long-option output differs'
if "$bin_dir/uname" --unknown >/dev/null 2>&1; then
    fail 'uname accepted an unknown option'
fi

compare_printenv || fail 'printenv complete environment differs'
compare_printenv ALPHA EMPTY ZED || fail 'printenv selected values differ'
compare_printenv ALPHA MISSING ZED || fail 'printenv missing-value status differs'
compare_printenv -0 ALPHA EMPTY ZED || fail 'printenv NUL output differs'
compare_printenv --null ALPHA || fail 'printenv long NUL output differs'
if "$bin_dir/printenv" --unknown >/dev/null 2>&1; then
    fail 'printenv accepted an unknown option'
fi

/usr/bin/env -i OLD=drop KEEP=yes "$bin_dir/env" -i ALPHA=one EMPTY= > "$work_dir/actual"
/usr/bin/env -i OLD=drop KEEP=yes /usr/bin/env -i ALPHA=one EMPTY= > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'env clean environment differs'

/usr/bin/env -i OLD=drop KEEP=yes SECOND=drop "$bin_dir/env" -u OLD --unset=SECOND > "$work_dir/actual"
/usr/bin/env -i OLD=drop KEEP=yes SECOND=drop /usr/bin/env -u OLD --unset=SECOND > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'env unset environment differs'

/usr/bin/env -i OLD=before KEEP=yes "$bin_dir/env" OLD=after NEXT=two > "$work_dir/actual"
/usr/bin/env -i OLD=before KEEP=yes /usr/bin/env OLD=after NEXT=two > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'env assignments differ'

/usr/bin/env -i "$bin_dir/env" A=one B=two A=three > "$work_dir/actual"
/usr/bin/env -i /usr/bin/env A=one B=two A=three > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'env repeated assignments differ'

/usr/bin/env -i OLD=before KEEP=yes "$bin_dir/env" -u OLD OLD=after NEXT=two > "$work_dir/actual"
/usr/bin/env -i OLD=before KEEP=yes /usr/bin/env -u OLD OLD=after NEXT=two > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'env unset and assignment order differs'

/usr/bin/env -i ALPHA=one EMPTY= "$bin_dir/env" -0 > "$work_dir/actual"
/usr/bin/env -i ALPHA=one EMPTY= /usr/bin/env -0 > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'env NUL output differs'

/usr/bin/env -i "$bin_dir/env" ANSWER=42 /usr/bin/printenv ANSWER > "$work_dir/actual"
printf '42\n' > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'env direct execution differs'

/usr/bin/env -i "$bin_dir/env" PATH=/usr/bin ANSWER=43 printenv ANSWER > "$work_dir/actual"
printf '43\n' > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'env PATH execution differs'

# A command whose second letter is an option's (a, C, S) is a command.
/usr/bin/env -i PATH=/usr/bin "$bin_dir/env" false > "$work_dir/actual" && fail 'env false succeeded'
[[ ! -s "$work_dir/actual" ]] || fail 'env false printed the environment'

set +e
/usr/bin/env -i "$bin_dir/env" /bin/sh -c 'exit 7'
env_command_status=$?
/usr/bin/env -i "$bin_dir/env" missing-mlx-command >/dev/null 2>&1
env_missing_status=$?
/usr/bin/env -i "$bin_dir/env" -0 /bin/true >/dev/null 2>&1
env_zero_command_status=$?
/usr/bin/env -i "$bin_dir/env" --unset= >/dev/null 2>&1
env_empty_unset_status=$?
set -e
[[ "$env_command_status" -eq 7 ]] || fail 'env lost child exit status'
[[ "$env_missing_status" -eq 127 ]] || fail 'env missing-command status differs'
[[ "$env_zero_command_status" -eq 125 ]] || fail 'env accepted NUL output with a command'
[[ "$env_empty_unset_status" -eq 125 ]] || fail 'env accepted an empty unset name'
if "$bin_dir/env" --unknown >/dev/null 2>&1; then
    fail 'env accepted an unknown option'
fi
"$bin_dir/env" -a mlx-argv0 /bin/sh -c 'printf "%s\n" "$0"' > "$work_dir/actual"
printf 'mlx-argv0\n' > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'env --argv0 output differs'
"$bin_dir/env" --chdir="$work_dir" /bin/pwd > "$work_dir/actual"
printf '%s\n' "$work_dir" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'env --chdir output differs'
"$bin_dir/env" --debug MLX_ENV_DEBUG=value /usr/bin/printenv MLX_ENV_DEBUG > "$work_dir/actual" 2> "$work_dir/env-debug"
printf 'value\n' > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'env --debug changed command output'
grep -q 'env:' "$work_dir/env-debug" || fail 'env --debug emitted no trace'
"$bin_dir/env" --ignore-signal=PIPE /bin/sh -c 'kill -s PIPE $$; printf survived' > "$work_dir/actual"
[[ "$(cat "$work_dir/actual")" == survived ]] || fail 'env --ignore-signal did not preserve the command'
"$bin_dir/env" --block-signal=TERM /bin/sh -c 'kill -s TERM $$; printf blocked' > "$work_dir/actual"
[[ "$(cat "$work_dir/actual")" == blocked ]] || fail 'env --block-signal did not block delivery'
"$bin_dir/env" --list-signal-handling --ignore-signal=PIPE /bin/true 2> "$work_dir/env-signals"
grep -q 'signals ignored' "$work_dir/env-signals" || fail 'env did not list signal handling'
"$bin_dir/env" -vS '/usr/bin/printf "split:%s:%s\n" one' two > "$work_dir/actual" 2> "$work_dir/env-split-debug"
/usr/bin/env -S '/usr/bin/printf "split:%s:%s\n" one' two > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'env --split-string output differs'
grep -q 'env:' "$work_dir/env-split-debug" || fail 'env -vS emitted no trace'

"$bin_dir/nproc" > "$work_dir/actual"
/usr/bin/nproc > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'nproc available count differs'
"$bin_dir/nproc" --all > "$work_dir/actual"
/usr/bin/nproc --all > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'nproc configured count differs'
"$bin_dir/nproc" --ignore=1 > "$work_dir/actual"
/usr/bin/nproc --ignore=1 > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'nproc attached ignore differs'
"$bin_dir/nproc" --ignore 999999 > "$work_dir/actual"
/usr/bin/nproc --ignore 999999 > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'nproc saturated ignore differs'
affinity_list=$(taskset -pc $$ | sed 's/.*: //')
first_cpu=${affinity_list%%[-,]*}
taskset -c "$first_cpu" "$bin_dir/nproc" > "$work_dir/actual"
taskset -c "$first_cpu" /usr/bin/nproc > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'nproc affinity count differs'
if "$bin_dir/nproc" --ignore=invalid >/dev/null 2>&1; then
    fail 'nproc accepted an invalid ignore count'
fi

printf 'hard link payload\n' > "$work_dir/link-source"
"$bin_dir/link" "$work_dir/link-source" "$work_dir/link-target"
cmp "$work_dir/link-source" "$work_dir/link-target" || fail 'link content differs'
[[ "$(stat -c %i "$work_dir/link-source")" == "$(stat -c %i "$work_dir/link-target")" ]] || fail 'link inode differs'
if "$bin_dir/link" "$work_dir/missing-link-source" "$work_dir/link-missing-target" >/dev/null 2>&1; then
    fail 'link accepted a missing source'
fi
if "$bin_dir/link" "$work_dir/link-source" >/dev/null 2>&1; then
    fail 'link accepted a missing destination'
fi

"$bin_dir/unlink" -- "$work_dir/link-target"
[[ ! -e "$work_dir/link-target" ]] || fail 'unlink did not remove its operand'
if "$bin_dir/unlink" "$work_dir/link-target" >/dev/null 2>&1; then
    fail 'unlink accepted a missing file'
fi
if "$bin_dir/unlink" "$work_dir/link-source" "$work_dir/link-target" >/dev/null 2>&1; then
    fail 'unlink accepted multiple operands'
fi

printf 'touch payload\n' > "$work_dir/touch-existing"
/usr/bin/touch -d @1 "$work_dir/touch-existing"
"$bin_dir/touch" "$work_dir/touch-existing" "$work_dir/touch-created"
[[ "$(stat -c %Y "$work_dir/touch-existing")" -gt 1 ]] || fail 'touch did not update timestamp'
[[ -f "$work_dir/touch-created" ]] || fail 'touch did not create a missing file'
grep -q 'touch payload' "$work_dir/touch-existing" || fail 'touch changed file contents'
"$bin_dir/touch" -c "$work_dir/touch-no-create"
[[ ! -e "$work_dir/touch-no-create" ]] || fail 'touch -c created a missing file'
printf 'touch selected times\n' > "$work_dir/touch-selected"
/usr/bin/touch -a -d @10 "$work_dir/touch-selected"
/usr/bin/touch -m -d @20 "$work_dir/touch-selected"
"$bin_dir/touch" -a -d @30 "$work_dir/touch-selected"
[[ "$(stat -c %X "$work_dir/touch-selected")" == 30 && "$(stat -c %Y "$work_dir/touch-selected")" == 20 ]] || fail 'touch -a changed the wrong timestamps'
"$bin_dir/touch" --time=mtime -d @40 "$work_dir/touch-selected"
[[ "$(stat -c %X "$work_dir/touch-selected")" == 30 && "$(stat -c %Y "$work_dir/touch-selected")" == 40 ]] || fail 'touch --time=mtime changed the wrong timestamps'
printf reference > "$work_dir/touch-reference"
/usr/bin/touch -a -d @51 "$work_dir/touch-reference"
/usr/bin/touch -m -d @52 "$work_dir/touch-reference"
"$bin_dir/touch" -r "$work_dir/touch-reference" "$work_dir/touch-selected"
[[ "$(stat -c %X "$work_dir/touch-selected")" == 51 && "$(stat -c %Y "$work_dir/touch-selected")" == 52 ]] || fail 'touch reference times differ'
printf target > "$work_dir/touch-link-target"
ln -s "$work_dir/touch-link-target" "$work_dir/touch-link"
"$bin_dir/touch" -h -d @61 "$work_dir/touch-link"
[[ "$(stat -c %Y "$work_dir/touch-link-target")" != 61 && "$(stat -c %Y "$work_dir/touch-link")" == 61 ]] || fail 'touch -h did not update the symlink'
TZ=UTC0 "$bin_dir/touch" -t 202401020304.05 "$work_dir/touch-selected"
[[ "$(stat -c %Y "$work_dir/touch-selected")" == "$(date -u -d '2024-01-02 03:04:05' +%s)" ]] || fail 'touch -t timestamp differs'
"$bin_dir/touch" -f -d @70 "$work_dir/touch-selected"
[[ "$(stat -c %Y "$work_dir/touch-selected")" == 70 ]] || fail 'touch -f compatibility flag differs'
"$bin_dir/touch" -d @80.123456789 "$work_dir/touch-selected"
[[ "$(stat -c %y "$work_dir/touch-selected")" == *".123456789 "* ]] || fail 'touch fractional timestamp differs'
if "$bin_dir/touch" -d not-a-date "$work_dir/touch-selected" >/dev/null 2>&1; then
    fail 'touch accepted an invalid date'
fi
if "$bin_dir/touch" -h "$work_dir/touch-missing-link" >/dev/null 2>&1; then
    fail 'touch -h accepted a missing symlink without -c'
fi
"$bin_dir/touch" -ch "$work_dir/touch-missing-link"
[[ ! -e "$work_dir/touch-missing-link" ]] || fail 'touch -ch created a missing symlink'
(
    cd "$work_dir"
    "$bin_dir/touch" -- -touch-dash
)
[[ -f "$work_dir/-touch-dash" ]] || fail 'touch -- did not handle a dash path'
if "$bin_dir/touch" "$work_dir/missing-touch-parent/file" >/dev/null 2>&1; then
    fail 'touch accepted an invalid parent path'
fi

"$bin_dir/truncate" -s 10 "$work_dir/truncate-created"
[[ "$(stat -c %s "$work_dir/truncate-created")" == 10 ]] || fail 'truncate did not create requested size'
printf 'abcdefghijklmnop' > "$work_dir/truncate-a"
"$bin_dir/truncate" --size=3 "$work_dir/truncate-a"
[[ "$(stat -c %s "$work_dir/truncate-a")" == 3 ]] || fail 'truncate did not shrink a file'
"$bin_dir/truncate" -s 2K "$work_dir/truncate-a" "$work_dir/truncate-b"
[[ "$(stat -c %s "$work_dir/truncate-a")" == 2048 ]] || fail 'truncate suffix size differs'
[[ "$(stat -c %s "$work_dir/truncate-b")" == 2048 ]] || fail 'truncate multiple files differ'
"$bin_dir/truncate" -c -s 7 "$work_dir/truncate-no-create"
[[ ! -e "$work_dir/truncate-no-create" ]] || fail 'truncate -c created a missing file'
if "$bin_dir/truncate" -s invalid "$work_dir/truncate-invalid" >/dev/null 2>&1; then
    fail 'truncate accepted an invalid size'
fi
printf '12345678901234567' > "$work_dir/truncate-reference"
"$bin_dir/truncate" -r "$work_dir/truncate-reference" "$work_dir/truncate-created"
[[ "$(stat -c %s "$work_dir/truncate-created")" == 17 ]] || fail 'truncate reference size differs'
: > "$work_dir/truncate-empty-reference"
"$bin_dir/truncate" -r "$work_dir/truncate-empty-reference" "$work_dir/truncate-created"
[[ "$(stat -c %s "$work_dir/truncate-created")" == 0 ]] || fail 'truncate empty reference size differs'
"$bin_dir/truncate" -s 0 "$work_dir/truncate-created"
[[ "$(stat -c %s "$work_dir/truncate-created")" == 0 ]] || fail 'truncate zero size differs'
"$bin_dir/truncate" -r "$work_dir/truncate-reference" "$work_dir/truncate-created"
"$bin_dir/truncate" -s +3 "$work_dir/truncate-created"
[[ "$(stat -c %s "$work_dir/truncate-created")" == 20 ]] || fail 'truncate extend operation differs'
"$bin_dir/truncate" -s -5 "$work_dir/truncate-created"
[[ "$(stat -c %s "$work_dir/truncate-created")" == 15 ]] || fail 'truncate reduce operation differs'
"$bin_dir/truncate" -s '<10' "$work_dir/truncate-created"
[[ "$(stat -c %s "$work_dir/truncate-created")" == 10 ]] || fail 'truncate at-most operation differs'
"$bin_dir/truncate" -s '>12' "$work_dir/truncate-created"
[[ "$(stat -c %s "$work_dir/truncate-created")" == 12 ]] || fail 'truncate at-least operation differs'
"$bin_dir/truncate" -s 2KB "$work_dir/truncate-created"
[[ "$(stat -c %s "$work_dir/truncate-created")" == 2000 ]] || fail 'truncate decimal suffix differs'
"$bin_dir/truncate" -s 2KiB "$work_dir/truncate-created"
[[ "$(stat -c %s "$work_dir/truncate-created")" == 2048 ]] || fail 'truncate binary prefix differs'
"$bin_dir/truncate" -s /1000 "$work_dir/truncate-created"
[[ "$(stat -c %s "$work_dir/truncate-created")" == 2000 ]] || fail 'truncate round-down differs'
"$bin_dir/truncate" -s %1024 "$work_dir/truncate-created"
[[ "$(stat -c %s "$work_dir/truncate-created")" == 2048 ]] || fail 'truncate round-up differs'
"$bin_dir/truncate" -o -s 1 "$work_dir/truncate-created"
[[ "$(stat -c %s "$work_dir/truncate-created")" == "$(stat -c %o "$work_dir/truncate-created")" ]] || fail 'truncate IO block size differs'

(
    umask 000
    "$bin_dir/mkfifo" -m 640 "$work_dir/fifo-a" "$work_dir/fifo-b"
)
[[ -p "$work_dir/fifo-a" && -p "$work_dir/fifo-b" ]] || fail 'mkfifo did not create FIFOs'
[[ "$(stat -c %a "$work_dir/fifo-a")" == 640 ]] || fail 'mkfifo mode differs'
(
    umask 077
    "$bin_dir/mkfifo" -m 'u=rw,g=r,o=' "$work_dir/fifo-symbolic"
    "$bin_dir/mkfifo" -m 666 "$work_dir/fifo-exact"
)
[[ "$(stat -c %a "$work_dir/fifo-symbolic")" == 640 ]] || fail 'mkfifo symbolic mode differs'
[[ "$(stat -c %a "$work_dir/fifo-exact")" == 666 ]] || fail 'mkfifo explicit mode followed umask'
(
    umask 027
    "$bin_dir/mkfifo" -m '=rw' "$work_dir/fifo-implicit-who"
)
[[ "$(stat -c %a "$work_dir/fifo-implicit-who")" == 640 ]] || fail 'mkfifo implicit symbolic who ignored umask'
"$bin_dir/mkfifo" -Z "$work_dir/fifo-context-default"
"$bin_dir/mkfifo" --context=mlx-test "$work_dir/fifo-context-explicit" 2> "$work_dir/mkfifo-context-warning"
[[ -p "$work_dir/fifo-context-default" && -p "$work_dir/fifo-context-explicit" ]] || fail 'mkfifo context flags failed'
if [[ ! -e /sys/fs/selinux/enforce && ! -e /sys/fs/smackfs ]]; then
    grep -q 'warning: ignoring --context' "$work_dir/mkfifo-context-warning" || fail 'mkfifo omitted unsupported context warning'
fi
if "$bin_dir/mkfifo" "$work_dir/fifo-a" >/dev/null 2>&1; then
    fail 'mkfifo accepted an existing path'
fi
if "$bin_dir/mkfifo" -m invalid "$work_dir/fifo-invalid" >/dev/null 2>&1; then
    fail 'mkfifo accepted an invalid mode'
fi

printf 'copy payload\n' > "$work_dir/cp-source"
chmod 640 "$work_dir/cp-source"
/usr/bin/touch -d @90 "$work_dir/cp-source"
"$bin_dir/cp" "$work_dir/cp-source" "$work_dir/cp-target"
cmp "$work_dir/cp-source" "$work_dir/cp-target" || fail 'cp file content differs'
"$bin_dir/cp" -p "$work_dir/cp-source" "$work_dir/cp-preserved"
[[ "$(stat -c %a "$work_dir/cp-preserved")" == 640 && "$(stat -c %Y "$work_dir/cp-preserved")" == 90 ]] || fail 'cp preserve metadata differs'
mkdir "$work_dir/cp-directory"
"$bin_dir/cp" "$work_dir/cp-source" "$work_dir/tail-a" "$work_dir/cp-directory"
cmp "$work_dir/cp-source" "$work_dir/cp-directory/cp-source" || fail 'cp multiple-source directory copy differs'
cmp "$work_dir/tail-a" "$work_dir/cp-directory/tail-a" || fail 'cp second directory target differs'
printf 'keep\n' > "$work_dir/cp-no-clobber"
"$bin_dir/cp" -n "$work_dir/cp-source" "$work_dir/cp-no-clobber"
[[ "$(cat "$work_dir/cp-no-clobber")" == keep ]] || fail 'cp -n overwrote a destination'
"$bin_dir/cp" -l "$work_dir/cp-source" "$work_dir/cp-link"
[[ "$(stat -c %i "$work_dir/cp-source")" == "$(stat -c %i "$work_dir/cp-link")" ]] || fail 'cp -l did not create a hard link'
if "$bin_dir/cp" "$work_dir/cp-source" "$work_dir/cp-source" >/dev/null 2>&1; then
    fail 'cp accepted identical source and destination'
fi
if "$bin_dir/cp" --target-directory= "$work_dir/cp-source" >/dev/null 2>&1; then
    fail 'cp accepted an empty target directory'
fi

printf 'move payload\n' > "$work_dir/mv-source"
"$bin_dir/mv" "$work_dir/mv-source" "$work_dir/mv-target"
[[ ! -e "$work_dir/mv-source" && "$(cat "$work_dir/mv-target")" == 'move payload' ]] || fail 'mv basic rename differs'
mkdir "$work_dir/mv-directory"
printf 'first\n' > "$work_dir/mv-first"
printf 'second\n' > "$work_dir/mv-second"
"$bin_dir/mv" "$work_dir/mv-first" "$work_dir/mv-second" "$work_dir/mv-directory"
[[ "$(cat "$work_dir/mv-directory/mv-first")" == first ]] || fail 'mv first directory target differs'
[[ "$(cat "$work_dir/mv-directory/mv-second")" == second ]] || fail 'mv second directory target differs'
printf 'source\n' > "$work_dir/mv-no-clobber-source"
printf 'destination\n' > "$work_dir/mv-no-clobber-target"
"$bin_dir/mv" -n "$work_dir/mv-no-clobber-source" "$work_dir/mv-no-clobber-target"
[[ -e "$work_dir/mv-no-clobber-source" && "$(cat "$work_dir/mv-no-clobber-target")" == destination ]] || fail 'mv -n overwrote a destination'
printf 'older source\n' > "$work_dir/mv-update-source"
printf 'newer destination\n' > "$work_dir/mv-update-target"
/usr/bin/touch -d @90 "$work_dir/mv-update-source"
/usr/bin/touch -d @100 "$work_dir/mv-update-target"
"$bin_dir/mv" -u "$work_dir/mv-update-source" "$work_dir/mv-update-target"
[[ -e "$work_dir/mv-update-source" && "$(cat "$work_dir/mv-update-target")" == 'newer destination' ]] || fail 'mv -u replaced a newer destination'
printf 'left\n' > "$work_dir/mv-exchange-left"
printf 'right\n' > "$work_dir/mv-exchange-right"
"$bin_dir/mv" --exchange "$work_dir/mv-exchange-left" "$work_dir/mv-exchange-right"
[[ "$(cat "$work_dir/mv-exchange-left")" == right && "$(cat "$work_dir/mv-exchange-right")" == left ]] || fail 'mv --exchange did not swap paths'
if "$bin_dir/mv" "$work_dir/mv-target" "$work_dir/mv-target" >/dev/null 2>&1; then
    fail 'mv accepted identical source and destination'
fi
if "$bin_dir/mv" --target-directory= "$work_dir/mv-target" >/dev/null 2>&1; then
    fail 'mv accepted an empty target directory'
fi

printf 'remove me\n' > "$work_dir/rm-file"
"$bin_dir/rm" "$work_dir/rm-file"
[[ ! -e "$work_dir/rm-file" ]] || fail 'rm did not remove a regular file'
"$bin_dir/rm" -f "$work_dir/rm-missing"
mkdir "$work_dir/rm-empty"
if "$bin_dir/rm" "$work_dir/rm-empty" >/dev/null 2>&1; then
    fail 'rm removed a directory without -d or recursion'
fi
"$bin_dir/rm" -d "$work_dir/rm-empty"
[[ ! -e "$work_dir/rm-empty" ]] || fail 'rm -d did not remove an empty directory'
mkdir -p "$work_dir/rm-tree/first/second"
printf 'nested\n' > "$work_dir/rm-tree/first/second/file"
printf 'outside\n' > "$work_dir/rm-outside"
ln -s "$work_dir/rm-outside" "$work_dir/rm-tree/outside-link"
"$bin_dir/rm" -rv "$work_dir/rm-tree" > "$work_dir/rm-verbose"
[[ ! -e "$work_dir/rm-tree" && "$(cat "$work_dir/rm-outside")" == outside ]] || fail 'rm recursive traversal followed a symlink or left the tree'
grep -q "removed.*rm-tree/first/second/file" "$work_dir/rm-verbose" || fail 'rm -v omitted a removed path'
printf 'keep\n' > "$work_dir/rm-interactive-no"
printf 'n\n' | "$bin_dir/rm" -i "$work_dir/rm-interactive-no" 2>/dev/null
[[ -e "$work_dir/rm-interactive-no" ]] || fail 'rm -i ignored a negative answer'
printf 'delete\n' > "$work_dir/rm-interactive-yes"
printf 'y\n' | "$bin_dir/rm" -i "$work_dir/rm-interactive-yes" 2>/dev/null
[[ ! -e "$work_dir/rm-interactive-yes" ]] || fail 'rm -i ignored an affirmative answer'
mkdir -p "$work_dir/rm-once/subdirectory"
printf 'keep\n' > "$work_dir/rm-once/subdirectory/file"
printf 'n\n' | "$bin_dir/rm" -rI "$work_dir/rm-once" 2>/dev/null
[[ -e "$work_dir/rm-once/subdirectory/file" ]] || fail 'rm -I ignored a negative batch answer'
if "$bin_dir/rm" "$work_dir/rm-once/." >/dev/null 2>&1; then
    fail 'rm accepted a final dot component'
fi

printf 'link payload\n' > "$work_dir/ln-source"
"$bin_dir/ln" "$work_dir/ln-source" "$work_dir/ln-hard"
[[ "$(stat -c %i "$work_dir/ln-source")" == "$(stat -c %i "$work_dir/ln-hard")" ]] || fail 'ln did not create a hard link'
"$bin_dir/ln" -s "$work_dir/ln-source" "$work_dir/ln-symbolic"
[[ "$(readlink "$work_dir/ln-symbolic")" == "$work_dir/ln-source" ]] || fail 'ln -s target differs'
mkdir "$work_dir/ln-directory"
printf 'first\n' > "$work_dir/ln-first"
printf 'second\n' > "$work_dir/ln-second"
"$bin_dir/ln" "$work_dir/ln-first" "$work_dir/ln-second" "$work_dir/ln-directory"
[[ "$(stat -c %i "$work_dir/ln-first")" == "$(stat -c %i "$work_dir/ln-directory/ln-first")" ]] || fail 'ln first directory target differs'
[[ "$(stat -c %i "$work_dir/ln-second")" == "$(stat -c %i "$work_dir/ln-directory/ln-second")" ]] || fail 'ln second directory target differs'
printf 'replace me\n' > "$work_dir/ln-force"
"$bin_dir/ln" -sf "$work_dir/ln-source" "$work_dir/ln-force"
[[ "$(readlink "$work_dir/ln-force")" == "$work_dir/ln-source" ]] || fail 'ln -f did not replace the destination'
printf 'back me up\n' > "$work_dir/ln-backup"
"$bin_dir/ln" -sfbS .old "$work_dir/ln-source" "$work_dir/ln-backup"
[[ "$(cat "$work_dir/ln-backup.old")" == 'back me up' ]] || fail 'ln backup contents differ'
ln -s "$work_dir/ln-source" "$work_dir/ln-source-link"
"$bin_dir/ln" -P "$work_dir/ln-source-link" "$work_dir/ln-physical"
"$bin_dir/ln" -L "$work_dir/ln-source-link" "$work_dir/ln-logical"
[[ "$(stat -c %i "$work_dir/ln-source-link")" == "$(stat -c %i "$work_dir/ln-physical")" ]] || fail 'ln -P followed a symbolic source'
[[ "$(stat -Lc %i "$work_dir/ln-source-link")" == "$(stat -c %i "$work_dir/ln-logical")" ]] || fail 'ln -L did not follow a symbolic source'
printf 'keep\n' > "$work_dir/ln-interactive"
if printf 'n\n' | "$bin_dir/ln" -si "$work_dir/ln-source" "$work_dir/ln-interactive" >/dev/null 2>/dev/null; then
    fail 'ln -i reported success after a rejected replacement'
fi
[[ "$(cat "$work_dir/ln-interactive")" == keep ]] || fail 'ln -i replaced a rejected destination'
if "$bin_dir/ln" -f "$work_dir/ln-source" "$work_dir/ln-source" >/dev/null 2>&1; then
    fail 'ln -f accepted identical source and destination'
fi

printf 'mode\n' > "$work_dir/chmod-file"
chmod 640 "$work_dir/chmod-file"
"$bin_dir/chmod" 600 "$work_dir/chmod-file"
[[ "$(stat -c %a "$work_dir/chmod-file")" == 600 ]] || fail 'chmod numeric mode differs'
"$bin_dir/chmod" 'u+x,g=u,o=' "$work_dir/chmod-file"
[[ "$(stat -c %a "$work_dir/chmod-file")" == 770 ]] || fail 'chmod symbolic copy mode differs'
chmod 600 "$work_dir/chmod-file"
"$bin_dir/chmod" +110 "$work_dir/chmod-file"
[[ "$(stat -c %a "$work_dir/chmod-file")" == 710 ]] || fail 'chmod symbolic numeric operation differs'
printf 'reference\n' > "$work_dir/chmod-reference"
chmod 754 "$work_dir/chmod-reference"
"$bin_dir/chmod" --reference="$work_dir/chmod-reference" "$work_dir/chmod-file"
[[ "$(stat -c %a "$work_dir/chmod-file")" == 754 ]] || fail 'chmod reference mode differs'
mkdir -p "$work_dir/chmod-tree/first/second"
printf 'leaf\n' > "$work_dir/chmod-tree/first/second/file"
chmod -R 777 "$work_dir/chmod-tree"
"$bin_dir/chmod" -R 'a=,u=rwX' "$work_dir/chmod-tree"
[[ "$(stat -c %a "$work_dir/chmod-tree")" == 700 && "$(stat -c %a "$work_dir/chmod-tree/first/second")" == 700 ]] || fail 'chmod recursive directory mode differs'
[[ "$(stat -c %a "$work_dir/chmod-tree/first/second/file")" == 600 ]] || fail 'chmod recursive X handling differs'
mkdir "$work_dir/chmod-linked-directory"
printf 'linked\n' > "$work_dir/chmod-linked-directory/file"
chmod 755 "$work_dir/chmod-linked-directory"
chmod 644 "$work_dir/chmod-linked-directory/file"
ln -s "$work_dir/chmod-linked-directory" "$work_dir/chmod-directory-link"
"$bin_dir/chmod" -RP 700 "$work_dir/chmod-directory-link"
[[ "$(stat -c %a "$work_dir/chmod-linked-directory")" == 755 && "$(stat -c %a "$work_dir/chmod-linked-directory/file")" == 644 ]] || fail 'chmod -P traversed a command-line symlink'
"$bin_dir/chmod" -RH 700 "$work_dir/chmod-directory-link"
[[ "$(stat -c %a "$work_dir/chmod-linked-directory")" == 700 && "$(stat -c %a "$work_dir/chmod-linked-directory/file")" == 700 ]] || fail 'chmod -H did not traverse a command-line symlink'

mkdir -p "$work_dir/path-base/real/subdirectory" "$work_dir/path-base/other"
printf 'resolved\n' > "$work_dir/path-base/real/file"
ln -s real "$work_dir/path-base/link"
ln -s ../real/file "$work_dir/path-base/other/relative-link"
[[ "$("$bin_dir/readlink" "$work_dir/path-base/link")" == real ]] || fail 'readlink raw target differs'
"$bin_dir/readlink" -n "$work_dir/path-base/link" > "$work_dir/readlink-no-newline"
[[ "$(wc -c < "$work_dir/readlink-no-newline")" == 4 ]] || fail 'readlink -n wrote a delimiter'
"$bin_dir/readlink" -z "$work_dir/path-base/link" > "$work_dir/readlink-zero"
printf 'real\0' > "$work_dir/readlink-zero-expected"
cmp "$work_dir/readlink-zero" "$work_dir/readlink-zero-expected" || fail 'readlink -z delimiter differs'
"$bin_dir/readlink" -f "$work_dir/path-base/link/subdirectory/../file" > "$work_dir/actual"
/usr/bin/readlink -f "$work_dir/path-base/link/subdirectory/../file" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'readlink -f canonical path differs'
if "$bin_dir/readlink" -e "$work_dir/path-base/link/missing" >/dev/null; then
    fail 'readlink -e accepted a missing component'
fi
"$bin_dir/readlink" -m "$work_dir/path-base/missing/../future" > "$work_dir/actual"
/usr/bin/readlink -m "$work_dir/path-base/missing/../future" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'readlink -m missing path differs'
"$bin_dir/realpath" "$work_dir/path-base/other/relative-link" > "$work_dir/actual"
/usr/bin/realpath "$work_dir/path-base/other/relative-link" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'realpath symlink resolution differs'
"$bin_dir/realpath" --relative-to="$work_dir/path-base/real/subdirectory" "$work_dir/path-base/other/relative-link" > "$work_dir/actual"
/usr/bin/realpath --relative-to="$work_dir/path-base/real/subdirectory" "$work_dir/path-base/other/relative-link" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'realpath --relative-to differs'
"$bin_dir/realpath" --relative-base="$work_dir/path-base" "$work_dir/path-base/other/relative-link" > "$work_dir/actual"
/usr/bin/realpath --relative-base="$work_dir/path-base" "$work_dir/path-base/other/relative-link" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'realpath --relative-base differs'
ln -s real/subdirectory "$work_dir/path-base/deep-link"
"$bin_dir/realpath" -L "$work_dir/path-base/deep-link/../other" > "$work_dir/actual"
/usr/bin/realpath -L "$work_dir/path-base/deep-link/../other" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'realpath -L ordering differs'
"$bin_dir/realpath" -s "$work_dir/path-base/link/missing" > "$work_dir/actual"
/usr/bin/realpath -s "$work_dir/path-base/link/missing" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'realpath -s lexical path differs'
mkdir -p "$work_dir/ln-relative/source" "$work_dir/ln-relative/destination/deep"
printf 'relative\n' > "$work_dir/ln-relative/source/file"
"$bin_dir/ln" -sr "$work_dir/ln-relative/source/file" "$work_dir/ln-relative/destination/deep/link"
[[ "$(readlink "$work_dir/ln-relative/destination/deep/link")" == ../../source/file ]] || fail 'ln -r target differs'
[[ "$(cat "$work_dir/ln-relative/destination/deep/link")" == relative ]] || fail 'ln -r did not resolve to the source'

owner_uid=$(id -u)
owner_gid=$(id -g)
owner_name=$(id -un)
group_name=$(id -gn)
printf 'ownership\n' > "$work_dir/chown-file"
"$bin_dir/chown" "$owner_uid:$owner_gid" "$work_dir/chown-file"
[[ "$(stat -c %u:%g "$work_dir/chown-file")" == "$owner_uid:$owner_gid" ]] || fail 'chown numeric ownership differs'
"$bin_dir/chown" "$owner_name:$group_name" "$work_dir/chown-file"
[[ "$(stat -c %u:%g "$work_dir/chown-file")" == "$owner_uid:$owner_gid" ]] || fail 'chown named ownership differs'
"$bin_dir/chown" "$owner_name:" "$work_dir/chown-file"
[[ "$(stat -c %u:%g "$work_dir/chown-file")" == "$owner_uid:$owner_gid" ]] || fail 'chown implied login group differs'
"$bin_dir/chgrp" "$group_name" "$work_dir/chown-file"
[[ "$(stat -c %g "$work_dir/chown-file")" == "$owner_gid" ]] || fail 'chgrp named group differs'
printf 'reference\n' > "$work_dir/chown-reference"
"$bin_dir/chown" --reference="$work_dir/chown-reference" "$work_dir/chown-file"
[[ "$(stat -c %u:%g "$work_dir/chown-file")" == "$(stat -c %u:%g "$work_dir/chown-reference")" ]] || fail 'chown reference ownership differs'
"$bin_dir/chown" --from=4294967294:4294967294 "$owner_uid:$owner_gid" "$work_dir/chown-file"
[[ "$(cat "$work_dir/chown-file")" == ownership ]] || fail 'chown --from modified file contents'
mkdir -p "$work_dir/chown-tree/first/second"
printf 'leaf\n' > "$work_dir/chown-tree/first/second/file"
"$bin_dir/chown" -R "$owner_uid:$owner_gid" "$work_dir/chown-tree"
[[ "$(stat -c %u:%g "$work_dir/chown-tree/first/second/file")" == "$owner_uid:$owner_gid" ]] || fail 'chown recursive ownership differs'
ln -s "$work_dir/chown-file" "$work_dir/chown-link"
"$bin_dir/chown" -h "$owner_uid:$owner_gid" "$work_dir/chown-link"
[[ "$(stat -c %u:%g "$work_dir/chown-link")" == "$owner_uid:$owner_gid" ]] || fail 'chown -h symlink ownership differs'

printf 'sync payload\n' > "$work_dir/sync-file"
"$bin_dir/sync"
"$bin_dir/sync" "$work_dir/sync-file"
"$bin_dir/sync" -d "$work_dir/sync-file"
"$bin_dir/sync" -f "$work_dir/sync-file"
if "$bin_dir/sync" "$work_dir/missing-sync-file" >/dev/null 2>&1; then
    fail 'sync accepted a missing file'
fi
if "$bin_dir/sync" -d -f "$work_dir/sync-file" >/dev/null 2>&1; then
    fail 'sync accepted mutually exclusive modes'
fi

printf 'stat payload\n' > "$work_dir/stat-file"
chmod 6754 "$work_dir/stat-file"
ln -s stat-file "$work_dir/stat-link"
stat_format='%a|%A|%b|%B|%d|%D|%Hd|%Ld|%f|%F|%g|%G|%h|%i|%n|%o|%s|%r|%R|%Hr|%Lr|%t|%T|%u|%U|%W|%X|%Y|%Z'
LC_ALL=C "$bin_dir/stat" -c "$stat_format" "$work_dir/stat-file" > "$work_dir/actual"
LC_ALL=C /usr/bin/stat -c "$stat_format" "$work_dir/stat-file" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'stat numeric format output differs'
LC_ALL=C "$bin_dir/stat" -c '%a|%A|%F|%N' "$work_dir/stat-link" > "$work_dir/actual"
LC_ALL=C /usr/bin/stat -c '%a|%A|%F|%N' "$work_dir/stat-link" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'stat symbolic-link output differs'
LC_ALL=C "$bin_dir/stat" -Lc '%a|%A|%F|%N' "$work_dir/stat-link" > "$work_dir/actual"
LC_ALL=C /usr/bin/stat -Lc '%a|%A|%F|%N' "$work_dir/stat-link" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'stat -L output differs'
LC_ALL=C "$bin_dir/stat" -f -c '%l|%s|%S|%t|%T' "$work_dir/stat-file" > "$work_dir/actual"
LC_ALL=C /usr/bin/stat -f -c '%l|%s|%S|%t|%T' "$work_dir/stat-file" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'stat file-system format output differs'
"$bin_dir/stat" --printf='name=%n\\nsize=%s\\t%%\n' "$work_dir/stat-file" > "$work_dir/actual"
/usr/bin/stat --printf='name=%n\\nsize=%s\\t%%\n' "$work_dir/stat-file" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'stat --printf escapes differ'
if "$bin_dir/stat" "$work_dir/stat-missing" >/dev/null 2>&1; then
    fail 'stat accepted a missing file'
fi

mkdir -p "$work_dir/ls-tree/subdirectory"
printf 'a\n' > "$work_dir/ls-tree/alpha.txt"
printf 'bbbb\n' > "$work_dir/ls-tree/beta.log"
printf 'hidden\n' > "$work_dir/ls-tree/.hidden"
printf 'run\n' > "$work_dir/ls-tree/executable"
chmod 755 "$work_dir/ls-tree/executable"
ln -s alpha.txt "$work_dir/ls-tree/link"
printf 'nested\n' > "$work_dir/ls-tree/subdirectory/nested"
printf 'two\n' > "$work_dir/ls-tree/version2"
printf 'ten ten\n' > "$work_dir/ls-tree/version10"
printf 'backup\n' > "$work_dir/ls-tree/ignored~"
for ls_flags in -1 -a1 -A1 -r1 -F1 -p1 -S1 -X1 -v1 -R1; do
    LC_ALL=C "$bin_dir/ls" "$ls_flags" "$work_dir/ls-tree" > "$work_dir/actual"
    LC_ALL=C /usr/bin/ls "$ls_flags" "$work_dir/ls-tree" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "ls $ls_flags output differs"
done
LC_ALL=C "$bin_dir/ls" -d1 "$work_dir/ls-tree" > "$work_dir/actual"
LC_ALL=C /usr/bin/ls -d1 "$work_dir/ls-tree" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'ls -d output differs'
LC_ALL=C "$bin_dir/ls" --zero "$work_dir/ls-tree" > "$work_dir/actual"
LC_ALL=C /usr/bin/ls --zero "$work_dir/ls-tree" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'ls --zero output differs'
for ls_flags in '-B1' '--group-directories-first'; do
    LC_ALL=C "$bin_dir/ls" $ls_flags "$work_dir/ls-tree" > "$work_dir/actual"
    LC_ALL=C /usr/bin/ls $ls_flags "$work_dir/ls-tree" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "ls $ls_flags output differs"
done
mkdir "$work_dir/ls-second-directory"
printf 'second\n' > "$work_dir/ls-second-directory/item"
LC_ALL=C "$bin_dir/ls" -1 "$work_dir/ls-tree/version10" "$work_dir/ls-tree/alpha.txt" > "$work_dir/actual"
LC_ALL=C /usr/bin/ls -1 "$work_dir/ls-tree/version10" "$work_dir/ls-tree/alpha.txt" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'ls multiple-file operand sorting differs'
LC_ALL=C "$bin_dir/ls" -1 "$work_dir/ls-tree/version10" "$work_dir/ls-tree/subdirectory" > "$work_dir/actual"
LC_ALL=C /usr/bin/ls -1 "$work_dir/ls-tree/version10" "$work_dir/ls-tree/subdirectory" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'ls mixed file/directory operands differ'
LC_ALL=C "$bin_dir/ls" -1 "$work_dir/ls-second-directory" "$work_dir/ls-tree/subdirectory" > "$work_dir/actual"
LC_ALL=C /usr/bin/ls -1 "$work_dir/ls-second-directory" "$work_dir/ls-tree/subdirectory" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'ls multiple-directory operands differ'
LC_ALL=C "$bin_dir/ls" -d1 "$work_dir/ls-second-directory" "$work_dir/ls-tree/subdirectory" > "$work_dir/actual"
LC_ALL=C /usr/bin/ls -d1 "$work_dir/ls-second-directory" "$work_dir/ls-tree/subdirectory" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'ls -d multiple operands differ'
for ls_flags in '-ln --full-time' '-lin --full-time' '-lsn --full-time'; do
    TZ=UTC0 LC_ALL=C "$bin_dir/ls" $ls_flags "$work_dir/ls-tree" > "$work_dir/actual"
    TZ=UTC0 LC_ALL=C /usr/bin/ls $ls_flags "$work_dir/ls-tree" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "ls $ls_flags long output differs"
done
for ls_flags in '-l --full-time' '-lg --full-time' '-lo --full-time' '-lG --full-time' '-l --author --full-time'; do
    TZ=UTC0 LC_ALL=C "$bin_dir/ls" $ls_flags "$work_dir/ls-tree" > "$work_dir/actual"
    TZ=UTC0 LC_ALL=C /usr/bin/ls $ls_flags "$work_dir/ls-tree" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "ls $ls_flags identity output differs"
done
mkdir "$work_dir/ls-sizes"
truncate -s 1 "$work_dir/ls-sizes/a"
truncate -s 1024 "$work_dir/ls-sizes/b"
truncate -s 1025 "$work_dir/ls-sizes/c"
truncate -s 9999 "$work_dir/ls-sizes/d"
truncate -s 1048576 "$work_dir/ls-sizes/e"
for ls_flags in '-ln --time-style=long-iso' '-ln --time-style=iso' '-ln --time-style=+%Y/%m/%d-%H:%M:%S' '-lhn --time-style=long-iso' '-ln --si --time-style=long-iso' '-ln --block-size=K --time-style=long-iso' '-ln --block-size=1000 --time-style=long-iso' '-ln --time=birth --time-style=full-iso'; do
    TZ=UTC0 LC_ALL=C "$bin_dir/ls" $ls_flags "$work_dir/ls-sizes" > "$work_dir/actual"
    TZ=UTC0 LC_ALL=C /usr/bin/ls $ls_flags "$work_dir/ls-sizes" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "ls $ls_flags size/time output differs"
done
touch -a -d '2020-01-02 03:04:05 UTC' "$work_dir/ls-sizes/a"
for ls_flags in '-ln --time=atime --time-style=full-iso' '-ln --time=ctime --time-style=full-iso' '-tu1' '-tc1'; do
    TZ=UTC0 LC_ALL=C "$bin_dir/ls" $ls_flags "$work_dir/ls-sizes" > "$work_dir/actual"
    TZ=UTC0 LC_ALL=C /usr/bin/ls $ls_flags "$work_dir/ls-sizes" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "ls $ls_flags selected time differs"
done
TZ=America/New_York LC_ALL=C "$bin_dir/ls" -ln --time-style=full-iso "$work_dir/ls-sizes" > "$work_dir/actual"
TZ=America/New_York LC_ALL=C /usr/bin/ls -ln --time-style=full-iso "$work_dir/ls-sizes" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'ls named timezone output differs'
mkdir "$work_dir/ls-format"
touch "$work_dir/ls-format/a" "$work_dir/ls-format/bb" "$work_dir/ls-format/cccc" "$work_dir/ls-format/ddddd" "$work_dir/ls-format/eeeeee"
for ls_flags in '-Cw 14' '-xw 14' '-mw 14' '--format=vertical --width=14' '--format=horizontal --width=14' '--format=commas --width=14'; do
    LC_ALL=C "$bin_dir/ls" $ls_flags "$work_dir/ls-format" > "$work_dir/actual"
    LC_ALL=C /usr/bin/ls $ls_flags "$work_dir/ls-format" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "ls $ls_flags layout differs"
done
mkdir "$work_dir/ls-filter"
touch "$work_dir/ls-filter/keep.c" "$work_dir/ls-filter/skip.o" "$work_dir/ls-filter/skip.tmp" "$work_dir/ls-filter/skip~"
for ls_flags in '--ignore=*.o -1' '-I*.o -1' '--hide=*.tmp -1' '--ignore=skip? -1'; do
    LC_ALL=C "$bin_dir/ls" $ls_flags "$work_dir/ls-filter" > "$work_dir/actual"
    LC_ALL=C /usr/bin/ls $ls_flags "$work_dir/ls-filter" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "ls $ls_flags filtering differs"
done
mkdir "$work_dir/ls-quote"
touch "$work_dir/ls-quote/ordinary" "$work_dir/ls-quote/with space" "$work_dir/ls-quote/back\\slash" "$work_dir/ls-quote/"$'tab\tname'
for ls_flags in '-b1' '-Q1' '-q1' '-N1' '--quoting-style=shell-escape-always -1'; do
    LC_ALL=C "$bin_dir/ls" $ls_flags "$work_dir/ls-quote" > "$work_dir/actual"
    LC_ALL=C /usr/bin/ls $ls_flags "$work_dir/ls-quote" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "ls $ls_flags quoting differs"
done
touch "$work_dir/ls-format/z z"
for ls_flags in '--sort=width -1' '--sort=width -r1' '--sort=width -Cw20'; do
    LC_ALL=C "$bin_dir/ls" $ls_flags "$work_dir/ls-format" > "$work_dir/actual"
    LC_ALL=C /usr/bin/ls $ls_flags "$work_dir/ls-format" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "ls $ls_flags width sorting differs"
done
for block_size in K KB KiB M MB MiB E EB; do
    LC_ALL=C "$bin_dir/ls" -ln --block-size="$block_size" --time-style=long-iso /etc/passwd > "$work_dir/actual"
    LC_ALL=C /usr/bin/ls -ln --block-size="$block_size" --time-style=long-iso /etc/passwd > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "ls --block-size=$block_size output differs"
done
# The behavioral target is 9.11; a host's older GNU ls is told what 9.5
# on does by itself (--dired implies -l).
host_ls_version=$(/usr/bin/ls --version | to_end head -n 1 | awk '{print $NF}')
host_ls_older() { [[ "$(printf '%s\n%s\n' "$1" "$host_ls_version" | sort -V | to_end head -n 1)" != "$1" ]]; }
host_dired_flags=
host_ls_older 9.5 && host_dired_flags=-l
for ls_flags in '--dired --time-style=long-iso' '--dired -l --quoting-style=shell-escape --time-style=long-iso'; do
    LC_ALL=C "$bin_dir/ls" $ls_flags "$work_dir/ls-quote" > "$work_dir/actual"
    LC_ALL=C /usr/bin/ls $host_dired_flags $ls_flags "$work_dir/ls-quote" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "ls $ls_flags dired output differs"
done
LS_COLORS='di=31:ex=32:ln=33:*.txt=35' LC_ALL=C "$bin_dir/ls" --color=always -F1 "$work_dir/ls-tree" > "$work_dir/actual"
LS_COLORS='di=31:ex=32:ln=33:*.txt=35' LC_ALL=C /usr/bin/ls --color=always -F1 "$work_dir/ls-tree" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'ls color output differs'
LC_ALL=C "$bin_dir/ls" --hyperlink=always -1 "$work_dir/ls-tree" > "$work_dir/actual"
LC_ALL=C /usr/bin/ls --hyperlink=always -1 "$work_dir/ls-tree" > "$work_dir/expected"
# (Older GNU ls ended the hyperlinks' escapes in BEL, 9.11 in ESC \.)
sed -i 's/\x07/\x1b\\/g' "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'ls hyperlink output differs'
for ls_flags in '-Z1' '-iZ1' '-lZ --time-style=long-iso'; do
    LC_ALL=C "$bin_dir/ls" $ls_flags "$work_dir/ls-tree" > "$work_dir/actual"
    LC_ALL=C /usr/bin/ls $ls_flags "$work_dir/ls-tree" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "ls $ls_flags context output differs"
done
mkdir -p "$work_dir/ls-cycle/a"
ln -s ../ "$work_dir/ls-cycle/a/up"
set +e
LC_ALL=C "$bin_dir/ls" -RL1 "$work_dir/ls-cycle" > "$work_dir/actual" 2> "$work_dir/actual-error"
mlx_ls_status=$?
LC_ALL=C /usr/bin/ls -RL1 "$work_dir/ls-cycle" > "$work_dir/expected" 2> "$work_dir/expected-error"
gnu_ls_status=$?
set -e
[[ "$mlx_ls_status" -eq "$gnu_ls_status" ]] || fail 'ls recursive cycle status differs'
cmp "$work_dir/actual" "$work_dir/expected" || fail 'ls recursive cycle output differs'
# (GNU's messages start with the name it was run by.)
sed -i 's|^/usr/bin/ls:|ls:|' "$work_dir/expected-error"
cmp "$work_dir/actual-error" "$work_dir/expected-error" || fail 'ls recursive cycle diagnostic differs'
ln -s ls-tree/subdirectory "$work_dir/ls-directory-link"
for ls_flags in '-l --time-style=long-iso' '-H -l --time-style=long-iso' '-F1'; do
    LC_ALL=C "$bin_dir/ls" $ls_flags "$work_dir/ls-directory-link" > "$work_dir/actual"
    LC_ALL=C /usr/bin/ls $ls_flags "$work_dir/ls-directory-link" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "ls $ls_flags command-line symlink behavior differs"
done
LC_ALL=C "$bin_dir/ls" -ln --time-style=long-iso /dev/null /etc/passwd > "$work_dir/actual"
LC_ALL=C /usr/bin/ls -ln --time-style=long-iso /dev/null /etc/passwd > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'ls device major/minor output differs'
if "$bin_dir/ls" "$work_dir/ls-missing" >/dev/null 2>&1; then
    fail 'ls accepted a missing operand'
fi

# Regression: parsing a numeric field of exactly 0 (root uid/gid, --width=0,
# --color=never, ...) must not be mistaken for "no value" by any ?integer
# result used across these utilities.
LC_ALL=C "$bin_dir/ls" -l /etc/passwd > "$work_dir/actual"
LC_ALL=C /usr/bin/ls -l /etc/passwd > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'ls -l root-owned identity output differs'
for ls_flags in '--width=0' '--color=never' '--hyperlink=never' '--classify=none'; do
    LC_ALL=C "$bin_dir/ls" $ls_flags /etc/passwd > "$work_dir/actual"
    LC_ALL=C /usr/bin/ls $ls_flags /etc/passwd > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "ls $ls_flags output differs"
done

"$bin_dir/arch" > "$work_dir/actual"
/usr/bin/arch > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'arch output differs'

"$bin_dir/whoami" > "$work_dir/actual"
/usr/bin/whoami > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'whoami output differs'

set +e
"$bin_dir/logname" > "$work_dir/actual" 2> "$work_dir/actual-error"
mlx_logname_status=$?
/usr/bin/logname > "$work_dir/expected" 2> "$work_dir/expected-error"
gnu_logname_status=$?
set -e
[[ "$mlx_logname_status" -eq "$gnu_logname_status" ]] || fail 'logname exit status differs'
cmp "$work_dir/actual" "$work_dir/expected" || fail 'logname output differs'
grep -q 'no login name' "$work_dir/expected-error" && {
    grep -q 'no login name' "$work_dir/actual-error" || fail 'logname diagnostic differs'
}

for seq_args in '5' '3 7' '1 2 10' '5 1' '5 -1 1' '-5 5' '-w -5 5' '-w 0 10' '-w 8 10' '-s, 1 5' '-s, -w 1 10' '-s: 1 3' '--separator=: 1 3' '1 -1 -3' '-5' '-- -5 -1'; do
    "$bin_dir/seq" $seq_args > "$work_dir/actual"
    /usr/bin/seq $seq_args > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "seq $seq_args output differs"
done
set +e
"$bin_dir/seq" > "$work_dir/actual" 2>&1
mlx_seq_status=$?
/usr/bin/seq > "$work_dir/expected" 2>&1
gnu_seq_status=$?
set -e
[[ "$mlx_seq_status" -eq "$gnu_seq_status" ]] || fail 'seq missing-operand exit status differs'
set +e
"$bin_dir/seq" 1 0 5 >/dev/null 2>&1
mlx_seq_zero_status=$?
/usr/bin/seq 1 0 5 >/dev/null 2>&1
gnu_seq_zero_status=$?
set -e
[[ "$mlx_seq_zero_status" -eq "$gnu_seq_zero_status" ]] || fail 'seq zero-increment exit status differs'
diff <("$bin_dir/seq" 1 100000) <(/usr/bin/seq 1 100000) >/dev/null || fail 'seq large sequence differs'

printf 'a\nb\nc\n' > "$work_dir/tac1"
printf 'd\ne\n' > "$work_dir/tac2"
printf 'a,b,c' > "$work_dir/tac3"
"$bin_dir/tac" "$work_dir/tac1" > "$work_dir/actual"
/usr/bin/tac "$work_dir/tac1" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'tac single file differs'
"$bin_dir/tac" "$work_dir/tac1" "$work_dir/tac2" > "$work_dir/actual"
/usr/bin/tac "$work_dir/tac1" "$work_dir/tac2" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'tac multi-file differs'
"$bin_dir/tac" -b "$work_dir/tac1" > "$work_dir/actual"
/usr/bin/tac -b "$work_dir/tac1" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'tac -b differs'
"$bin_dir/tac" -s, "$work_dir/tac3" > "$work_dir/actual"
/usr/bin/tac -s, "$work_dir/tac3" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'tac -s differs'
"$bin_dir/tac" -b -s, "$work_dir/tac3" > "$work_dir/actual"
/usr/bin/tac -b -s, "$work_dir/tac3" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'tac -b -s differs'
printf 'a\nb\nc' | "$bin_dir/tac" > "$work_dir/actual"
printf 'a\nb\nc' | /usr/bin/tac > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'tac no-trailing-newline differs'

printf 'a\n\nb\nc\n\n\nd\n' > "$work_dir/nl1"
for nl_flags in '' '-ba' '-w4 -s: ' '-nln -w3' '-v10 -i5' '-nrz' '-bn'; do
    "$bin_dir/nl" $nl_flags "$work_dir/nl1" > "$work_dir/actual"
    /usr/bin/nl $nl_flags "$work_dir/nl1" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "nl $nl_flags output differs"
done
status=0
printf 'a\nb\n' | "$bin_dir/nl" -v 9223372036854775807 -i 9223372036854775807 > "$work_dir/actual" 2>&1 || status=$?
[[ $status -eq 0 ]] || fail 'nl up to the last number'
status=0
printf 'a\nb\nc\nd\n' | "$bin_dir/nl" -i 9223372036854775807 > "$work_dir/actual" 2>&1 || status=$?
[[ $status -eq 1 ]] && grep -q '^nl: line number overflow$' "$work_dir/actual" || fail 'nl past the last number'
printf 'a\nb' | "$bin_dir/nl" > "$work_dir/actual"
printf 'a\nb' | /usr/bin/nl > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'nl no-trailing-newline differs'

printf 'abcdefghij\n' > "$work_dir/fold1"
printf 'a\tbcdefg\n' > "$work_dir/fold2"
printf 'one two three four five\n' > "$work_dir/fold3"
printf 'abc\ndef\n' > "$work_dir/fold4"
for fold_case in 'fold1 -w4' 'fold2 -w4' 'fold2 -bw4' 'fold3 -sw10' 'fold4 -w2' 'fold1' 'fold1 -w 4' 'fold1 --width=4'; do
    set -- $fold_case
    file="$work_dir/$1"
    shift
    "$bin_dir/fold" "$@" "$file" > "$work_dir/actual"
    /usr/bin/fold "$@" "$file" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "fold $fold_case output differs"
done
printf 'abcdefghij' | "$bin_dir/fold" -w4 > "$work_dir/actual"
printf 'abcdefghij' | /usr/bin/fold -w4 > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'fold no-trailing-newline differs'

printf 'a\na\nb\nb\nb\nc\n' > "$work_dir/uniq1"
printf 'A a\nA b\nB c\n' > "$work_dir/uniq2"
printf 'AAAa\nAAAb\n' > "$work_dir/uniq3"
printf 'apple\nApple\nbanana\n' > "$work_dir/uniq4"
printf 'abcX\nabcY\nabd\n' > "$work_dir/uniq5"
for uniq_case in 'uniq1' 'uniq1 -c' 'uniq1 -d' 'uniq1 -u' 'uniq1 -D' 'uniq1 -cd' 'uniq2 -f1' 'uniq3 -s3' 'uniq4 -i' 'uniq5 -w3'; do
    set -- $uniq_case
    file="$work_dir/$1"
    shift
    "$bin_dir/uniq" "$@" "$file" > "$work_dir/actual"
    /usr/bin/uniq "$@" "$file" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "uniq $uniq_case output differs"
done
printf 'a\na\nb' | "$bin_dir/uniq" > "$work_dir/actual"
printf 'a\na\nb' | /usr/bin/uniq > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'uniq no-trailing-newline differs'
"$bin_dir/uniq" "$work_dir/uniq1" "$work_dir/uniq-out"
/usr/bin/uniq "$work_dir/uniq1" "$work_dir/uniq-out-gnu"
cmp "$work_dir/uniq-out" "$work_dir/uniq-out-gnu" || fail 'uniq explicit output file differs'
set +e
"$bin_dir/uniq" -cD "$work_dir/uniq1" >/dev/null 2>&1
mlx_uniq_cd_status=$?
/usr/bin/uniq -cD "$work_dir/uniq1" >/dev/null 2>&1
gnu_uniq_cd_status=$?
set -e
[[ "$mlx_uniq_cd_status" -eq "$gnu_uniq_cd_status" ]] || fail 'uniq -cD exit status differs'

printf 'hello\n' > "$work_dir/cut1"
printf 'a:b:c:d\n' > "$work_dir/cut2"
printf 'a:b:c\nnodel\n' > "$work_dir/cut3"
printf 'abcdefgh\n' > "$work_dir/cut4"
for cut_case in 'cut1 -c1-3' 'cut1 -c2-' 'cut1 -c-3' 'cut1 -c1,3,5' 'cut2 -d: -f2,4' 'cut2 -d: -f2-3' 'cut3 -d: -f2' 'cut3 -d: -f2 -s' 'cut2 -d: -f2 --complement' 'cut2 -d: -f1,3 --output-delimiter=,' 'cut4 -c2-4,3-6'; do
    set -- $cut_case
    file="$work_dir/$1"
    shift
    "$bin_dir/cut" "$@" "$file" > "$work_dir/actual"
    /usr/bin/cut "$@" "$file" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "cut $cut_case output differs"
done
printf 'abc' | "$bin_dir/cut" -c1-2 > "$work_dir/actual"
printf 'abc' | /usr/bin/cut -c1-2 > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'cut no-trailing-newline differs'
set +e
"$bin_dir/cut" "$work_dir/cut1" >/dev/null 2>&1
mlx_cut_nomode_status=$?
/usr/bin/cut "$work_dir/cut1" >/dev/null 2>&1
gnu_cut_nomode_status=$?
set -e
[[ "$mlx_cut_nomode_status" -eq "$gnu_cut_nomode_status" ]] || fail 'cut no-mode exit status differs'

printf 'a\nb\nc\nd\n' > "$work_dir/comm1"
printf 'b\nc\ne\n' > "$work_dir/comm2"
printf '' > "$work_dir/comm-empty"
for comm_case in '' '-1' '-2' '-3' '-12' '-13' '-23' '-123' '--output-delimiter=:'; do
    "$bin_dir/comm" $comm_case "$work_dir/comm1" "$work_dir/comm2" > "$work_dir/actual"
    /usr/bin/comm $comm_case "$work_dir/comm1" "$work_dir/comm2" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "comm $comm_case output differs"
done
"$bin_dir/comm" "$work_dir/comm1" "$work_dir/comm1" > "$work_dir/actual"
/usr/bin/comm "$work_dir/comm1" "$work_dir/comm1" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'comm identical files output differs'
"$bin_dir/comm" "$work_dir/comm1" "$work_dir/comm-empty" > "$work_dir/actual"
/usr/bin/comm "$work_dir/comm1" "$work_dir/comm-empty" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'comm empty file2 output differs'
printf 'a\nb\n' | "$bin_dir/comm" - "$work_dir/comm2" > "$work_dir/actual"
printf 'a\nb\n' | /usr/bin/comm - "$work_dir/comm2" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'comm stdin as file1 differs'
set +e
"$bin_dir/comm" - - </dev/null >/dev/null 2>&1
mlx_comm_stdin_status=$?
/usr/bin/comm - - </dev/null >/dev/null 2>&1
gnu_comm_stdin_status=$?
set -e
[[ "$mlx_comm_stdin_status" -eq "$gnu_comm_stdin_status" ]] || fail 'comm both-stdin exit status differs'

tr_case() {
    local input=$1
    shift
    printf '%s' "$input" | "$bin_dir/tr" "$@" > "$work_dir/actual"
    printf '%s' "$input" | /usr/bin/tr "$@" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "tr $* output differs"
}
tr_case $'hello world\n' 'a-z' 'A-Z'
tr_case $'hello   world\n' -s ' '
tr_case $'hello world\n' -d 'lo'
tr_case $'hello world\n' -c 'a-z' '_'
tr_case $'aabbccdd\n' -s 'a-z'
tr_case $'foo bar\n' 'ab' 'X'
tr_case $'Hello123\n' '[:upper:]' '[:lower:]'
tr_case $'Hello123!\n' -d '[:punct:]'
tr_case $'a\tb\n' '\t' ' '
tr_case $'A\101B\n' '\101' 'X'
tr_case $'abcdef\n' -t 'a-f' 'XY'
tr_case $'aabbccdd\n' -ds 'a-b' 'c'
tr_case $'aabbccdd\n' -s 'a-z' 'A-Z'
printf 'abc' | "$bin_dir/tr" 'a-z' 'A-Z' > "$work_dir/actual"
printf 'abc' | /usr/bin/tr 'a-z' 'A-Z' > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'tr no-trailing-newline differs'

expr_case() {
    local mlx_out gnu_out mlx_status gnu_status
    set +e
    mlx_out=$("$bin_dir/expr" "$@" 2>/dev/null)
    mlx_status=$?
    gnu_out=$(/usr/bin/expr "$@" 2>/dev/null)
    gnu_status=$?
    set -e
    [[ "$mlx_status" -eq "$gnu_status" ]] || fail "expr $* exit status differs"
    if [[ "$mlx_status" -ne 2 ]]; then
        [[ "$mlx_out" == "$gnu_out" ]] || fail "expr $* output differs"
    fi
}
expr_case 1 + 2
expr_case 10 / 3
expr_case 10 % 3
expr_case 3 '*' 4
expr_case 5 - 2
expr_case 5 '>' 3
expr_case 5 '<' 3
expr_case 5 = 5
expr_case abc = abc
expr_case abc = def
expr_case 3 '|' 5
expr_case 0 '|' 5
expr_case 0 '&' 5
expr_case 3 '&' 5
expr_case length hello
expr_case substr hello 2 3
expr_case index hello lo
expr_case hello : 'h.l'
expr_case hello : '\(h.l\)'
expr_case '(' 1 + 2 ')' '*' 3
expr_case 0
expr_case ''
expr_case 1 = 2
expr_case 'abc123' : '[a-z]*\([0-9]*\)'
expr_case 'aaab' : 'a*b'
expr_case 'hello' : 'hello$'
expr_case 'hello!' : 'hello$'
expr_case 'abc' : '[^0-9]*'

test_case() {
    local mlx_status gnu_status
    set +e
    "$bin_dir/test" "$@" >/dev/null 2>&1
    mlx_status=$?
    /usr/bin/test "$@" >/dev/null 2>&1
    gnu_status=$?
    set -e
    [[ "$mlx_status" -eq "$gnu_status" ]] || fail "test $* exit status differs"
}
test_case
test_case ''
test_case foo
test_case ! foo
test_case ! ''
test_case 1 -eq 1
test_case 1 -a 1
test_case '' -o foo
test_case -z ''
test_case -n foo
test_case -e /etc/passwd
test_case -f /etc/passwd
test_case -d /etc
test_case -r /etc/passwd
test_case /etc/passwd -nt /etc/group
test_case '(' foo = foo ')'
test_case ! foo -a bar
test_case 1 -eq abc
test_case foo != bar
test_case 1 -lt 2
test_case -f /nonexistent/xyz123
test_case -L /etc/passwd
test_case -w /tmp
test_case -x /etc
test_case -s /etc/passwd
test_case /etc/passwd -ef /etc/passwd
"$bin_dir/[" foo = foo ']'
[[ $? -eq 0 ]] || fail '[ foo = foo ] should succeed'
set +e
"$bin_dir/[" foo = foo >/dev/null 2>&1
mlx_bracket_status=$?
/usr/bin/[ foo = foo >/dev/null 2>&1
gnu_bracket_status=$?
set -e
[[ "$mlx_bracket_status" -eq "$gnu_bracket_status" ]] || fail '[ missing close exit status differs'

printf 'hello world' | "$bin_dir/base64" > "$work_dir/actual"
printf 'hello world' | /usr/bin/base64 > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'base64 encode differs'
printf 'hello world' | "$bin_dir/base64" | "$bin_dir/base64" -d > "$work_dir/actual"
printf 'hello world' > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'base64 roundtrip differs'
printf 'a longer test string to check line wrapping behavior of base64 encoding output format here' | "$bin_dir/base64" > "$work_dir/actual"
printf 'a longer test string to check line wrapping behavior of base64 encoding output format here' | /usr/bin/base64 > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'base64 wrap differs'
printf 'hello world' | "$bin_dir/base64" -w0 > "$work_dir/actual"
printf 'hello world' | /usr/bin/base64 -w0 > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'base64 -w0 differs'
printf 'hello' | "$bin_dir/base32" > "$work_dir/actual"
printf 'hello' | /usr/bin/base32 > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'base32 encode differs'
printf 'hello world' | "$bin_dir/base32" | "$bin_dir/base32" -d > "$work_dir/actual"
printf 'hello world' > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'base32 roundtrip differs'
for basenc_mode in --base16 --base2msbf --base2lsbf --base32hex --base64url; do
    printf 'hello world, this is a longer test string 1234567890' | "$bin_dir/basenc" $basenc_mode > "$work_dir/actual"
    printf 'hello world, this is a longer test string 1234567890' | /usr/bin/basenc $basenc_mode > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "basenc $basenc_mode output differs"
done
printf '414243' | "$bin_dir/basenc" --base16 -d > "$work_dir/actual"
printf '414243' | /usr/bin/basenc --base16 -d > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'basenc --base16 -d differs'

printf 'hello\n' > "$work_dir/ck1"
printf 'world\n' > "$work_dir/ck3"
for util in md5sum sha1sum sha224sum sha256sum sha384sum sha512sum; do
    "$bin_dir/$util" "$work_dir/ck1" > "$work_dir/actual"
    "/usr/bin/$util" "$work_dir/ck1" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "$util basic output differs"
    "$bin_dir/$util" --tag "$work_dir/ck1" > "$work_dir/actual"
    "/usr/bin/$util" --tag "$work_dir/ck1" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "$util --tag output differs"
    "/usr/bin/$util" "$work_dir/ck1" "$work_dir/ck3" > "$work_dir/ck-list"
    "$bin_dir/$util" -c "$work_dir/ck-list" > "$work_dir/actual"
    "/usr/bin/$util" -c "$work_dir/ck-list" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "$util -c output differs"
    "/usr/bin/$util" --tag "$work_dir/ck1" "$work_dir/ck3" > "$work_dir/ck-tag-list"
    "$bin_dir/$util" -c "$work_dir/ck-tag-list" > "$work_dir/actual"
    "/usr/bin/$util" -c "$work_dir/ck-tag-list" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "$util -c (tag format) output differs"
done

for sum_mode in -r -s; do
    "$bin_dir/sum" $sum_mode "$work_dir/ck1" > "$work_dir/actual"
    "/usr/bin/sum" $sum_mode "$work_dir/ck1" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "sum $sum_mode output differs"
    "$bin_dir/sum" $sum_mode "$work_dir/ck1" "$work_dir/ck3" > "$work_dir/actual"
    "/usr/bin/sum" $sum_mode "$work_dir/ck1" "$work_dir/ck3" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "sum $sum_mode multi-file output differs"
    "$bin_dir/sum" $sum_mode < "$work_dir/ck1" > "$work_dir/actual"
    "/usr/bin/sum" $sum_mode < "$work_dir/ck1" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "sum $sum_mode stdin output differs"
done

"$bin_dir/cksum" "$work_dir/ck1" > "$work_dir/actual"
"/usr/bin/cksum" "$work_dir/ck1" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'cksum default output differs'
"$bin_dir/cksum" "$work_dir/ck1" "$work_dir/ck3" > "$work_dir/actual"
"/usr/bin/cksum" "$work_dir/ck1" "$work_dir/ck3" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'cksum default multi-file output differs'
for cksum_alg in crc sysv bsd md5 sha1 sha224 sha256 sha384 sha512; do
    "$bin_dir/cksum" -a "$cksum_alg" "$work_dir/ck1" > "$work_dir/actual"
    "/usr/bin/cksum" -a "$cksum_alg" "$work_dir/ck1" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "cksum -a $cksum_alg output differs"
done
"$bin_dir/cksum" -a md5 --untagged "$work_dir/ck1" > "$work_dir/actual"
"/usr/bin/cksum" -a md5 --untagged "$work_dir/ck1" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'cksum -a md5 --untagged output differs'

"$bin_dir/b2sum" "$work_dir/ck1" > "$work_dir/actual"
"/usr/bin/b2sum" "$work_dir/ck1" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'b2sum basic output differs'
"$bin_dir/b2sum" --tag "$work_dir/ck1" > "$work_dir/actual"
"/usr/bin/b2sum" --tag "$work_dir/ck1" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'b2sum --tag output differs'
"/usr/bin/b2sum" "$work_dir/ck1" "$work_dir/ck3" > "$work_dir/ck-b2-list"
"$bin_dir/b2sum" -c "$work_dir/ck-b2-list" > "$work_dir/actual"
"/usr/bin/b2sum" -c "$work_dir/ck-b2-list" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'b2sum -c output differs'

printf '\t\thello\tworld\n' > "$work_dir/expand1"
"$bin_dir/expand" "$work_dir/expand1" > "$work_dir/actual"
/usr/bin/expand "$work_dir/expand1" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'expand default output differs'
"$bin_dir/expand" -i "$work_dir/expand1" > "$work_dir/actual"
/usr/bin/expand -i "$work_dir/expand1" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'expand -i output differs'
"$bin_dir/expand" -t 4 "$work_dir/expand1" > "$work_dir/actual"
/usr/bin/expand -t 4 "$work_dir/expand1" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'expand -t 4 output differs'

printf '        hello   world\nb       c\n' > "$work_dir/unexpand1"
"$bin_dir/unexpand" "$work_dir/unexpand1" > "$work_dir/actual"
/usr/bin/unexpand "$work_dir/unexpand1" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'unexpand default output differs'
"$bin_dir/unexpand" -a "$work_dir/unexpand1" > "$work_dir/actual"
/usr/bin/unexpand -a "$work_dir/unexpand1" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'unexpand -a output differs'
"$bin_dir/unexpand" -a -t 4 "$work_dir/unexpand1" > "$work_dir/actual"
/usr/bin/unexpand -a -t 4 "$work_dir/unexpand1" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'unexpand -a -t 4 output differs'

printf 'a\nb\nc\n' > "$work_dir/paste1"
printf '1\n2\n3\n' > "$work_dir/paste2"
"$bin_dir/paste" "$work_dir/paste1" "$work_dir/paste2" > "$work_dir/actual"
/usr/bin/paste "$work_dir/paste1" "$work_dir/paste2" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'paste default output differs'
"$bin_dir/paste" -s "$work_dir/paste1" "$work_dir/paste2" > "$work_dir/actual"
/usr/bin/paste -s "$work_dir/paste1" "$work_dir/paste2" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'paste -s output differs'
"$bin_dir/paste" -d, "$work_dir/paste1" "$work_dir/paste2" > "$work_dir/actual"
/usr/bin/paste -d, "$work_dir/paste1" "$work_dir/paste2" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'paste -d, output differs'
for options in -sd+ -zsd, "-sd :" -sz; do
    "$bin_dir/paste" $options "$work_dir/paste1" "$work_dir/paste2" > "$work_dir/actual"
    /usr/bin/paste $options "$work_dir/paste1" "$work_dir/paste2" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "paste $options (grouped options) output differs"
done

printf 'a\nb\nc\nd\ne\n' > "$work_dir/shuf1"
sort "$work_dir/shuf1" > "$work_dir/shuf1-sorted"
"$bin_dir/shuf" "$work_dir/shuf1" | sort > "$work_dir/actual"
cmp "$work_dir/actual" "$work_dir/shuf1-sorted" || fail 'shuf output is not a permutation of input'
[[ "$("$bin_dir/shuf" -n 3 "$work_dir/shuf1" | wc -l)" -eq 3 ]] || fail 'shuf -n 3 did not produce 3 lines'
[[ "$("$bin_dir/shuf" -n 3 "$work_dir/shuf1" | sort -u | wc -l)" -eq 3 ]] || fail 'shuf -n 3 produced duplicate lines'
[[ "$("$bin_dir/shuf" -e x y z | sort | tr '\n' ' ')" == "x y z " ]] || fail 'shuf -e did not permute its arguments'
[[ "$("$bin_dir/shuf" -i 1-10 | sort -n | tr '\n' ' ')" == "1 2 3 4 5 6 7 8 9 10 " ]] || fail 'shuf -i 1-10 did not permute the range'
r1=$("$bin_dir/shuf" --random-source=/dev/zero "$work_dir/shuf1")
r2=$("$bin_dir/shuf" --random-source=/dev/zero "$work_dir/shuf1")
[[ "$r1" == "$r2" ]] || fail 'shuf --random-source=/dev/zero was not deterministic'

diff <("$bin_dir/date" '+%Y-%m-%d %H:%M') <(/usr/bin/date '+%Y-%m-%d %H:%M') > /dev/null || fail 'date default (minute precision) output differs'
diff <("$bin_dir/date" -u '+%Y-%m-%d %H:%M') <(/usr/bin/date -u '+%Y-%m-%d %H:%M') > /dev/null || fail 'date -u (minute precision) output differs'
diff <("$bin_dir/date" -d @1700000000 -R) <(/usr/bin/date -d @1700000000 -R) > /dev/null || fail 'date -R output differs'
diff <("$bin_dir/date" -d @1700000000 -Iseconds) <(/usr/bin/date -d @1700000000 -Iseconds) > /dev/null || fail 'date -Iseconds output differs'
diff <("$bin_dir/date" -d @1700000000 --rfc-3339=seconds) <(/usr/bin/date -d @1700000000 --rfc-3339=seconds) > /dev/null || fail 'date --rfc-3339=seconds output differs'
# The O modifier as coreutils 9.11 has it (older ones handed it to the C
# library): flags and widths apply, %OY is a year, %Oc and %Ox are bad.
[[ "$(LC_ALL=C "$bin_dir/date" -u -d @0 '+%OY|%+Oe|%-OW|%Oq|%O::z|%Ob|%#OB|%Oc|%Ox')" == '1970|01|0|1|+00:00:00|Jan|JANUARY|%Oc|%Ox' ]] || fail 'date O modifier output differs'
# +FORMAT is strftime as coreutils has it: flags, widths, ISO weeks, %C,
# %:z, glibc's %c; $TZ; @SECONDS with a fraction (negative: toward the
# past). (No O modifier here: the host's GNU may be older than 9.11's.)
for date_format in '+%G-W%V-%u %U %W %C %g' '+%_5d|%-m|%010Y|%^b|%#A|%#Z' '+%:z %::z %:::z %z' '+%c|%x|%X|%r|%^c|%_30c' '+%F %10F %-D %R %T %s %N %3N %q' '+%%|%Q|%5|%Ea|%-%'; do
    for date_zone in UTC America/St_Johns Asia/Kolkata; do
        for date_stamp in @0 @1609459199 @1609675200.25 @-1.5; do
            diff <(TZ=$date_zone LC_ALL=C "$bin_dir/date" -d $date_stamp "$date_format") <(TZ=$date_zone LC_ALL=C /usr/bin/date -d $date_stamp "$date_format") > /dev/null || fail "date -d $date_stamp '$date_format' (TZ=$date_zone) output differs"
        done
    done
done
diff <("$bin_dir/date" -d @1700000000 '+%Y-%m-%d %H:%M:%S %a %Z') <(/usr/bin/date -d @1700000000 '+%Y-%m-%d %H:%M:%S %a %Z') > /dev/null || fail 'date custom format output differs'
diff <("$bin_dir/date" -d @1700000000) <(/usr/bin/date -d @1700000000) > /dev/null || fail 'date -d @epoch output differs'
diff <("$bin_dir/date" -d '2024-01-15 10:30:00' '+%Y-%m-%d %H:%M:%S') <(/usr/bin/date -d '2024-01-15 10:30:00' '+%Y-%m-%d %H:%M:%S') > /dev/null || fail 'date -d STRING output differs'

printf 'banana\napple\ncherry\napple\n' > "$work_dir/sort1"
printf '10\n2\n33\n4\n' > "$work_dir/sort2"
printf 'b:2\na:10\nc:1\n' > "$work_dir/sort3"
diff <("$bin_dir/sort" "$work_dir/sort1") <(/usr/bin/sort "$work_dir/sort1") > /dev/null || fail 'sort default output differs'
diff <("$bin_dir/sort" -r "$work_dir/sort1") <(/usr/bin/sort -r "$work_dir/sort1") > /dev/null || fail 'sort -r output differs'
diff <("$bin_dir/sort" -u "$work_dir/sort1") <(/usr/bin/sort -u "$work_dir/sort1") > /dev/null || fail 'sort -u output differs'
diff <("$bin_dir/sort" -n "$work_dir/sort2") <(/usr/bin/sort -n "$work_dir/sort2") > /dev/null || fail 'sort -n output differs'
diff <("$bin_dir/sort" -nr "$work_dir/sort2") <(/usr/bin/sort -nr "$work_dir/sort2") > /dev/null || fail 'sort -nr (bundled flags) output differs'
diff <("$bin_dir/sort" -t: -k2n "$work_dir/sort3") <(/usr/bin/sort -t: -k2n "$work_dir/sort3") > /dev/null || fail 'sort -t: -k2n output differs'
diff <("$bin_dir/sort" "$work_dir/sort1" "$work_dir/sort2") <(/usr/bin/sort "$work_dir/sort1" "$work_dir/sort2") > /dev/null || fail 'sort multi-file output differs'
"$bin_dir/sort" -c "$work_dir/sort2" || fail 'sort -c on sorted input should exit 0'
if "$bin_dir/sort" -c "$work_dir/sort1" > /dev/null 2>&1; then
    fail 'sort -c on unsorted input should exit nonzero'
fi

# Numbers past 64 bits: a field or a character there is none, a size is the
# whole input, and expr says that a result does not fit.
huge=99999999999999999999
for key in "$huge" "1.$huge" "1,2.$huge" "$huge,$huge"; do
    diff <(timeout 10 "$bin_dir/sort" -k "$key" "$work_dir/sort1") <(/usr/bin/sort -k "$key" "$work_dir/sort1") > /dev/null || fail "sort -k $key output differs"
done
# The output is gathered 64 KiB at a time: many lines, a line longer than
# the room, an empty one, and a device that takes nothing.
{ seq 1 40000 | sed 's/$/ a line of some length to fill the room/'; head -c 200000 /dev/zero | tr '\0' x; echo; echo; echo b; } > "$work_dir/sort-long"
"$bin_dir/sort" "$work_dir/sort-long" > "$work_dir/actual"
LC_ALL=C /usr/bin/sort "$work_dir/sort-long" > "$work_dir/expected"
cmp "$work_dir/actual" "$work_dir/expected" || fail 'sort of many and long lines differs'
"$bin_dir/sort" -o "$work_dir/actual" "$work_dir/sort-long" && cmp "$work_dir/actual" "$work_dir/expected" || fail 'sort -o of many and long lines differs'
if "$bin_dir/sort" "$work_dir/sort-long" > /dev/full 2> /dev/null; then fail 'sort to a full device should fail'; fi
# What the options call equal comes out in the order of its bytes, -u keeps
# the first of such lines, a number's sign counts when the sizes are the
# same, zero is written many ways, a plus sign is no number's, and a
# field without -t begins with the blanks before its word (-k with and
# without b, at either end).
printf '  b\nB\n b\nb\n  B\na\n' > "$work_dir/sort4"
printf '7\n-7\n-0\n0\n00\n\n+5\n-.50\n.5\n -7x\n\t0,5\n1e2\n-\n.\n007\n' > "$work_dir/sort5"
printf 'a  c 1\na b 2\nb   a 10\nb a 9\n  x  y\nx y\na\n\n a  -3 z\na 3 z\n' > "$work_dir/sort6"
printf 'x,b, 2,q\nx,a,10,r\n,,,\ny, a,2\ny,a ,-2\nx\n' > "$work_dir/sort7"
sort_same() {
    file=$1
    shift
    cmp <("$bin_dir/sort" "$@" "$work_dir/$file") <(LC_ALL=C /usr/bin/sort "$@" "$work_dir/$file") > /dev/null || fail "sort $* $file output differs"
}
for flags in -f -b '-f -r' '-f -u' '-b -u' '-f -s' '-b -f'; do sort_same sort4 $flags; done
for flags in -n '-n -r' '-n -u' '-n -s' '-n -b' -k1n '-k1,1n -u' '-k1nr' '-n -r -u'; do sort_same sort5 $flags; done
for flags in -k2 -k2b -k2,2 -k2b,2 -k2.2 -k2.2b,3.1b -k2,3.0 -k2n -k3n,3 '-k2,2 -k3n' '-k2b,2 -u' '-s -k2' '-r -k2,2' -k1.2,2.1 -k4 '-b -k2,2' '-k2,2.2b' '-k2f,2 -k1r'; do sort_same sort6 $flags; done
for flags in -k2 -k2,2 -k3n -k3b,3 '-k2,2 -k3n' -k2.2 -k2,3.1 '-k3,3 -u' -k5 '-k1,1 -k3nr'; do sort_same sort7 -t, $flags; done
(cd "$work_dir" && timeout 10 "$bin_dir/split" -b "$huge" sort1 huge-) || fail 'split -b with a size past 64 bits'
cmp "$work_dir/sort1" "$work_dir/huge-aa" || fail 'split -b with a size past 64 bits is not one file'
for sum in '9223372036854775807 + 1' '-9223372036854775807 - 2' '9223372036854775807 * 2' '-9223372036854775808 / -1'; do
    status=0
    (set -f; "$bin_dir/expr" $sum) > "$work_dir/actual" 2>&1 || status=$?
    [[ $status -eq 2 ]] && grep -q 'out of range' "$work_dir/actual" || fail "expr $sum does not say that it is out of range"
done
[[ "$("$bin_dir/expr" 9223372036854775806 + 1)" == 9223372036854775807 ]] || fail 'expr up to the largest number'

printf '1 a\n2 b\n3 c\n' > "$work_dir/join1"
printf '1 x\n2 y\n4 z\n' > "$work_dir/join2"
diff <("$bin_dir/join" "$work_dir/join1" "$work_dir/join2") <(/usr/bin/join "$work_dir/join1" "$work_dir/join2") > /dev/null || fail 'join default output differs'
diff <("$bin_dir/join" -a 1 "$work_dir/join1" "$work_dir/join2") <(/usr/bin/join -a 1 "$work_dir/join1" "$work_dir/join2") > /dev/null || fail 'join -a 1 output differs'
diff <("$bin_dir/join" -a1 -a2 "$work_dir/join1" "$work_dir/join2") <(/usr/bin/join -a1 -a2 "$work_dir/join1" "$work_dir/join2") > /dev/null || fail 'join -a1 -a2 (attached) output differs'
diff <("$bin_dir/join" -v 1 "$work_dir/join1" "$work_dir/join2") <(/usr/bin/join -v 1 "$work_dir/join1" "$work_dir/join2") > /dev/null || fail 'join -v 1 output differs'
diff <(timeout 10 "$bin_dir/join" -o "1.$huge" "$work_dir/join1" "$work_dir/join2") <(/usr/bin/join -o "1.$huge" "$work_dir/join1" "$work_dir/join2") > /dev/null || fail 'join -o of a field past 64 bits differs'
diff <("$bin_dir/join" -o 1.1,2.2,1.2 "$work_dir/join1" "$work_dir/join2") <(/usr/bin/join -o 1.1,2.2,1.2 "$work_dir/join1" "$work_dir/join2") > /dev/null || fail 'join -o output differs'
printf '1:a\n2:b\n' > "$work_dir/join3"
printf '1:x\n2:y\n' > "$work_dir/join4"
diff <("$bin_dir/join" -t: "$work_dir/join3" "$work_dir/join4") <(/usr/bin/join -t: "$work_dir/join3" "$work_dir/join4") > /dev/null || fail 'join -t: (attached) output differs'
printf 'id val1\n1 a\n2 b\n' > "$work_dir/join5"
printf 'id val2\n1 x\n2 y\n' > "$work_dir/join6"
diff <("$bin_dir/join" --header "$work_dir/join5" "$work_dir/join6") <(/usr/bin/join --header "$work_dir/join5" "$work_dir/join6") > /dev/null || fail 'join --header output differs'

seq 1 25 > "$work_dir/split-input"
mkdir -p "$work_dir/split-mine" "$work_dir/split-gnu"
(cd "$work_dir/split-mine" && "$bin_dir/split" -l 5 "$work_dir/split-input")
(cd "$work_dir/split-gnu" && /usr/bin/split -l 5 "$work_dir/split-input")
diff -rq "$work_dir/split-mine" "$work_dir/split-gnu" > /dev/null || fail 'split -l 5 output differs'
rm -rf "$work_dir/split-mine" "$work_dir/split-gnu"
mkdir -p "$work_dir/split-mine" "$work_dir/split-gnu"
(cd "$work_dir/split-mine" && "$bin_dir/split" -b 10 -d "$work_dir/split-input" byt)
(cd "$work_dir/split-gnu" && /usr/bin/split -b 10 -d "$work_dir/split-input" byt)
diff -rq "$work_dir/split-mine" "$work_dir/split-gnu" > /dev/null || fail 'split -b 10 -d output differs'
rm -rf "$work_dir/split-mine" "$work_dir/split-gnu"
mkdir -p "$work_dir/split-mine" "$work_dir/split-gnu"
(cd "$work_dir/split-mine" && "$bin_dir/split" -C 15 "$work_dir/split-input")
(cd "$work_dir/split-gnu" && /usr/bin/split -C 15 "$work_dir/split-input")
diff -rq "$work_dir/split-mine" "$work_dir/split-gnu" > /dev/null || fail 'split -C 15 output differs'

printf 'This is a simple test of the fmt utility that should reflow this paragraph nicely into lines of the given width.\n\nAnd a second paragraph here that is also long enough to need wrapping across several lines of output text.\n' > "$work_dir/fmt1"
"$bin_dir/fmt" -w 40 "$work_dir/fmt1" > "$work_dir/fmt1-actual"
awk '{ if (length($0) > 40) exit 1 }' "$work_dir/fmt1-actual" || fail 'fmt -w 40 produced a line exceeding the width'
diff <(tr -s ' \n' ' ' < "$work_dir/fmt1-actual") <(tr -s ' \n' ' ' < "$work_dir/fmt1") > /dev/null || fail 'fmt -w 40 changed word content or order'
printf 'word1    word2.  Word3     word4.\n' > "$work_dir/fmt2"
diff <("$bin_dir/fmt" -u -w 40 "$work_dir/fmt2") <(/usr/bin/fmt -u -w 40 "$work_dir/fmt2") > /dev/null || fail 'fmt -u output differs'
printf 'a    b   c\n' > "$work_dir/fmt3"
diff <("$bin_dir/fmt" -s -w 40 "$work_dir/fmt3") <(/usr/bin/fmt -s -w 40 "$work_dir/fmt3") > /dev/null || fail 'fmt -s (line already fits, spacing preserved) output differs'

seq 1 20 > "$work_dir/csdata"
mkdir -p "$work_dir/cs-mine" "$work_dir/cs-gnu"
(cd "$work_dir/cs-mine" && "$bin_dir/csplit" "$work_dir/csdata" 5 10 15 > out.txt)
(cd "$work_dir/cs-gnu" && /usr/bin/csplit "$work_dir/csdata" 5 10 15 > out.txt)
diff -rq "$work_dir/cs-mine" "$work_dir/cs-gnu" > /dev/null || fail 'csplit integer-pattern output differs'
rm -rf "$work_dir/cs-mine" "$work_dir/cs-gnu"
printf 'a\nb\nSTART\nc\nd\nSTART\ne\nf\n' > "$work_dir/cspat"
mkdir -p "$work_dir/cs-mine" "$work_dir/cs-gnu"
(cd "$work_dir/cs-mine" && "$bin_dir/csplit" "$work_dir/cspat" '/START/' '{*}' > out.txt)
(cd "$work_dir/cs-gnu" && /usr/bin/csplit "$work_dir/cspat" '/START/' '{*}' > out.txt)
diff -rq "$work_dir/cs-mine" "$work_dir/cs-gnu" > /dev/null || fail 'csplit regex {*} output differs'
rm -rf "$work_dir/cs-mine" "$work_dir/cs-gnu"
mkdir -p "$work_dir/cs-mine" "$work_dir/cs-gnu"
(cd "$work_dir/cs-mine" && rc=0 && { "$bin_dir/csplit" "$work_dir/csdata" 5 100 > out.txt 2> err.txt || rc=$?; }; echo "exit=$rc" > exit.txt)
(cd "$work_dir/cs-gnu" && rc=0 && { /usr/bin/csplit "$work_dir/csdata" 5 100 > out.txt 2> /dev/null || rc=$?; }; echo "exit=$rc" > exit.txt)
diff "$work_dir/cs-mine/out.txt" "$work_dir/cs-gnu/out.txt" > /dev/null || fail 'csplit out-of-range stdout differs'
diff "$work_dir/cs-mine/exit.txt" "$work_dir/cs-gnu/exit.txt" > /dev/null || fail 'csplit out-of-range exit status differs'
if [[ -e "$work_dir/cs-mine/xx00" || -e "$work_dir/cs-mine/xx01" ]]; then
    fail 'csplit removed output files on error by default, should be absent'
fi

normalize_pr_date() {
    sed 's/^[0-9]\{4\}-[0-9]\{2\}-[0-9]\{2\} [0-9:]* /DATE /'
}
seq 1 10 > "$work_dir/prtest"
diff <("$bin_dir/pr" -l 20 "$work_dir/prtest" | normalize_pr_date) <(/usr/bin/pr -l 20 "$work_dir/prtest" | normalize_pr_date) > /dev/null || fail 'pr basic pagination output differs'
diff <("$bin_dir/pr" -l 20 -t -n "$work_dir/prtest") <(/usr/bin/pr -l 20 -t -n "$work_dir/prtest") > /dev/null || fail 'pr -t -n output differs'
diff <("$bin_dir/pr" -l 20 -t -o 4 "$work_dir/prtest") <(/usr/bin/pr -l 20 -t -o 4 "$work_dir/prtest") > /dev/null || fail 'pr -t -o 4 output differs'
diff <("$bin_dir/pr" -l 20 -F "$work_dir/prtest" | normalize_pr_date) <(/usr/bin/pr -l 20 -F "$work_dir/prtest" | normalize_pr_date) > /dev/null || fail 'pr -F output differs'
printf '1\n2\n3\n' > "$work_dir/pr3"
diff <("$bin_dir/pr" -l 15 "$work_dir/pr3" | normalize_pr_date) <(/usr/bin/pr -l 15 "$work_dir/pr3" | normalize_pr_date) > /dev/null || fail 'pr short-input padding output differs'
# Columns down (balanced on the last page), across, files in parallel,
# truncation and joined lines, separators, tabs both ways, control
# characters, numbering, page ranges, form feeds held to the next page;
# the header's date is the file's (fixed here), in TZ=UTC.
seq 200 > "$work_dir/pr200"
printf 'alpha\tbeta\nctl\001x\nback\bspace\na line too long for a narrow column of a page\n\fafter a form feed\n\tlast\n' > "$work_dir/prmixed"
touch -d '2020-05-06 07:08:09' "$work_dir/pr200" "$work_dir/prmixed"
# The header: -D as strftime has it, widths as mbswidth counts them.
for pr_flags in '-D %_5d|%^b|%G-W%V|%:z|%-%' '-D %c' '-h 日本語-é- x' '-h abc\001\377'; do
    diff <(TZ=Asia/Kolkata LC_ALL=C.UTF-8 "$bin_dir/pr" -l 11 "$pr_flags" "$work_dir/pr200" 2>&1 | to_end head -n 4) <(TZ=Asia/Kolkata LC_ALL=C.UTF-8 /usr/bin/pr -l 11 "$pr_flags" "$work_dir/pr200" 2>&1 | to_end head -n 4) > /dev/null || fail "pr $pr_flags header differs"
done
for pr_flags in '-3' '-2 -a' '-4 -t -a' '-m' '-3 -l 20' '-J -2' '-W 20' '-w 40 -3' '-s: -3' '-S|| -2' '-e:4 -t' '-i.5 -t' '-c' '-v' '-n:3 -2' '-N 5 -n' '-d -2' '-o 3 -2' '+2:3 -3' '-D %d.%m.%Y -2' '-F -3' '-T -2' '-2 -h TITLE'; do
    for pr_input in pr200 prmixed; do
        pr_files="$work_dir/$pr_input"
        [[ "$pr_flags" == -m ]] && pr_files="$work_dir/pr200 $work_dir/prmixed"
        diff <(TZ=UTC LC_ALL=C "$bin_dir/pr" $pr_flags $pr_files) <(TZ=UTC LC_ALL=C /usr/bin/pr $pr_flags $pr_files) > /dev/null || fail "pr $pr_flags $pr_input output differs"
    done
done

# What they write is gathered (output.mlx): many lines are whole, cost a few
# system calls (a line cost two, expand's one a character, each through
# brixOS' kernel lock), and what cannot be written is a failure.
seq 1 20000 > "$work_dir/lines"
awk '{ print $1 " " $1 * 7 }' "$work_dir/lines" > "$work_dir/pairs"
LC_ALL=C sort -k1,1 "$work_dir/pairs" > "$work_dir/ordered"
while read -r line; do
    LC_ALL=C eval "\"$bin_dir\"/$line" > "$work_dir/actual" || fail "$line fails"
    LC_ALL=C eval "/usr/bin/$line" > "$work_dir/expected"
    cmp "$work_dir/actual" "$work_dir/expected" || fail "$line differs"
    if command -v strace > /dev/null; then
        eval "strace -f -e trace=write -o \"$work_dir/calls\" \"$bin_dir\"/$line" > /dev/null
        calls=$(grep -c 'write(' "$work_dir/calls")
        [[ $calls -lt 40 ]] || fail "$line writes $calls times"
    fi
    status=0
    eval "\"$bin_dir\"/$line" > /dev/full 2> /dev/null || status=$?
    [[ $status -eq 1 ]] || fail "$line on a full disk ends with $status"
done <<EOF
seq 1 20000
tac $work_dir/lines
nl $work_dir/lines
uniq -c $work_dir/lines
cut -d' ' -f2 $work_dir/pairs
fold -w 3 $work_dir/lines
paste $work_dir/lines $work_dir/pairs
comm $work_dir/ordered $work_dir/ordered
join $work_dir/ordered $work_dir/ordered
expand $work_dir/pairs
unexpand -a $work_dir/pairs
base64 $work_dir/lines
base32 $work_dir/lines
basenc --base16 $work_dir/lines
ls -a /usr/bin
EOF
"$bin_dir/shuf" -o "$work_dir/mixed" "$work_dir/lines"
sort -n "$work_dir/mixed" | cmp - "$work_dir/lines" || fail "shuf -o loses lines"

# Every utility installs std.crash first thing in main: a crash says the
# function, the line and the callers on stderr and is kept in crashes.log.
for program in "$bin_dir"/*; do
    [[ -x "$program" ]] || continue
    grep -q -a 'mlxCompositorCrashed' "$program" || fail "$(basename "$program") does not carry the crash handler (std.crash)"
done

printf 'all coreutils smoke tests passed\n'
