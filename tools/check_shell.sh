#!/usr/bin/env bash
# flux (projects/shell) end to end:
#   - `-c` snippets against dash: words, quotes, parameters and their
#     operators, arithmetic, command substitution, globbing, pipelines,
#     redirections and heredocs, lists, if/for/while/until/case, functions,
#     builtins, exit statuses (stdout and the status must agree);
#   - what dash lacks (substrings, local, history) against expectations;
#   - a script file (by path, by shebang, from stdin, with -s) against dash;
#   - --parse dumps the tree (and says what is incomplete or wrong);
#   - the line editor through a pty: cursor keys, Ctrl-A/K, history recall,
#     completion, Ctrl-C, Ctrl-D, the history file;
#   - job control through a pty: Ctrl-Z, jobs, bg, fg, kill %n, wait %n,
#     and traps, aliases and set -u in an interactive session;
#   - a long loop does not grow the shell (its turns give their values
#     back), and everything above runs with what they give back poisoned.
#
#   tools/check_shell.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; [[ -f "${2:-}" ]] && cat "$2" >&2; exit 1; }

"$compiler" --quiet projects/shell/main.mlx -o "$work/flux"
sh=$work/flux
echo "ok   flux builds"
grep -q mlxCompositorCrashed "$sh" || fail "flux has no crash handler"

# --- -c snippets, against dash.
command -v dash > /dev/null || fail "dash is needed for the comparison"
export HOME=$work/home
mkdir -p "$HOME"
# The values each loop turn, item and command gives back are overwritten:
# one kept past its turn shows as a wrong result.
export MLX_TURNS_POISON=1
cd "$work"
printf 'one\ntwo\n' > two.txt
touch alpha.txt beta.txt gamma.md
snippets=(
    'echo hello world'
    "echo 'single \$x' \"double \\\$x\" plain\\ escaped"
    'x=5; echo "$x" | cat; echo ${x}y "${x}z" $x$x'
    'x=1 y=2; echo "$x-$y"; z=3 env | grep ^z=; echo "[$z]"'
    'echo $((1+2*3)) $((0x10 + 010 + 7 % 3)) $((1<<4)) $((5 > 3)) $(( (2+3)*4 )) $(( 7 / 2 )) $(( -7 / 2 ))'
    'echo $((9223372036854775807 + 1)) $((-9223372036854775807 - 2)) $((9223372036854775807 * 3)); x=9223372036854775807; echo $((x += 5)) $((x -= 9))'
    'x=3; echo $((x*x)) $((x += 2)) $x $((x ? 10 : 20)) $((!x)) $((x == 5 && 1))'
    'echo ${u:-def} ${HOME:+set} ${u-unset} "${u:-}" ${u:=now} $u'
    'x=abcdef; echo ${x#ab} ${x##*d} ${x%ef} ${x%%c*} ${#x} ${#}'
    'echo $(echo sub) `echo bq` "$(echo a; echo b)" "$(printf "x\n\n\n")"'
    'echo *.txt; echo "*.txt"; echo *.none; echo [ab]*.txt; echo ?lpha.txt'
    'set -f; echo *.txt'
    'mkdir -p quoted; cd quoted; touch "!mark" ./-dash apple berry; echo ["!"a]*; echo ["!"]mark; echo ./[a"-"z]*; echo [!"a"]e*'
    'for w in a b ! - m z; do case $w in ["!"a]) echo "$w one";; esac; case $w in [a"-"z]) echo "$w two";; esac; case $w in [!"!"a]) echo "$w three";; esac; done'
    'echo a b c | wc -w; printf "%s\n" one two | tail -1'
    'echo "a  b" > out.txt; cat < out.txt; echo more >> out.txt; wc -l < out.txt'
    'echo to-stderr >&2 2> /dev/null; echo visible 2>&1; echo hidden > /dev/null; echo end'
    'cat <<EOF
heredoc $((2+2)) $(echo sub)
EOF
cat <<"EOF"
literal $((2+2))
EOF
cat <<-EOF
	indented
	EOF'
    'for i in a b c; do echo "[$i]"; done; for w in; do echo never; done'
    'x="a b"; for w in $x; do echo "<$w>"; done; IFS=:; for p in a:b:c; do echo "<$p>"; done'
    'if true; then echo yes; else echo no; fi; if false; then echo a; elif true; then echo b; else echo c; fi'
    'i=0; while [ $i -lt 3 ]; do i=$((i+1)); done; echo $i; until [ -n "$d" ]; do d=yes; done; echo $d'
    'for i in 1 2 3 4; do if [ $i = 2 ]; then continue; fi; if [ $i = 4 ]; then break; fi; echo $i; done'
    'case foo in f*) echo yes;; *) echo no;; esac; case x in a|x) echo alt;; esac; case "" in "") echo empty;; esac'
    'f() { echo "args=$# first=$1"; return 3; }; f one two; echo "status=$?"'
    'g() { echo "$@"; }; g "a b" c; h() ( echo sub; ); h'
    'set -- p q r; echo "$@" "$*" $#; shift; echo $1; set -- a b; printf "[%s]" "$@"; echo; set --; printf "[%s]" "$@"; echo'
    'printf "[%s]" "" "$u" '"''"'; echo; printf "%d-%s-%5s|%-3s|%%\n" 42 str ab cd'
    'echo -n no-newline; echo; echo a\tb; echo "a\tb"'
    'cd /; pwd; cd /tmp && pwd; (cd /usr; pwd); pwd'
    'if [ 1 -lt 2 ] && test -d / && [ -f two.txt ] && [ ! -e none ] && [ -n x ] && [ -z "" ] && [ a = a ] && [ a != b ]; then echo tests; fi'
    'test "a" = "a" -a 1 -eq 1 && echo both; [ 1 -eq 2 -o 2 -eq 2 ] && echo either'
    'nonexistent_cmd 2>/dev/null; echo "status=$?"; /bin/false; echo $?; true; echo $?; (exit 5); echo $?; x=$(false); echo $?'
    'false || echo fallback; true && echo and; ! false && echo negated; false && echo no || echo yes'
    'echo a; { echo b; echo c; } | wc -l; ( echo d; echo e ) | wc -l'
    'set -e; false; echo not-reached'
    'set -e; false || true; echo reached; if false; then :; fi; echo still'
    'exec echo exec-replaced; echo not-here'
    'eval "echo ev\$((1+1))"; x="echo nested"; eval $x'
    'export FOO=bar; env | grep ^FOO; unset FOO; echo "[$FOO]"'
    'readonly R=1; (R=2) 2>/dev/null; echo $R'
    'type echo; type nonexistent_cmd 2>/dev/null; echo $?; command -v echo; command echo direct'
    'read a b <<EOF
one two three
EOF
echo "a=$a b=$b"; echo "x  y" | { read l; echo "<$l>"; }'
    'echo abc | tr a-z A-Z; echo one two | { read a b; echo $b $a; }'
    'sleep 0.1 & wait; echo waited; sleep 0.1 & wait $!; echo $?'
    'umask 022; umask; umask 077; umask'
    'trap "echo bye" EXIT; echo main'
    'echo done; exit 7'
    'x=$(printf "%s" "$(seq 1 3000 | tr -d "\n")"); echo ${#x}'
    # Enough values set again to compact the variables' arena while a
    # later variable's name lies before an earlier one's newest value.
    'x=; n=0; while test $n -lt 1200; do x="${x}abc"; n=$((n+1)); done; echo $n ${#x}'
    'echo one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen'
    'echo ~ | grep -c /; echo "~"; echo ~/x | grep -c home'
    'echo $(( 2 ** 3 )) 2>/dev/null || echo no-power'
    'a=1; b=$a; a=2; echo $b $a'
    'echo "line1
line2"; echo "tab	here"'
    'echo a\
b'
    'echo $((1 + $(echo 2) + ${x:-3}))'
    ': ; echo colon; true; echo $?'
    'echo "$(echo "nested \"quotes\"")"'
    'f() { return; }; f; echo $?; g() { false; }; g; echo $?'
    'while read line; do echo "got $line"; done < two.txt'
    'printf "%s\n" a b c | while read l; do echo "<$l>"; done; echo after'
    'if echo piped | grep -q piped; then echo found; fi'
    'x=; echo "[${x:-empty}]" "[${x-set}]"'
    'echo ${#*} $# "${*:-none}"'
    'trap "echo caught" USR1; kill -USR1 $$; echo after'
    'trap "echo bye" EXIT; echo main'
    'trap "" USR1; kill -USR1 $$; echo survived'
    'trap "echo t" TERM INT; trap'
    'trap "echo t" TERM; trap - TERM; trap; echo listed'
    'trap "echo caught $?" USR1; false; kill -USR1 $$; echo "status $?"'
    'trap "echo in-trap; exit 7" USR1; kill -USR1 $$; echo not-reached'
    'sleep 1 & trap "echo got" USR1; kill -USR1 $$; wait; echo w=$?'
    '(exit 3) & wait %1; echo $?'
    'sleep 0.2 & wait $!; echo $?'
    'set -u; echo ${nope:-d} "${nope-x}" ok'
    'set -u; echo $nope; echo not-reached'
    'set -u; echo "${1}"; echo not-reached'
    'set -u; set -- a; echo "$1" "$@" $#; echo ${#nope}'
    'set -- -a -b val -c rest; while getopts ab:c o; do echo "$o:${OPTARG-}"; done; echo $OPTIND; shift $((OPTIND-1)); echo "$@"'
    'set -- -ab val -x; while getopts :ab:c o; do echo "$o:${OPTARG-}"; done; echo $OPTIND'
    'set -- -b; while getopts :b: o; do echo "$o:${OPTARG-}"; done'
    'set -- -b; getopts b: o; echo "$?:$o:${OPTARG-}"'
    'f() { OPTIND=1; while getopts xy: o "$@"; do echo "$o=${OPTARG-}"; done; }; f -x -y 1; f -y 2'
    'alias e="echo al"
e x; unalias e; alias ll="ls -1"; alias; alias ll'
    'alias say="echo said"
x=1 say hi; say "$x"; unalias -a; alias'
    'alias ls="ls -1"; alias nest="ls"
nest *.txt'
    'alias su="echo prefix "; alias who="echo chained"
su who'
    'alias e=echo
e one; unalias e
e two'
)
index=0
for snippet in "${snippets[@]}"; do
    index=$((index + 1))
    set +e
    dash -c "$snippet" > "$work/dash.out" 2> /dev/null
    dash_status=$?
    timeout 10 "$sh" -c "$snippet" > "$work/mlx.out" 2> "$work/mlx.err"
    mlx_status=$?
    set -e
    if [[ $dash_status -ne $mlx_status ]] || ! cmp -s "$work/dash.out" "$work/mlx.out"; then
        {
            echo "snippet $index: $snippet"
            echo "--- dash (exit $dash_status)"; cat "$work/dash.out"
            echo "--- flux (exit $mlx_status)"; cat "$work/mlx.out"; cat "$work/mlx.err"
        } > "$work/diff.txt"
        fail "flux and dash disagree on snippet $index" "$work/diff.txt"
    fi
done
echo "ok   $index -c snippets agree with dash (output and status)"

# --- What dash lacks.
expect() {
    local snippet=$1 expected=$2 status=${3:-0}
    set +e
    timeout 10 "$sh" -c "$snippet" > "$work/mlx.out" 2> "$work/mlx.err"
    local got=$?
    set -e
    if [[ $got -ne $status ]] || [[ "$(cat "$work/mlx.out")" != "$expected" ]]; then
        { echo "snippet: $snippet"; echo "expected (exit $status): $expected"; echo "got (exit $got):"; cat "$work/mlx.out" "$work/mlx.err"; } > "$work/diff.txt"
        fail "flux: unexpected result" "$work/diff.txt"
    fi
}
expect 'x=abcdef; echo ${x:2:2} ${x:3} ${x:0:1}' 'cd def a'
expect 'f() { local v=in; echo $v; }; v=out; f; echo $v' $'in\nout'
# Numbers past 64 bits: arithmetic goes round, a parameter's, a job's or a
# signal's is none, and a process id the kernel would read as -1 (every
# process) is refused.
expect 'echo $((-9223372036854775808 / -1)) $((-9223372036854775808 % -1)) $((0xffffffffffffffff))' '-9223372036854775808 0 -1'
expect 'echo a${99999999999999999999}b; wait %99999999999999999999; echo $?; printf "%99999999999999999999s" a | wc -c' $'ab\n127\n65536'
expect 'kill -0 4294967295 2>/dev/null; echo $?; kill -0 99999999999999999999 2>/dev/null; echo $?' $'1\n1'
expect 'local x 2>&1' 'flux: local: not in a function' 1
expect 'echo $((1+2' '' 2
expect 'echo ${x!y}; echo not-reached' '' 2
expect 'help | tr " " "\n" | grep -c "^cd$"' '1'
expect 'echo ${x:?unset}; echo not-reached' '' 2
expect 'echo ${x:?unset} || echo not-reached' '' 2
expect '(echo ${x:?unset}) 2>&1; echo "reached $?"' $'flux: x: unset\nreached 2'
# A job killed by TERM: wait says 143 (dash says 0 there).
expect 'sleep 5 & kill %1; wait %1; echo $?' '143'
expect '(set -u; echo $nope) 2>&1; echo "reached $?"' $'flux: nope: parameter not set\nreached 2'
expect 'alias x=y; type x; alias nothing' $'x is an alias for y' 1
expect 'fg' '' 1
expect 'trap "echo one" USR1 USR2; kill -USR2 $$; trap - USR1; trap' $'one\ntrap -- '"'"'echo one'"'"' USR2'
expect 'echo $-; set -u; set -f; echo $-' $'\nfu'
expect 'getopts' '' 2
echo "ok   substrings, local, help, \${x:?} ends a script as expected"

# --- Scripts.
cat > "$work/script.sh" <<'SCRIPT'
#!/bin/sh
count=0
for name in "$@"; do
    count=$((count + 1))
    case $name in
        -*) echo "option $name" ;;
        *.txt) echo "text file $name" ;;
        *) echo "other $name" ;;
    esac
done
echo "count=$count"
greet() {
    local who=$1
    echo "hello, ${who:-world}"
}
greet
greet mlx
if [ "$count" -gt 2 ]; then echo many; elif [ "$count" -eq 2 ]; then echo two; else echo few; fi
total=0
i=1
while [ $i -le 10 ]; do
    total=$((total + i))
    i=$((i + 1))
done
echo "total=$total"
echo "lines: $(printf 'a\nb\nc\n' | wc -l)"
x="spaced   out"
printf '[%s]\n' $x
printf '[%s]\n' "$x"
echo "$#: $1 $2"
shift 1
echo "$#: $1"
exit 3
SCRIPT
set +e
dash "$work/script.sh" -v notes.txt other > "$work/dash.out" 2>&1
dash_status=$?
timeout 10 "$sh" "$work/script.sh" -v notes.txt other > "$work/mlx.out" 2>&1
mlx_status=$?
set -e
[[ $dash_status -eq 3 && $mlx_status -eq 3 ]] || fail "the script's exit status: dash $dash_status, flux $mlx_status" "$work/mlx.out"
cmp -s "$work/dash.out" "$work/mlx.out" || { diff "$work/dash.out" "$work/mlx.out" > "$work/diff.txt" || true; fail "the script's output differs from dash" "$work/diff.txt"; }
echo "ok   a script by path: as dash (exit 3)"

# What cannot be read whole is no script, not an empty one that ends well
# (a folder here; a damaged program in brixOS: check_brix_unpack.sh).
set +e
timeout 10 "$sh" "$work" > "$work/mlx.out" 2>&1
folder_status=$?
timeout 10 "$sh" "$work/none.sh" > "$work/none.out" 2>&1
none_status=$?
set -e
[[ $folder_status -eq 126 && $none_status -eq 127 ]] || fail "a folder as a script ends with $folder_status, a missing one with $none_status" "$work/mlx.out"
grep -q 'cannot read' "$work/mlx.out" || fail "a folder as a script is not said to be unreadable" "$work/mlx.out"
echo "ok   a script that cannot be read is said to be so (126), a missing one too (127)"

sed -i "1s|.*|#!$sh|" "$work/script.sh"
chmod +x "$work/script.sh"
set +e
"$work/script.sh" a > "$work/mlx.out" 2>&1
set -e
head -1 "$work/mlx.out" | to_end grep -q '^other a$' || fail "the script by shebang" "$work/mlx.out"
printf 'echo from stdin\necho "$1"\n' | timeout 10 "$sh" -s argone > "$work/mlx.out" 2>&1
[[ "$(cat "$work/mlx.out")" == $'from stdin\nargone' ]] || fail "a script from stdin with -s" "$work/mlx.out"
printf 'echo plain stdin\n' | timeout 10 "$sh" > "$work/mlx.out" 2>&1
[[ "$(cat "$work/mlx.out")" == 'plain stdin' ]] || fail "a script from stdin" "$work/mlx.out"
echo "ok   a script by shebang, from stdin, with -s"

# /usr/bin/mlx is always on PATH: appended once to the environment's
# (a console login's from /etc/login.defs lacks it), the default without one.
[[ "$(env -i PATH=/usr/bin:/bin "$sh" -c 'echo "$PATH"')" == /usr/bin:/bin:/usr/bin/mlx ]] || fail "/usr/bin/mlx was not appended to PATH"
[[ "$(env -i PATH=/usr/bin/mlx:/bin "$sh" -c 'echo "$PATH"')" == /usr/bin/mlx:/bin ]] || fail "/usr/bin/mlx was appended twice"
[[ "$(env -i "$sh" -c 'echo "$PATH"')" == /usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/bin/mlx ]] || fail "the default PATH lacks /usr/bin/mlx"
echo "ok   /usr/bin/mlx is on PATH once, whatever PATH flux was given"

# --- --parse.
"$sh" --parse 'if [ -f x ]; then cat x | wc -l > n; fi; f() { echo "$@"; }' > "$work/parse.out" 2>&1
for expected in '^list$' '^  andor$' '^      if$' 'word \[\[\]' 'word \[wc\]' 'redirect' '^      function \[f\]'; do
    grep -q -- "$expected" "$work/parse.out" || fail "--parse: no $expected in the dump" "$work/parse.out"
done
set +e
"$sh" --parse 'if true; then' > "$work/parse.out" 2>&1
incomplete_status=$?
"$sh" --parse 'fi' > "$work/parse2.out" 2>&1
syntax_status=$?
set -e
grep -qi 'incomplete' "$work/parse.out" || fail "--parse of an unfinished if does not say incomplete" "$work/parse.out"
grep -qi 'syntax error' "$work/parse2.out" || fail "--parse of a stray fi does not say syntax error" "$work/parse2.out"
[[ $incomplete_status -ne 0 && $syntax_status -ne 0 ]] || fail "--parse exits 0 on bad input"
echo "ok   --parse: the tree, incomplete input, a syntax error"

# --- The line editor on a pty.
command -v python3 > /dev/null || { echo "skip the line editor (no python3)"; echo PASS; exit 0; }
rm -f "$HOME/.mlx_sh_history"
cat > "$work/drive.py" <<'PY'
import os, pty, sys, time, select
shell = sys.argv[1]
pid, fd = pty.fork()
if pid == 0:
    os.environ["TERM"] = "xterm-256color"
    os.environ["PS1"] = "P> "
    os.execv(shell, [shell, "-i"])
def read_for(seconds):
    out = b""
    end = time.time() + seconds
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.05)
        if r:
            try:
                data = os.read(fd, 4096)
            except OSError:
                break
            if not data:
                break
            out += data
    return out
def send(data, wait=0.4):
    os.write(fd, data)
    return read_for(wait)
log = read_for(0.8)
log += send(b"echo hello wrld")
log += send(b"\x1b[D\x1b[D\x1b[D")      # left, before the r
log += send(b"o")
log += send(b"\r", 0.6)
log += send(b"\x1b[A")                   # the line again from the history
log += send(b"\x01")                     # Ctrl-A
log += send(b"\x0b")                     # Ctrl-K
log += send(b"echo second\r", 0.6)
log += send(b"ech\t")                    # completes the command
log += send(b"/us\t")                    # completes the path
log += send(b"\r", 0.6)
log += send(b"echo cancelled")
log += send(b"\x03", 0.6)                # Ctrl-C drops the line
log += send(b"echo after\r", 0.6)
log += send(b"\x04", 1.0)                # Ctrl-D leaves
time.sleep(0.3)
try:
    _, status = os.waitpid(pid, os.WNOHANG)
except ChildProcessError:
    status = -1
sys.stdout.buffer.write(log)
sys.stdout.write("\n--- status %d\n" % status)
PY
timeout 60 python3 -I "$work/drive.py" "$sh" > "$work/pty.log" 2>&1 || fail "the pty driver failed" "$work/pty.log"
plain=$(sed 's/\x1b\[[0-9;]*[A-Za-z]//g; s/\r//g' "$work/pty.log")
for expected in 'hello world' 'second' '^/usr/' 'after' '--- status 0'; do
    grep -q -- "$expected" <<< "$plain" || fail "the line editor: no '$expected' in the session" "$work/pty.log"
done
grep -q 'cancelled' <<< "$plain" && { grep -q '^cancelled$' <<< "$plain" && fail "Ctrl-C ran the cancelled line" "$work/pty.log"; }
[[ "$(cat "$HOME/.mlx_sh_history")" == $'echo hello world\necho second\necho /usr/\necho after' ]] || fail "the history file" "$HOME/.mlx_sh_history"
echo "ok   the line editor: cursor keys, Ctrl-A/K, history, completion, Ctrl-C, Ctrl-D, the history file"

# --- Job control on a pty: Ctrl-Z stops the foreground job, jobs, bg, fg,
# Ctrl-C, kill %n, wait %n, a trap and an alias in the session, set -u
# does not end an interactive shell, exit warns of stopped jobs.
cat > "$work/jobs.py" <<'PY'
import os, pty, sys, time, select
shell = sys.argv[1]
pid, fd = pty.fork()
if pid == 0:
    os.environ["TERM"] = "xterm-256color"
    os.environ["PS1"] = "P> "
    os.execv(shell, [shell, "-i"])
def read_for(seconds):
    out = b""
    end = time.time() + seconds
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.05)
        if r:
            try:
                data = os.read(fd, 4096)
            except OSError:
                break
            if not data:
                break
            out += data
    return out
def send(data, wait=0.5):
    os.write(fd, data)
    return read_for(wait)
log = read_for(0.8)
log += send(b"sleep 30\r", 0.6)
log += send(b"\x1a", 0.8)                # Ctrl-Z stops it
log += send(b"echo status=$?\r", 0.6)
log += send(b"jobs\r", 0.6)
log += send(b"bg\r", 0.6)
log += send(b"jobs | sed s/Running/going/\r", 0.8)
log += send(b"fg\r", 0.8)
log += send(b"\x03", 0.8)                # Ctrl-C ends it
log += send(b"echo after-int=$?\r", 0.6)
log += send(b"sleep 30 &\r", 0.6)
# One line: at a prompt between them the job may already be reported done
# (and forgotten, as bash does), which would make wait %1 a race.
log += send(b"kill %1; wait %1; echo waited=$?\r", 0.8)
log += send(b"jobs; echo jobs-done\r", 0.6)
log += send(b"trap 'echo trapped' USR1; kill -USR1 $$\r", 0.8)
log += send(b"alias hi='echo hello'\r", 0.5)
log += send(b"hi there\r", 0.6)
log += send(b"set -u; echo $undefined_thing; echo still-here\r", 0.6)
log += send(b"sleep 30\r", 0.6)
log += send(b"\x1a", 0.8)
log += send(b"exit\r", 0.6)              # warned: a stopped job
log += send(b"kill %1; exit\r", 1.0)
time.sleep(0.3)
try:
    _, status = os.waitpid(pid, os.WNOHANG)
except ChildProcessError:
    status = -1
sys.stdout.buffer.write(log)
sys.stdout.write("\n--- status %d\n" % status)
PY
timeout 60 python3 -I "$work/jobs.py" "$sh" > "$work/jobs.log" 2>&1 || fail "the job control driver failed" "$work/jobs.log"
plain=$(sed 's/\x1b\[[0-9;]*[A-Za-z]//g; s/\r//g' "$work/jobs.log")
for expected in '^\[1\]+ Stopped  sleep 30' '^status=148' '^\[1\]+ sleep 30 &' '^\[1\]+ going  sleep 30' '^after-int=130' '^waited=143' '^jobs-done' '^trapped' '^hello there' 'undefined_thing: parameter not set' '^still-here' 'You have stopped jobs' '--- status 0'; do
    grep -q -- "$expected" <<< "$plain" || fail "job control: no '$expected' in the session" "$work/jobs.log"
done
echo "ok   job control on a pty: Ctrl-Z, jobs, bg, fg, Ctrl-C, kill %n, wait %n; traps, aliases and set -u in a session"

# --- A long loop: its turns give their values back, so the shell stays
# small (it grew by about 17 KiB a turn and failed after some 60000).
resident() { "$sh" -c "i=0; while test \$i -lt $1; do i=\$((i+1)); x=\"\$x\$i\"; done; for w in a b c; do :; done; grep VmRSS /proc/\$\$/status" | awk '{ print $2 }'; }
small=$(resident 200)
large=$(resident 20000)
[[ -n "$small" && -n "$large" && $large -lt $((small + 4096)) ]] || fail "a loop of 20000 turns grew the shell from $small KiB to $large KiB"
echo "ok   a loop of 20000 turns: $large KiB resident (200 turns: $small KiB)"

# --- Many words, many files, long output and a function without an end:
# a command has up to 65535 words, a pattern as many paths as there are
# files (4096 were taken and the rest left out without a word), echo's
# output is whole, and what does not fit is said.
mkdir -p "$work/many/h"
(cd "$work/many" && seq 1 5000 | split -l 1 -a 4 - q && touch h/b h/a h/c)
many=$(cd "$work/many" && "$sh" -c '
echo $(seq 1 60000) | wc -w
n=0; for i in $(seq 1 60000); do n=$i; done; echo $n
(echo $(seq 1 70000)); echo "status $?"
for i in q*; do n=$i; done; echo q* | wc -w; echo $n
echo */[ab] h/z*
f() { if [ $1 = 0 ]; then echo deep; else f $(($1-1)) a b c; fi; }
f 120; f 100000; echo "status $?"' 2>&1) || true
paths=$(cd "$work/many" && "$sh" -c 'echo q*' | tr ' ' '\n' | cmp - <(cd "$work/many" && LC_ALL=C ls -d q*) && echo same) || true
[[ "$many" == $'60000\n60000\nflux: too many words\nstatus 2\n5000\nqahkh\nh/a h/b h/z*\ndeep\nflux: functions call one another too deep\nstatus 2' && $paths == same ]] || fail "many words, files or calls: $many"
echo "ok   60000 words, 5000 files for one pattern in order, too many words and too deep calls said"

echo PASS
