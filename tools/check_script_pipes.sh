#!/usr/bin/env bash
# Checks that no shell script of this repository asks a pipe a question
# whose answer depends on how many bytes the writer had left, or that
# takes the writer's failure for its answer.
#
# Under `set -o pipefail` a pipeline fails when any of its commands
# fails. A reader that stops before its input ends (`grep -q` at its
# first match, `head` after its lines, `grep -m`, `sed` with `q`, `awk`
# with `exit`, a `read` of one line, a loop left by `break`) closes the
# pipe; a writer that still has bytes to write is then killed by SIGPIPE
# (status 141) and the pipeline fails although the reader found what it
# looked for. Whether the writer still had bytes is a matter of block
# sizes and of timing, so
#
#     output | grep -q 'the line' || fail "no line"      fails with the line there,
#     output | grep -q 'bad thing' && fail "bad thing"   passes with the bad thing there,
#     first=$(output | head -n 1)                         ends a `set -e` script,
#
# each now and then, and more often the longer the output grows.
#
# The rule: in a script that sets pipefail (or is sourced by one that
# does), a reader that can stop early is run by `to_end`, a function the
# script defines itself, in these words:
#
#     to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }
#
# (`output | to_end grep -q 'the line'`, `$(output | to_end head -n 1)`.)
# It runs the reader, then reads the rest of the pipe to its end, and
# returns the reader's status. The writer always writes all it has, so
# the pipeline's status is never an accident of sizes. Its writer must
# end: after `yes`, `tail -f` or a FIFO whose writer keeps it open,
# `to_end` waits for ever (there `set +o pipefail` ... `set -o pipefail`
# around the pipeline is the form, as projects/coreutils has it for
# `yes | head`).
#
# A failing writer (a missing file, a program that ends with an error)
# makes the pipeline fail, as before. That is the answer "no": it counts
# where a line found means success (`output | to_end grep -q 'the line'
# || fail`), and it is taken for "not found" where a line found means
# failure (`output | to_end grep -q 'bad thing' && fail`, `if ...; then
# fail`), which then passes whatever the writer did. Such a question is
# asked of a file the writer wrote in a command of its own, which `set
# -e` stops at when the writer fails:
#
#     output > "$work/now"
#     grep -q 'bad thing' "$work/now" && fail "bad thing"
#
# Not `|| true` behind the pipeline either: that takes the writer's
# failure away in both kinds of question. (A count that is to be 0 or
# more: `awk '/x/ { n++ } END { print n + 0 }'` reads to the end and says
# 0 itself.)
#
# What this check reports:
#
#   - a pipe's reader that can stop early and is not run by `to_end`,
#     where pipefail is on: grep -q, -m and -l, head, read, mapfile -n,
#     sed with q or Q, awk with exit or nextfile (outside its END blocks
#     and its strings), od -N, xxd -l, hexdump -n, dd count=, cmp -n, and
#     a command that reads nothing (true, echo); also behind timeout,
#     nice, env, stdbuf and the like, with their options;
#   - `head`, `grep -q`, `read` and the like with no file to read and no
#     redirection (`-` and /dev/stdin are no file), first in their
#     pipeline in a function or in a group that a pipe feeds (`writer |
#     { ...; }`, `writer | ( ... )`): they read what their function or
#     group is given, which is a pipe's reader by another name; not when
#     a later command of the function or group reads the rest
#     (`writer | { read -r header; sort; }`);
#   - a loop that reads a pipe and is left by `break`, `return` or
#     `exit`, or ended by its condition beyond the `read` (`while read
#     -r line && ...`), and a `for` loop that a pipe feeds and that
#     `read`s in its rounds;
#   - a question through a pipe where a line found means failure (`P &&
#     fail`, `if P; then fail`, `! P || fail`, P a pipeline ending in
#     grep), as above;
#   - `to_end` after a writer that never ends (yes, tail -f, cat of
#     /dev/zero);
#   - a script that uses `to_end` and does not define it in the words
#     above, or runs it outside a function with nothing piped into it (it
#     would read the script's own input to its end), and a function
#     exported for another bash (`export -f NAME`, run by `xargs ... bash
#     -c 'NAME ...'`) that uses `to_end` when `to_end` is not exported
#     with it.
#
# Where pipefail is on: from `set -o pipefail` (or -euo pipefail, set -o
# "pipefail", shopt -so pipefail, a `#!` line's -o pipefail) to `set +o
# pipefail`, or in a script that one with pipefail sources; in a
# subshell, a substitution or backquotes as around them, and what they
# set stays in them. A function that the script exports with `export -f`
# and does not call itself runs in the bash another program starts: it
# has no pipefail there unless the script exports SHELLOPTS.
#
# What it cannot see: a reader it does not know to stop early (a program
# of ours, perl, ruby or `python3 -c` with a `break`; --readers lists
# every reader there is), a reader named by a variable
# (`"${GREP:-grep}" -q`), a pipeline in a string that another shell runs
# (`bash -c '...'`), which has pipefail only if the string sets it, and
# a question whose found means failure in other words than the ones
# above (a `then` that does more than fail, a helper that says "no").
#
# The scripts read are the tracked and the new files of the checkout that
# end in .sh or begin with a shell's `#!` line, without WebKit's sources
# (projects/webkit/upstream is not ours to change). A script that a
# here-document writes (its first line a shell's `#!`, or pipefail set in
# it) is read as a script of its own. Other here-documents, comments and
# quoted text are not code and are not read. The check's own cases run
# first, every time.
#
#   tools/check_script_pipes.sh                every script of the checkout
#   tools/check_script_pipes.sh FILE...        these files
#   tools/check_script_pipes.sh --self-test    this check's own cases alone
#   tools/check_script_pipes.sh --readers [FILE...]
#                                              every pipe's reader by name,
#                                              and how often (what the
#                                              rules above do not know of
#                                              is seen there)
#   tools/check_script_pipes.sh --readers=NAME [FILE...]
#                                              where NAME reads a pipe
#
# It needs bash, awk and, for the list of scripts, git; it builds nothing.
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# The scanner. It reads the names of the scripts from its input (a name,
# a tab, 1 when the script starts under pipefail because one that sets it
# sources it) and prints two lines for each finding.
cat > "$work/scan.awk" <<'AWK'
function is_space(c) { return c == " " || c == "\t" }

# A stage's text for a message: one line, not too long.
function shown(text) {
    gsub(SEP, " ", text)
    gsub(/[ \t\n]+/, " ", text)
    sub(/^ /, "", text)
    sub(/ $/, "", text)
    if (length(text) > 100) text = substr(text, 1, 97) "..."
    return text
}

# (The first of a file's two readings only learns what the second needs:
# which functions are exported, and from where each is called.)
function report(line, text, why) {
    if (collecting) return
    findings++
    printf "%s:%d: %s\n    %s\n", display, line + offset, why, shown(text)
}

# A word without its quotes.
function bare(word) {
    gsub(/["']/, "", word)
    return word
}

# A word as its command gets it: '...' as it is, "..." with \" \$ \` \\
# undone, $'...' with its backslashes, a backslash outside quotes.
function unquoted(word,    out, i, n, c, d, q) {
    out = ""; q = ""; n = length(word); i = 1
    while (i <= n) {
        c = substr(word, i, 1)
        d = substr(word, i + 1, 1)
        if (q == "'") { if (c == "'") q = ""; else out = out c; i++; continue }
        if (q == "$") {
            if (c == "'") { q = ""; i++; continue }
            if (c == "\\") { out = out d; i += 2; continue }
            out = out c; i++; continue
        }
        if (q == "\"") {
            if (c == "\"") { q = ""; i++; continue }
            if (c == "\\" && d != "" && index("$`\"\\", d) > 0) { out = out d; i += 2; continue }
            out = out c; i++; continue
        }
        if (c == "$" && d == "'") { q = "$"; i += 2; continue }
        if (c == "'" || c == "\"") { q = c; i++; continue }
        if (c == "\\") { out = out d; i += 2; continue }
        out = out c; i++
    }
    return out
}

# Appends s to the stage of every code level: as it is to the levels
# around the innermost, and to the innermost with a blank made a word
# separator when `code` says that s is code there.
function append(s, code,    k) {
    for (k = 1; k < ncode; k++) buf[k] = buf[k] s
    if (code && is_space(s)) {
        buf[ncode] = buf[ncode] SEP
    } else {
        if (buf[ncode] !~ NONBLANK) start[ncode] = line_number
        buf[ncode] = buf[ncode] s
        lastc[ncode] = substr(s, length(s), 1)
    }
}
# The same for an operator that ended a stage of the innermost level.
function append_around(s,    k) {
    for (k = 1; k < ncode; k++) buf[k] = buf[k] s
}

function push(type) { stack[++sp] = type; depth_m[sp] = 0 }
function pop() { if (sp > 0) sp-- }
function clear_level(L) {
    buf[L] = ""; after[L] = 0; lastc[L] = ""; start[L] = line_number
    cased[L] = 0; in_pattern[L] = 0; loop[L] = 0; loop_why[L] = ""; loop_kind[L] = ""; loop_cond[L] = 0
    braces[L] = 0; function_pending[L] = 0; function_open[L] = 0
    function_name[L] = ""; function_name_open[L] = ""; function_pipefail[L] = -1
    pipe_stages[L] = 0; pipe_bang[L] = 0; pipe_endless[L] = ""
    cond_if[L] = 0; negatives[L] = 0; negative_then[L] = 0; negative_after[L] = ""
    subshell_first[L] = 0
    forget_scopes(L)
}
# The groups of code level L that are still open (a level of the same
# number before it that ended inside one).
function forget_scopes(L,    key, part, gone, k, count) {
    count = 0
    for (key in scope) { split(key, part, SUBSEP); if (part[1] == L) gone[++count] = key }
    for (k = 1; k <= count; k++) delete scope[gone[k]]
}
# A subshell, a substitution, backquotes: a code level of its own, which
# starts with the pipefail of the level around it and does not change it.
function push_code(type) {
    push(type)
    clear_level(++ncode)
    level_pipefail[ncode] = pipefail
}
function pop_code() {
    boundary(")")
    close_scope(ncode, 0)
    if (ncode > 1) { pipefail = level_pipefail[ncode]; ncode-- }
    pop()
}

# Whether the innermost stage has no command yet (only words that come
# before one).
function at_command_start(    text) {
    text = buf[ncode]
    gsub(SEP, "  ", text)
    gsub(/(^| )(if|then|else|elif|do|while|until|for|time|!|\{)( |$)/, " ", text)
    return text !~ NONBLANK
}

# Whether code level L lies in a function's body.
function in_function(L,    k) {
    for (k = 1; k <= L; k++) if (function_open[k] > 0) return 1
    return 0
}

# The name of the function whose body code level L is in, or "".
function enclosing_function(L,    k) {
    for (k = L; k >= 1; k--) if (function_open[k] > 0) return function_name_open[k]
    return ""
}

# The exported function (export -f) whose body code level L is in, or "".
function exported_function(L,    k) {
    for (k = L; k >= 1; k--) if (function_open[k] > 0 && (function_name_open[k] in exported)) return function_name_open[k]
    return ""
}

# Whether the words before the command (if, !, then ...) have w.
function has_lead(w) { return index(leads " ", " " w " ") > 0 }

# Whether option word w of the command `prefix` (one that runs another)
# takes the next word as its argument.
function takes_argument(prefix, w,    letters, k, c) {
    if (w ~ /^--/) {
        if (w ~ /=/) return 0
        if (prefix == "timeout") return w ~ /^--(signal|kill-after)$/
        if (prefix == "nice") return w == "--adjustment"
        if (prefix == "env") return w ~ /^--(unset|chdir|split-string)$/
        if (prefix == "sudo") return w ~ /^--(user|group|host|prompt|role|type|other-user|command-timeout|close-from|chdir)$/
        if (prefix == "stdbuf") return w ~ /^--(input|output|error)$/
        if (prefix == "ionice") return w ~ /^--(class|classdata|pid|pgid|uid)$/
        return 0
    }
    letters = ""
    if (prefix == "timeout") letters = "sk"
    else if (prefix == "nice") letters = "n"
    else if (prefix == "env") letters = "uCS"
    else if (prefix == "sudo") letters = "ughprtUTCD"
    else if (prefix == "stdbuf") letters = "ioe"
    else if (prefix == "exec") letters = "a"
    else if (prefix == "ionice") letters = "cnpPu"
    for (k = 2; k <= length(w); k++) {
        c = substr(w, k, 1)
        if (index(letters, c) > 0) return k == length(w)
    }
    return 0
}

# The words of a stage into W (1..n) without the words before its
# command; returns n. Sets `lead` to the first of those words, `leads`
# to all of them and `lead_braces` to how many of them are `{`.
function words_of(text, W,    raw, n, m, k, w, prefix) {
    sub("^(" SEP "|\n)+", "", text)
    m = split(text, raw, SEP "+")
    n = 0
    lead = ""
    leads = ""
    lead_braces = 0
    prefix = ""
    for (k = 1; k <= m; k++) {
        w = raw[k]
        if (w == "") continue
        if (n == 0) {
            # The options of a command that runs another, and its own
            # words (timeout's duration).
            if (prefix != "") {
                if (w ~ /^-./ && w != "--") { if (takes_argument(prefix, w)) k++; continue }
                if (w == "--" || w == "-") { if (prefix != "timeout") prefix = ""; continue }
                if (prefix == "timeout") { prefix = ""; continue }
                prefix = ""
            }
            if (w ~ /^(if|then|else|elif|do|while|until|time|!|\{|function)$/) {
                if (lead == "") lead = w
                leads = leads " " w
                if (w == "{") lead_braces++
                if (w == "time") prefix = "time"
                if (w == "function") {
                    k++
                    function_pending[ncode] = 1
                    function_name[ncode] = raw[k]
                    sub(/\(\)$/, "", function_name[ncode])
                }
                continue
            }
            # NAME=value before the command, and commands that run another.
            if (w ~ /^[A-Za-z_][A-Za-z_0-9]*(\[[^]]*\])?\+?=/) continue
            if (w ~ /^(command|exec|env|sudo|nice|nohup|builtin|timeout|stdbuf|setsid|ionice)$/) { prefix = w; continue }
        }
        W[++n] = w
    }
    return n
}

function command_name(word) {
    word = bare(word)
    sub(/^.*\//, "", word)
    return word
}

# The position after the text that ends with delimiter d, from i on (a
# backslash escapes the character after it).
function skip_delimited(s, i, d,    n, c) {
    n = length(s)
    while (i <= n) {
        c = substr(s, i, 1)
        if (c == "\\") { i += 2; continue }
        if (c == d) return i + 1
        i++
    }
    return i
}

# The position after the end of the line that i is in.
function skip_line(s, i,    n) {
    n = length(s)
    while (i <= n && substr(s, i, 1) != "\n") i++
    return i + 1
}

# Whether a sed script has a `q` or `Q` command (not a q in an address,
# in an s or y command's parts, in a's, i's or c's text, in a label or
# in a file's name).
function sed_quits(s,    i, n, c, d) {
    n = length(s)
    i = 1
    while (i <= n) {
        c = substr(s, i, 1)
        if (c ~ /[ \t\n;{}!]/) { i++; continue }
        if (c == "#") { i = skip_line(s, i); continue }
        # Addresses: a line, $, first~step, addr,addr, addr,+N.
        if (c ~ /[0-9$,~+]/) { i++; continue }
        if (c == "/") { i = skip_delimited(s, i + 1, "/"); while (substr(s, i, 1) ~ /^[IM]$/) i++; continue }
        if (c == "\\") { d = substr(s, i + 1, 1); i = skip_delimited(s, i + 2, d); while (substr(s, i, 1) ~ /^[IM]$/) i++; continue }
        if (c == "q" || c == "Q") return 1
        if (c == "s" || c == "y") {
            d = substr(s, i + 1, 1)
            i = skip_delimited(s, i + 2, d)
            i = skip_delimited(s, i, d)
            if (c == "s") {
                while (i <= n && substr(s, i, 1) ~ /^[gpiImMe0-9]$/) i++
                if (substr(s, i, 1) == "w") i = skip_line(s, i)
            }
            continue
        }
        # a, i, c: text to the end of the line, and the next while a line
        # ends with a backslash.
        if (c ~ /^[aic]$/) {
            while (1) {
                i = skip_line(s, i)
                if (i - 2 < 1 || substr(s, i - 2, 1) != "\\") break
            }
            continue
        }
        # File names to the end of the line; labels to a ; or the line's end.
        if (c ~ /^[rRwWe]$/) { i = skip_line(s, i); continue }
        if (c ~ /^[btT:]$/) { i++; while (i <= n && substr(s, i, 1) !~ /^[;\n]$/) i++; continue }
        i++
    }
    return 0
}

# Whether an awk program can end before its input does: an `exit` or a
# `nextfile` outside its END blocks, its strings, its regular
# expressions and its comments.
function awk_exits(p,    code, i, n, c, prev, depth, j, out) {
    code = ""; prev = ""; n = length(p); i = 1
    while (i <= n) {
        c = substr(p, i, 1)
        if (c == "\\" && substr(p, i + 1, 1) == "\n") { i += 2; continue }
        if (c == "\"") {
            for (i++; i <= n && substr(p, i, 1) != "\""; i++) if (substr(p, i, 1) == "\\") i++
            i++; code = code " "; prev = "x"; continue
        }
        # A / where an operand is due begins a regular expression;
        # after an operand it divides.
        if (c == "/" && prev !~ /^[A-Za-z0-9_)\]x]$/) {
            for (i++; i <= n && substr(p, i, 1) != "/"; i++) {
                if (substr(p, i, 1) == "\\") i++
                else if (substr(p, i, 1) == "[") {
                    i++
                    if (substr(p, i, 1) == "^") i++
                    if (substr(p, i, 1) == "]") i++
                    while (i <= n && substr(p, i, 1) != "]") i++
                }
            }
            i++; code = code " "; prev = "x"; continue
        }
        if (c == "#") { while (i <= n && substr(p, i, 1) != "\n") i++; continue }
        code = code c
        if (!is_space(c) && c != "\n") prev = c
        i++
    }
    out = ""
    while (match(code, /END[ \t\n]*\{/)) {
        if (RSTART > 1 && substr(code, RSTART - 1, 1) ~ /^[A-Za-z0-9_]$/) {
            out = out substr(code, 1, RSTART + 2)
            code = substr(code, RSTART + 3)
            continue
        }
        out = out substr(code, 1, RSTART - 1)
        j = RSTART + RLENGTH
        depth = 1
        while (j <= length(code) && depth > 0) {
            c = substr(code, j, 1)
            if (c == "{") depth++
            else if (c == "}") depth--
            j++
        }
        code = substr(code, j)
    }
    out = out code
    return out ~ /(^|[^A-Za-z0-9_])(exit|nextfile)([^A-Za-z0-9_]|$)/
}

# Why the command W[1..n] can stop before its input ends, or "".
function stops_early(W, n,    cmd, k, w, flags, program, scripts, has_e, t) {
    cmd = command_name(W[1])
    if (cmd == "head") return "`head` ends after what it prints"
    if (cmd == "read") return "`read` takes one line"
    if (cmd == "mapfile" || cmd == "readarray") {
        for (k = 2; k <= n; k++) {
            w = bare(W[k])
            if (w ~ /^-[A-Za-z]*n$/) { if (bare(W[k + 1]) !~ /^0+$/) return "`" cmd " -n` takes so many lines"; k++; continue }
            if (w ~ /^-[A-Za-z]*n[0-9]+$/) { t = w; sub(/^-[A-Za-z]*n/, "", t); if (t !~ /^0+$/) return "`" cmd " -n` takes so many lines"; continue }
            if (w ~ /^-[A-Za-z]*[dOsuCc]$/) k++
        }
        return ""
    }
    if (cmd ~ /^(grep|egrep|fgrep)$/) {
        for (k = 2; k <= n; k++) {
            w = bare(W[k])
            if (w == "--") break
            if (w ~ /^--(quiet|silent)$/) return "`grep --quiet` ends at its first match"
            if (w ~ /^--max-count/) return "`grep --max-count` ends at its last counted match"
            if (w ~ /^--files-with(out)?-match(es)?$/) return "`grep -l` ends at its first match"
            if (w ~ /^-[A-Za-z]/) {
                flags = w
                sub(/[0-9].*$/, "", flags)
                if (flags ~ /q/) return "`grep -q` ends at its first match"
                if (flags ~ /m/) return "`grep -m` ends at its last counted match"
                if (flags ~ /[lL]/) return "`grep -l` ends at its first match"
                # -e PATTERN, -f FILE, -A N ...: the next word is theirs.
                if (flags ~ /[efABC]$/ && w == flags) k++
            }
        }
        # (A grep that sees its output go to /dev/null may end at its
        # first match as with -q: GNU grep 3.11 reads a pipe on all the
        # same, others do not.)
        for (k = 2; k <= n; k++) {
            w = bare(W[k])
            if (w ~ /^(1?>|&>|>&)\/dev\/null$/ || (w ~ /^(1?>|&>|>&)$/ && bare(W[k + 1]) == "/dev/null")) return "`grep` with its output to /dev/null may end at its first match"
        }
        return ""
    }
    if (cmd == "sed") {
        scripts = ""
        has_e = 0
        for (k = 2; k <= n; k++) {
            w = bare(W[k])
            if (w ~ /^-[A-Za-z]*e$/ || w == "--expression") { has_e = 1; scripts = scripts "\n" unquoted(W[++k]); continue }
            if (w ~ /^--expression=/) { has_e = 1; t = unquoted(W[k]); sub(/^--expression=/, "", t); scripts = scripts "\n" t; continue }
            if (w ~ /^-[A-Za-z]*f$/ || w == "--file") { has_e = 1; k++; continue }
            if (w ~ /^-/) continue
            if (!has_e && scripts == "") scripts = unquoted(W[k])
        }
        if (sed_quits(scripts)) return "`sed` with `q` ends there"
        return ""
    }
    if (cmd ~ /^(awk|gawk|mawk|nawk)$/) {
        program = ""
        for (k = 2; k <= n; k++) {
            w = bare(W[k])
            if (w ~ /^-f/ || w == "--file") return ""
            if (w ~ /^-[Fv]$/) { k++; continue }
            if (w ~ /^-/) continue
            program = unquoted(W[k])
            break
        }
        if (awk_exits(program)) return "`awk` with `exit` ends there"
        return ""
    }
    if (cmd == "od") { for (k = 2; k <= n; k++) if (bare(W[k]) ~ /^-[A-Za-z]*N/) return "`od -N` reads so many bytes"; return "" }
    if (cmd == "xxd") { for (k = 2; k <= n; k++) if (bare(W[k]) ~ /^-l/) return "`xxd -l` reads so many bytes"; return "" }
    if (cmd == "hexdump") { for (k = 2; k <= n; k++) if (bare(W[k]) ~ /^-[A-Za-z]*n/) return "`hexdump -n` reads so many bytes"; return "" }
    if (cmd == "dd") { for (k = 2; k <= n; k++) if (bare(W[k]) ~ /^count=/) return "`dd count=` reads so many blocks"; return "" }
    if (cmd == "cmp") { for (k = 2; k <= n; k++) if (bare(W[k]) ~ /^(-[A-Za-z]*n|--bytes)/) return "`cmp -n` reads so many bytes"; return "" }
    return ""
}

# The letters of command cmd's options that take the next word as their
# argument.
function argument_letters(cmd) {
    if (cmd ~ /^(head|tail)$/) return "nc"
    if (cmd ~ /^(grep|egrep|fgrep)$/) return "efABCmdD"
    if (cmd == "sed") return "efl"
    if (cmd ~ /^(awk|gawk|mawk|nawk)$/) return "Fvf"
    if (cmd == "sort") return "ktoST"
    if (cmd == "cut") return "dfcb"
    if (cmd == "uniq") return "fsw"
    if (cmd ~ /^(fold|fmt|base64)$/) return "w"
    if (cmd == "od") return "AjNStw"
    if (cmd == "cmp") return "inI"
    if (cmd == "xxd") return "cglnos"
    return ""
}

# Whether a read, mapfile, tr or tee is given its input: a redirection
# of it, or (read, mapfile) -u FD.
function own_input(W, n,    cmd, k) {
    cmd = command_name(W[1])
    for (k = 2; k <= n; k++) {
        if (W[k] ~ /^[0-9]*</) return 1
        if (cmd ~ /^(read|mapfile|readarray)$/ && bare(W[k]) ~ /^-[A-Za-z]*u/) return 1
    }
    return 0
}

function is_stdin(w) { return w == "-" || w ~ /^\/(dev\/stdin|dev\/fd\/0|proc\/self\/fd\/0)$/ }

# Whether the command W[1..n], first in its pipeline, names what it
# reads: a file among its words, or a redirection of its input. (`-`,
# /dev/stdin and /dev/fd/0 are its input, not a file.)
function names_its_input(W, n,    cmd, k, j, w, c, operands, own, letters) {
    cmd = command_name(W[1])
    if (cmd ~ /^(read|mapfile|readarray|tr|tee)$/) return own_input(W, n)
    letters = argument_letters(cmd)
    operands = 0
    # The words that are the command's own before its files: grep's
    # pattern, sed's script, awk's program (none with -e or -f), jq's
    # filter, one of cmp's two.
    own = (cmd ~ /^(grep|egrep|fgrep|sed|awk|gawk|mawk|nawk|jq|cmp)$/) ? 1 : 0
    for (k = 2; k <= n; k++) {
        w = bare(W[k])
        if (W[k] ~ /^[0-9]*</) return 1
        if (W[k] ~ /^([0-9]*>|&>)/) { if (W[k] ~ /^([0-9]*>+&?|&>+)$/) k++; continue }
        if (w == "--") {
            for (k++; k <= n; k++) {
                if (W[k] ~ /^<\(/) operands++
                else if (W[k] ~ /^[0-9]*</) return 1
                else if (W[k] ~ /^([0-9]*>|&>)/) { if (W[k] ~ /^([0-9]*>+&?|&>+)$/) k++ }
                else if (!is_stdin(bare(W[k]))) operands++
            }
            break
        }
        if (is_stdin(w)) continue
        if (cmd ~ /^(grep|egrep|fgrep)$/ && (w ~ /^-[A-Za-z]*[rR]/ || w == "--recursive")) return 1
        if (w ~ /^--/) {
            if (w ~ /^--(regexp|file|expression)(=|$)/ && cmd != "cmp") own = 0
            if (w !~ /=/ && w ~ /^--(regexp|file|expression|lines|bytes|max-count|field-separator|key|delimiter|fields|ignore-initial)$/) k++
            continue
        }
        if (w ~ /^-./) {
            for (j = 2; j <= length(w); j++) {
                c = substr(w, j, 1)
                if (index(letters, c) == 0) continue
                if ((cmd ~ /^(grep|egrep|fgrep|sed)$/ && c ~ /^[ef]$/) || (cmd ~ /awk$/ && c == "f")) own = 0
                if (j == length(w)) k++
                break
            }
            continue
        }
        operands++
    }
    return operands > own
}

# Whether the command W[1..n], first in its pipeline, reads its input to
# the end: so that a reader before it in the same group or function that
# stopped early left nothing to a writer's SIGPIPE.
function reads_to_end(W, n,    cmd) {
    cmd = command_name(W[1])
    if (cmd == HELPER) return 1
    if (has_lead("while") || has_lead("until")) return cmd == "read" && !own_input(W, n)
    if (cmd ~ /^(mapfile|readarray|tr|tee)$/) return stops_early(W, n) == "" && !own_input(W, n)
    if (cmd ~ /^(cat|sort|wc|tail|uniq|cut|paste|nl|rev|tac|fold|fmt|base64|sha1sum|sha256sum|sha512sum|md5sum|cksum|b2sum|gzip|gunzip|zcat|xz|bzip2|jq|column|expand|unexpand|iconv|strings|grep|egrep|fgrep|sed|awk|gawk|mawk|nawk|od|xxd|hexdump|dd)$/)
        return stops_early(W, n) == "" && !names_its_input(W, n)
    return 0
}

# The writer of a pipeline that never ends, or "": a pipe read to its end
# after it waits for ever.
function endless(W, n,    cmd, k, w, counted) {
    cmd = command_name(W[1])
    if (cmd == "yes") return "yes"
    if (cmd == "tail") {
        for (k = 2; k <= n; k++) {
            w = bare(W[k])
            if (w ~ /^--follow/ || w ~ /^-[A-Za-z]*[fF]/) return "tail -f"
            if (w ~ /^-[nc]$/) k++
        }
        return ""
    }
    counted = 0
    for (k = 2; k <= n; k++) {
        w = bare(W[k])
        if (cmd == "dd" && w ~ /^count=/) counted = 1
        if (cmd ~ /^(cat|od|xxd|hexdump|base64|dd)$/ && w ~ /^(if=|<)?\/dev\/(zero|u?random)$/) return cmd " /dev/" substr(w, index(w, "/dev/") + 5)
    }
    return ""
}

# A command that fails the check: fail, die, `echo FAIL ...`, `exit 1`.
function failing_command(W, n,    cmd, k, all) {
    cmd = command_name(W[1])
    if (cmd ~ /^(fail|die|failure|bad|abort)$/) return 1
    if (cmd == "exit") return n >= 2 && bare(W[2]) ~ /^[1-9][0-9]*$/
    if (cmd ~ /^(echo|printf)$/) {
        all = ""
        for (k = 2; k <= n; k++) all = all " " W[k]
        return all ~ /FAIL/
    }
    return 0
}

# Whether the command W[1..n] is grep (run by to_end or not): its status
# says whether it found a line.
function asks_grep(W, n,    k) {
    k = (command_name(W[1]) == HELPER) ? 2 : 1
    return k <= n && command_name(W[k]) ~ /^(grep|egrep|fgrep)$/
}

function report_negatives(L,    k) {
    for (k = 1; k <= negatives[L]; k++) report(negative_line[L, k], negative_text[L, k], NEGATIVE)
    negatives[L] = 0
}

# The questions where a line found means failure (`P && fail`, `if P;
# then fail`, `! P || fail`): asked of a pipe, they take its writer's
# failure (a missing file, a program's error) for "not found" and pass.
# Called for every stage; `op` is what ended it.
function negative(W, n, L, line, text, op, piped,    failing) {
    failing = (n > 0) && failing_command(W, n)
    if (negative_after[L] != "" && n > 0) {
        if (failing) report(negative_after_line[L], negative_after[L], NEGATIVE)
        negative_after[L] = ""
    }
    if (has_lead("then")) {
        cond_if[L] = 0
        if (n > 0) { if (failing) report_negatives(L); negatives[L] = 0 }
        else negative_then[L] = 1
    } else if (negative_then[L] && n > 0) {
        if (failing) report_negatives(L)
        negative_then[L] = 0
        negatives[L] = 0
    }
    if (has_lead("if") || has_lead("elif")) { cond_if[L] = 1; negatives[L] = 0; negative_then[L] = 0 }
    if (n > 0 && op != "|" && pipefail && piped && pipe_stages[L] >= 2 && asks_grep(W, n)) {
        if (cond_if[L]) {
            if (!pipe_bang[L]) { negatives[L]++; negative_line[L, negatives[L]] = line; negative_text[L, negatives[L]] = text }
        } else if ((op == "&&" && !pipe_bang[L]) || (op == "||" && pipe_bang[L])) {
            negative_after[L] = text; negative_after_line[L] = line
        }
    }
}

# The readers that stop early in a function's body, or first in a group
# that a pipe feeds (`writer | { read -r first; ...; }`, `writer | (
# ... )`), are said when the body or the group ends, and not when a later
# command of it reads the rest (`{ read -r header; sort; }`).
function open_scope(L, d) { scope[L, d] = 1; scope_count[L, d] = 0; scope_read[L, d] = 0 }
function innermost_scope(L,    d) {
    for (d = braces[L]; d >= 0; d--) if ((L, d) in scope) return d
    return -1
}
function defer(L, d, line, text, why,    k) {
    k = ++scope_count[L, d]
    scope_line[L, d, k] = line; scope_text[L, d, k] = text; scope_why[L, d, k] = why
}
function close_scope(L, d,    k) {
    if (!((L, d) in scope)) return
    if (!scope_read[L, d]) for (k = 1; k <= scope_count[L, d]; k++) report(scope_line[L, d, k], scope_text[L, d, k], scope_why[L, d, k])
    delete scope[L, d]
}

# A function's body begins. An exported function (export -f) that only
# another bash runs (`xargs ... bash -c 'name ...'`) has that bash's
# options: no pipefail unless SHELLOPTS is exported.
function open_function(L,    name) {
    function_open[L] = braces[L]
    function_pending[L] = 0
    name = function_name[L]
    function_name_open[L] = name
    function_pipefail[L] = -1
    if (!collecting && (name in exported) && !(name in runs_here) && !shellopts_exported) {
        function_pipefail[L] = pipefail
        pipefail = 0
    }
    open_scope(L, braces[L])
}
function close_function(L) {
    if (function_pipefail[L] >= 0) pipefail = function_pipefail[L]
    function_pipefail[L] = -1
    function_open[L] = 0
    function_name_open[L] = ""
}

# export -f NAME..., declare -fx NAME...: functions another bash gets;
# export SHELLOPTS: the options it gets.
function note_exports(cmd, W, n,    k, w, f, x, name) {
    f = 0
    x = (cmd == "export")
    for (k = 2; k <= n; k++) {
        w = bare(W[k])
        if (w ~ /^-/) { if (w ~ /f/) f = 1; if (w ~ /x/) x = 1; continue }
        name = w
        sub(/=.*/, "", name)
        if (!x) continue
        if (f) exported[name] = 1
        else if (name == "SHELLOPTS") shellopts_exported = 1
    }
}

# One stage of a pipeline, complete: `text` began at `line`; `piped` says
# that a pipe feeds it; `op` is what ended it.
function examine(text, line, piped, L, op,    W, n, cmd, why, k, d, first_of_group, fn) {
    n = words_of(text, W)
    first_of_group = piped && (lead_braces > 0 || subshell_first[L])
    subshell_first[L] = 0
    for (k = 0; k < lead_braces; k++) {
        braces[L]++
        if (function_pending[L]) open_function(L)
        else if (k == 0 && piped) open_scope(L, braces[L])
    }
    if (n > 0) {
        cmd = command_name(W[1])
        if (!piped) { pipe_stages[L] = 0; pipe_bang[L] = has_lead("!"); pipe_endless[L] = "" }
        pipe_stages[L]++
        if (pipe_endless[L] == "") pipe_endless[L] = endless(W, n)
        if (collecting) call_from[cmd, enclosing_function(L)] = 1
    }
    negative(W, n, L, line, text, op, piped)
    if (loop[L] > 0 && loop_cond[L] && has_lead("do")) loop_cond[L] = 0
    if (n == 0) return
    if (cmd == "}") {
        close_scope(L, braces[L])
        if (function_open[L] == braces[L]) close_function(L)
        if (braces[L] > 0) braces[L]--
        return
    }

    # case ... esac: its patterns' `|` and `)` are not pipes and the ends
    # of subshells.
    if (cmd == "case") { cased[L]++; in_pattern[L] = 1; return }
    if (cmd == "esac") { if (cased[L] > 0) cased[L]--; in_pattern[L] = 0; return }

    # Where pipefail goes on and off.
    if (cmd == "set") {
        for (k = 2; k < n; k++) {
            if (W[k] ~ /^-[A-Za-z]*o$/ && bare(W[k + 1]) == "pipefail") pipefail = 1
            if (W[k] ~ /^\+[A-Za-z]*o$/ && bare(W[k + 1]) == "pipefail") pipefail = 0
        }
        return
    }
    if (cmd == "shopt") {
        d = ""
        for (k = 2; k <= n; k++) {
            if (W[k] ~ /^-[a-z]+$/) { if (W[k] ~ /o/ && W[k] ~ /s/) d = 1; else if (W[k] ~ /o/ && W[k] ~ /u/) d = 0; continue }
            if (d != "" && bare(W[k]) == "pipefail") pipefail = d
        }
        return
    }
    if (cmd ~ /^(export|declare|typeset)$/) { note_exports(cmd, W, n); return }

    # A loop that reads a pipe: left by break, return or exit? Ended by
    # its condition before the pipe ends? A `for` loop that reads a line
    # a round?
    if (loop[L] > 0) {
        if (has_lead("while") || has_lead("until") || cmd ~ /^(for|select)$/) loop[L]++
        else if (cmd == "done") {
            if (--loop[L] == 0 && loop_why[L] != "") report(loop_line[L], loop_text[L], loop_why[L])
        } else if ((cmd == "break" && loop[L] == 1) || cmd == "return" || cmd == "exit") {
            loop_why[L] = "a loop that reads a pipe is left by `" cmd "` before the pipe ends, and the pipe's writer dies of SIGPIPE when it has more to write: give the loop a file to read, or read the rest before leaving"
        } else if (loop_kind[L] == "for" && loop[L] == 1 && cmd == "read" && !own_input(W, n)) {
            loop_why[L] = "a `for` loop that a pipe feeds takes a line a round with `read` and leaves the rest, and the pipe's writer dies of SIGPIPE when it has more to write: give the loop a file to read, or read the rest after it"
        }
        if (loop_cond[L]) {
            if (has_lead("do")) loop_cond[L] = 0
            else if (op == "&&") loop_why[L] = LOOP_CONDITION
        }
    } else if (piped && pipefail && (has_lead("while") || has_lead("until"))) {
        loop[L] = 1; loop_line[L] = line; loop_text[L] = text; loop_why[L] = ""; loop_kind[L] = "while"; loop_cond[L] = 1
        if (op == "&&") loop_why[L] = LOOP_CONDITION
    } else if (piped && pipefail && cmd ~ /^(for|select)$/) {
        loop[L] = 1; loop_line[L] = line; loop_text[L] = text; loop_why[L] = ""; loop_kind[L] = "for"; loop_cond[L] = 0
    }

    if (mode == "readers") {
        if (piped && !collecting) printf "%s\t%s:%d\n", cmd, display, line + offset
        return
    }

    if (cmd == HELPER) {
        used = line
        if (!piped && (d = innermost_scope(L)) >= 0) scope_read[L, d] = 1
        if (!piped && !in_function(L)) report(line, text, "`" HELPER "` outside a function with no pipe before it reads the script's own input to its end")
        if (piped && pipe_endless[L] != "") report(line, text, "`" HELPER "` reads its pipe to the end, and `" pipe_endless[L] "` never ends: this waits for ever (`set +o pipefail` ... `set -o pipefail` around the pipeline says that its reader is meant to end the writer)")
        fn = exported_function(L)
        if (fn != "" && !(HELPER in exported)) report(line, text, "`" HELPER "` does not exist where this runs: `" fn "` is exported (`export -f`) for another bash, which has only the functions exported with it: `export -f " fn " " HELPER "`")
        return
    }
    if (!pipefail) return
    d = innermost_scope(L)
    if (!piped && d >= 0 && reads_to_end(W, n)) scope_read[L, d] = 1
    if (cmd == "read" && (has_lead("while") || has_lead("until"))) return
    why = stops_early(W, n)
    if (why == "" && piped && cmd ~ /^(true|:|false|echo|printf|sleep)$/) why = "`" cmd "` reads nothing"
    if (why == "") return
    if (piped) {
        why = why ", and the pipe's writer dies of SIGPIPE when it has more to write: `| " HELPER " " cmd " ...`"
        if (first_of_group && d >= 0) defer(L, d, line, text, why)
        else report(line, text, why)
    } else if (cmd ~ /awk$/ && text ~ /["'][ \t\n]*BEGIN/) {
        # (awk 'BEGIN { ... }' reads nothing.)
    } else if (cmd == "read" && !in_function(L)) {
        # (A read of the script's own input, a line of it.)
    } else if (cmd !~ /^(od|xxd|hexdump|dd)$/ && !names_its_input(W, n)) {
        why = why ", and it reads what its function is given, a pipe as likely as not: `" HELPER " " cmd " ...`"
        if (d >= 0) defer(L, d, line, text, why)
        else report(line, text, why)
    }
}

# The end of a stage at the innermost code level; op is what ended it.
function boundary(op,    L, text) {
    L = ncode
    text = buf[L]
    if (in_pattern[L] && op == "|") {
        # (a|b) of a case: no pipe.
        buf[L] = ""; lastc[L] = ""; after[L] = 0
        return
    }
    if (text ~ NONBLANK) {
        examine(text, start[L], after[L], L, op)
    } else if (op == "\n") {
        return
    }
    buf[L] = ""
    lastc[L] = ""
    after[L] = (op == "|")
}

# A `)` in code that closes no subshell: the end of a case's pattern.
function pattern_end(    L, W, n) {
    L = ncode
    n = words_of(buf[L], W)
    if (n > 0 && command_name(W[1]) == "case") cased[L]++
    buf[L] = ""; lastc[L] = ""; after[L] = 0
    in_pattern[L] = 0
}

# A here-document's delimiter at position i of the line (after `<<`),
# noted for the lines to come; returns the position after it.
function here_document(line, i,    n, strip, word, c, quote) {
    n = length(line)
    strip = 0
    if (substr(line, i, 1) == "-") { strip = 1; i++ }
    while (i <= n && is_space(substr(line, i, 1))) i++
    word = ""
    while (i <= n) {
        c = substr(line, i, 1)
        if (c == "'" || c == "\"") {
            quote = c
            i++
            while (i <= n && substr(line, i, 1) != quote) { word = word substr(line, i, 1); i++ }
            i++
            continue
        }
        if (c == "\\") { word = word substr(line, i + 1, 1); i += 2; continue }
        if (c ~ /[ \t;|&()<>]/) break
        word = word c
        i++
    }
    if (word != "") { here_word[++nhere] = word; here_strip[nhere] = strip }
    return i
}

# One line of a here-document.
function here_line(line,    t) {
    t = line
    if (here_strip[here_now]) sub(/^\t+/, "", t)
    if (t == here_word[here_now]) {
        if (nested_file != "") {
            close(nested_file)
            if (nested_is_script) {
                nq++
                queue[nq] = nested_file; queue_display[nq] = display; queue_offset[nq] = nested_offset; queue_inherit[nq] = 0
            }
            nested_file = ""
        }
        if (++here_now > nhere) { in_here = 0; nhere = 0 }
        here_first = 1
        return
    }
    if (collecting) return
    # A script written by a here-document (its first line a shell's `#!`,
    # or pipefail set in it) is a script of its own, read after this one.
    if (here_first) {
        here_first = 0
        nested_file = tmp "/nested." (++nnested)
        nested_offset = line_number + offset - 1
        nested_is_script = (line ~ /^#![^ ]*(sh$|sh |env +(ba|da|k|z)?sh)/)
        printf "" > nested_file
    }
    if (line ~ /^[ \t]*set[ \t]+[-+][A-Za-z]*o[ \t]+pipefail/) nested_is_script = 1
    print line > nested_file
}

# One line of a script.
function scan_line(line,    n, i, c, d, ctx, t, continued, piped_subshell) {
    if (in_here) { here_line(line); return }
    t = line
    sub(/^[ \t]+/, "", t)
    if (t == CANON) defined = 1
    else if (t ~ ("^(function[ \t]+)?" HELPER "[ \t]*\\(\\)")) other_definition = line_number
    # #!/usr/bin/env -S bash -eo pipefail
    if (line_number == 1 && line ~ /^#!/ && line ~ /[ \t]-[A-Za-z]*o[ \t]+pipefail([ \t]|$)/) pipefail = 1

    n = length(line)
    i = 1
    continued = 0
    while (i <= n) {
        c = substr(line, i, 1)
        d = substr(line, i + 1, 1)
        ctx = (sp > 0) ? stack[sp] : "T"

        if (ctx == "S") {
            append(c, 0)
            if (c == "'") pop()
            i++
            continue
        }
        if (c == "\\") {
            if (i == n) { continued = 1; i++; continue }
            append(c d, 0)
            i += 2
            continue
        }
        if (ctx == "A") {
            append(c, 0)
            if (c == "'") pop()
            i++
            continue
        }
        # What opens the same thing in every context left.
        if (c == "$" && d == "(") {
            if (substr(line, i + 2, 1) == "(") { append("$((", 0); push("M"); i += 3; continue }
            append("$(", 0)
            push_code("P")
            i += 2
            continue
        }
        if (c == "$" && d == "{") { append("${", 0); push("V"); i += 2; continue }
        if (c == "`") {
            if (ctx == "K") { pop_code(); append(c, 0) } else { append(c, 0); push_code("K") }
            i++
            continue
        }
        if (c == "\"") {
            append(c, 0)
            if (ctx == "D") pop(); else push("D")
            i++
            continue
        }
        if (ctx == "D") { append(c, 0); i++; continue }
        if (c == "'") {
            append(c, 0)
            push((i > 1 && substr(line, i - 1, 1) == "$") ? "A" : "S")
            i++
            continue
        }
        if (ctx == "V") {
            append(c, 0)
            if (c == "}") pop()
            i++
            continue
        }
        if (ctx == "M") {
            if (c == "(") depth_m[sp]++
            else if (c == ")") {
                if (depth_m[sp] > 0) depth_m[sp]--
                else { append(d == ")" ? "))" : ")", 0); pop(); i += (d == ")") ? 2 : 1; continue }
            }
            append(c, 0)
            i++
            continue
        }
        if (ctx == "C") {
            if (c == "]" && d == "]") { append("]]", 0); pop(); i += 2; continue }
            append(c, 0)
            i++
            continue
        }
        if (ctx == "R") {
            if (c == "#" && (i == 1 || is_space(substr(line, i - 1, 1)))) break
            append(c, 0)
            if (c == ")") pop()
            i++
            continue
        }

        # Code: T (the script itself), P (parentheses), K (backquotes).
        if (c == "#" && (i == 1 || substr(line, i - 1, 1) ~ /[ \t;|&(]/)) break
        if (c == "(") {
            if (lastc[ncode] == "<" || lastc[ncode] == ">") { append(c, 0); push_code("P"); i++; continue }
            if (lastc[ncode] == "=") { append(c, 0); push("R"); i++; continue }
            if (d == ")") {
                # name(): a function's definition; its body is a command of its own.
                t = buf[ncode]
                gsub(SEP, " ", t)
                sub(/[ \t]+$/, "", t)
                sub(/^.*[ \t]/, "", t)
                function_name[ncode] = t
                append_around("()")
                buf[ncode] = ""; lastc[ncode] = ""; after[ncode] = 0
                function_pending[ncode] = 1
                i += 2
                continue
            }
            if (d == "(" && at_command_start()) { append("((", 0); push("M"); i += 2; continue }
            if (in_pattern[ncode]) { append(c, 0); i++; continue }
            # A subshell that a pipe feeds: its first command reads the pipe.
            piped_subshell = after[ncode] && at_command_start()
            append(c, 0)
            push_code("P")
            if (piped_subshell) { after[ncode] = 1; subshell_first[ncode] = 1; open_scope(ncode, 0) }
            i++
            continue
        }
        if (c == ")") {
            t = buf[ncode]
            gsub(SEP, " ", t)
            if (cased[ncode] > 0 || ctx == "T" || t ~ /^ *case /) {
                if (t ~ /^ *esac *$/) {
                    # $(case ... esac)
                    boundary(";")
                } else {
                    pattern_end()
                    append_around(c)
                    i++
                    continue
                }
            }
            if (ctx == "T") { i++; continue }
            pop_code()
            append(c, 0)
            i++
            continue
        }
        if (c == "|") {
            if (d == "|") { boundary("||"); append_around("||"); i += 2; continue }
            boundary("|")
            append_around("|")
            i += (d == "&") ? 2 : 1
            continue
        }
        if (c == "&") {
            if (lastc[ncode] == ">" || lastc[ncode] == "<") { append(c, 0); i++; continue }
            if (d == ">") { append("&>", 0); i += 2; continue }
            boundary((d == "&") ? "&&" : "&")
            append_around("&")
            i += (d == "&") ? 2 : 1
            continue
        }
        if (c == ";") {
            boundary(";")
            append_around(";")
            i++
            if (d == ";" || d == "&") {
                # ;; ;& ;;& : a case's next pattern follows.
                while (substr(line, i, 1) ~ /[;&]/) i++
                if (cased[ncode] > 0) in_pattern[ncode] = 1
            }
            continue
        }
        if (c == "<" && d == "<") {
            if (substr(line, i + 2, 1) == "<") { append("<<<", 0); i += 3; continue }
            append("<<", 0)
            i = here_document(line, i + 2)
            continue
        }
        if (c == "[" && d == "[" && at_command_start() && (i + 2 > n || is_space(substr(line, i + 2, 1)))) {
            append("[[", 0)
            push("C")
            i += 2
            continue
        }
        append(c, 1)
        i++
    }
    ctx = (sp > 0) ? stack[sp] : "T"
    if (!continued) {
        if (ctx == "T" || ctx == "P" || ctx == "K") boundary("\n")
        else append("\n", 0)
    }
    if (nhere > 0 && !in_here) { in_here = 1; here_now = 1; here_first = 1 }
}

# One reading of a file.
function read_file(file, shown_as, line_offset, inherits,    line, status) {
    display = shown_as
    offset = line_offset
    sp = 0
    ncode = 1
    line_number = 1
    clear_level(1)
    split("", scope)
    nhere = 0; in_here = 0; nested_file = ""
    pipefail = inherits
    used = 0; defined = 0; other_definition = 0
    line_number = 0
    while ((status = (getline line < file)) > 0) {
        line_number++
        scan_line(line)
    }
    close(file)
    if (collecting) { if (status >= 0) boundary("\n"); return }
    if (status < 0) { printf "%s: cannot be read\n    (no such file)\n", shown_as; findings++; return }
    # A script that ends inside a here-document or a quotation was not
    # read as the shell reads it: that is said, not passed over.
    if (in_here) {
        findings++
        printf "%s:%d: this check finds no end of the here-document `%s`, so it has not read the script's rest\n    (if the script is right, the check reads it wrongly: tools/check_script_pipes.sh)\n", display, line_number + offset, here_word[here_now]
    } else if (sp > 0) {
        findings++
        printf "%s:%d: this check is inside %s at the script's end, so it has not read the script as the shell does\n    (if the script is right, the check reads it wrongly: tools/check_script_pipes.sh)\n", display, line_number + offset, stack[sp] == "S" || stack[sp] == "D" || stack[sp] == "A" ? "a quotation" : "parentheses or braces"
    }
    boundary("\n")
    if (mode == "readers") return
    if (other_definition && !defined) {
        findings++
        printf "%s:%d: `%s` is defined in other words than this check knows\n    %s\n", display, other_definition + offset, HELPER, CANON
    } else if (used && !defined) {
        findings++
        printf "%s:%d: `%s` is used and not defined in this script (every script has its own)\n    %s\n", display, used + offset, HELPER, CANON
    }
}

# A file is read twice: the first time for the functions it exports and
# where each is called from (an exported function that the script itself
# also calls runs with the script's options as well), the second for
# its findings.
function scan_file(file, shown_as, line_offset, inherits,    key, part) {
    split("", exported); split("", call_from); split("", runs_here)
    shellopts_exported = 0
    collecting = 1
    read_file(file, shown_as, line_offset, inherits)
    for (key in call_from) {
        split(key, part, SUBSEP)
        if ((part[1] in exported) && (part[2] == "" || !(part[2] in exported))) runs_here[part[1]] = 1
    }
    collecting = 0
    read_file(file, shown_as, line_offset, inherits)
}

BEGIN {
    SEP = "\001"
    NONBLANK = "[^ \t\n\001]"
    HELPER = "to_end"
    CANON = "to_end() { local status=0; \"$@\" || status=$?; cat > /dev/null; return \"$status\"; }"
    NEGATIVE = "a line found means failure here, and the pipeline takes its writer's failure (a missing file, a program's error) for \"not found\": write what is asked to a file in a command of its own, where `set -e` sees the writer fail (`writer > \"$work/out\"`), and ask the file"
    LOOP_CONDITION = "a loop that reads a pipe ends when the rest of its condition (after `&&`) fails, before the pipe ends, and the pipe's writer dies of SIGPIPE when it has more to write: give the loop a file to read, or read the rest after it"
    findings = 0
    collecting = 0
    nq = 0
    while ((getline entry) > 0) {
        split(entry, part, "\t")
        nq++
        queue[nq] = part[1]; queue_display[nq] = part[1]; queue_offset[nq] = 0; queue_inherit[nq] = part[2] + 0
    }
    for (q = 1; q <= nq; q++) scan_file(queue[q], queue_display[q], queue_offset[q], queue_inherit[q])
    if (mode != "readers") print findings > (tmp "/count")
}
AWK

scan() {
    awk -v tmp="$work" -v mode="$1" -f "$work/scan.awk"
}

# The scripts of the checkout, a line each.
scripts() {
    local file first
    if git -C "$repo_root" rev-parse --git-dir > /dev/null 2>&1; then
        git -C "$repo_root" ls-files -co --exclude-standard
    else
        (cd "$repo_root" && find . -name .git -prune -o -name mlx-out -prune -o -type f -print | sed 's|^\./||')
    fi | while IFS= read -r file; do
        case "$file" in
            projects/webkit/upstream/*) continue ;;
            *.sh) echo "$file"; continue ;;
            *.mlx|*.md|*.xml|*.c|*.h|*.cpp|*.json|*.png|*.py|*.txt|*.svg|*.html|*.expected) continue ;;
        esac
        [[ -f $repo_root/$file && ! -L $repo_root/$file ]] || continue
        first=
        IFS= read -r first < "$repo_root/$file" 2> /dev/null || true
        case "$first" in
            '#!'*sh|'#!'*'sh '*) echo "$file" ;;
        esac
    done
}

# The list the scanner takes, from the list of scripts $1: each script,
# and whether it starts under pipefail (a script that sets pipefail
# sources it: the name after `source` or `.`, without its directories).
entries() {
    local list=$1 sourced file
    sourced=$(xargs -r grep -l -- 'pipefail' < "$list" | xargs -r grep -h -E '^[[:space:]]*(source|\.)[[:space:]]' | sed -n 's|.*[ /"]\([A-Za-z0-9_.-]*\.sh\)"\{0,1\}[[:space:]]*$|\1|p' | sort -u || true)
    while IFS= read -r file; do
        if grep -qxF -- "${file##*/}" <<< "$sourced"; then printf '%s\t1\n' "$file"; else printf '%s\t0\n' "$file"; fi
    done < "$list"
}

# ---- this check's own cases ----
# Each case: `== N` (how many findings the script must have), then the
# script, each of its lines after a margin of `| `. It gets pipefail and
# to_end's definition before it; after `== N bare` it is taken as it is.
definition=$(sed -n '/^to_end() /p' "${BASH_SOURCE[0]}")
self_test() {
    local dir=$work/cases index=0 line got wrong=0 status
    local -a expected=()
    mkdir -p "$dir"
    : > "$dir/list"
    while IFS= read -r line; do
        if [[ $line == '== '* ]]; then
            index=$((index + 1))
            line=${line#== }
            expected[index]=${line%% *}
            if [[ $line == *' bare' ]]; then : > "$dir/$index.sh"; else printf 'set -euo pipefail\n%s\n' "$definition" > "$dir/$index.sh"; fi
            printf '%s\t0\n' "$dir/$index.sh" >> "$dir/list"
        else
            printf '%s\n' "${line#| }" >> "$dir/$index.sh"
        fi
    done <<'CASES'
== 1
| output | grep -q "the line" || fail "no line"
== 0
| output | to_end grep -q "the line" || fail "no line"
== 2
| output | grep -aq bad && fail "bad"
== 1
| if ! output | grep -Fxq -- "$line"; then fail; fi
== 1
| output | grep --quiet x
== 1
| output | grep -m 1 x
== 1
| output | grep -m1 x
== 1
| output | grep -l x
== 2
| output | grep x > /dev/null || fail; output | grep -a x 2>&1 >/dev/null
== 0
| output | grep x 2> /dev/null | tail -n 1
== 0
| output | grep -c x
== 0
| output | grep -a -e -q -- x
== 0
| output | grep -A 3 "q" | tail -n 2
== 1
| first=$(output | head -n 1)
== 0
| first=$(output | to_end head -n 1)
== 1
| echo "the first: $(output | sort | head -3)"
== 2
| mode=$(output | grep -a x | head -1 | grep -ao "[0-9]*" | head -1)
== 0
| mode=$(output | grep -a x | to_end head -1 | grep -ao "[0-9]*" | to_end head -1)
== 1
| output | /usr/bin/head -c 16 > "$work/start"
== 1
| output | sed -n "/x/{p;q}"
== 1
| output | sed 3q
== 0
| output | sed -n 's/^q \(.*\)/\1/p; 1p'
== 1
| output | awk '/x/ { print; exit }'
== 0
| output | awk '{ n++ } END { exit n == 0 }'
== 1
| output | { read -r first; echo "$first"; }
== 1
| output | od -An -N 4
== 1
| LC_ALL=C timeout 5 writer 2>&1 | LC_ALL=C grep -q x
== 1
| writer |
|     grep -q x
== 1
| writer \
|     | grep -q x
== 1
| a && b | grep -q x || c
== 1
| writer |& grep -q x
== 2
| diff <(a | head -n 4) <(b | head -n 4)
== 1
| x=`a | head -1`
== 0
| output | tail -n 3; output | wc -l; output | sort -u | sed -n 1p
== 0
| grep -q x "$file" || fail; head -n 1 "$file"; grep -q x <<< "$text"; head -c 4 < "$file"
== 0
| a || head -n 1 "$file"
== 0
| (( flags | 4 )) && n=$(( n | head ))
== 0
| [[ $x =~ ^(tail|head)$ ]] && echo "a | head -1"
== 0
| echo 'a | grep -q b' # and | head -1
== 0
| case "$x" in tail|head) echo ;; a|grep) echo ;; esac
== 1
| case "$x" in
|     tail|head) output | head -1 ;;
|     (a|b) echo ;;
| esac
== 1
| x=$(case "$y" in a|head) echo 1 ;; esac) ; output | head -2
== 0
| list=(a "b | head" c)   # | head
| empty=()
| x=${text//|/ }; y=${x#* | head }
== 0
| cat > "$work/note" <<EOF
| output | grep -q x
| EOF
| python3 - <<'PY'
| print("a | head")
| PY
== 1
| cat <<EOF | grep -q x
| text
| EOF
== 1
| output | while read -r line; do [[ $line == x ]] && break; done
== 0
| output | while read -r line; do for w in $line; do break; done; echo "$line"; done
== 1
| output | while read -r line; do if [[ $line == x ]]; then exit 0; fi; done
== 0
| while read -r line; do [[ $line == x ]] && break; done < "$file"
== 1
| first() { head -n 1; }
| x=$(output | first)
== 0
| first() { to_end head -n 1; }
| x=$(output | first)
== 1
| has() {
|     grep -q -- "$1"
| }
== 0
| has() { grep -q -- "$1" "$log"; }
| seen() { output > "$log"; grep -aq -- "$1" "$log"; }
| ratio=$(awk "BEGIN { print $a / $b; exit }")
== 0 bare
| #!/bin/sh
| set -eu
| x=$(output | head -n 1)
== 0
| set +o pipefail
| yes | head -n 2 > "$work/two"
| set -o pipefail
== 1
| set +o pipefail
| yes | head -n 2 > "$work/two"
| set -o pipefail
| output | head -n 2
== 1 bare
| set -euo pipefail
| output | to_end grep -q x
== 1 bare
| set -euo pipefail
| to_end() { "$@"; cat > /dev/null; }
| output | to_end grep -q x
== 1
| to_end grep -q x "$file"
== 1 bare
| cat > "$work/tool" <<'TOOL'
| #!/usr/bin/env bash
| set -euo pipefail
| writer | grep -q x
| TOOL
== 0 bare
| cat > "$work/tool" <<'TOOL'
| #!/bin/sh
| writer | grep -q x
| TOOL
== 1 bare
| cat > "$work/part" <<PART
| set -eo pipefail
| "\$tool" names | grep -q x || exit 1
| PART
== 0 bare
| cat > "$work/part" <<PART
| set -e
| "\$tool" names | grep -q x || exit 1
| PART
== 1
| n=$(( 1 << 3 )); (( n << 2 )) && echo "$(( n<<1 ))" # no here-document
| output | head -1
== 1 bare
| set -o pipefail
| cat <<EOF
| never ended
== 1 bare
| set -o pipefail
| echo "never ended
== 1
| output | to_end grep -aq bad && fail "bad"
== 1
| if output | to_end grep -q bad; then fail "bad"; fi
== 1
| if output | to_end grep -q bad
| then
|     fail "bad"
| fi
== 1
| ! output | to_end grep -q bad || fail "bad"
== 1
| if [[ -n $x ]] && output | to_end grep -q bad; then echo "FAIL bad"; exit 1; fi
== 0
| output | to_end grep -aq good || fail "no good"
| if ! output | to_end grep -q good; then fail "no good"; fi
| if output | to_end grep -q good; then echo ok; else fail "no good"; fi
| while ! output | to_end grep -aq good || ! output | to_end grep -aq other; do sleep 1; done
| output | to_end grep -q feature && extra=1
== 0
| output > "$work/now"
| grep -aq bad "$work/now" && fail "bad"
| if grep -q bad "$work/now"; then fail "bad"; fi
== 1
| yes | to_end head -n 1
== 1
| tail -f "$log" | to_end grep -q first
== 1
| tail -n 0 -F "$log" | grep -a x | to_end grep -q y
== 0
| tail -n 5 "$log" | to_end grep -q x
| set +o pipefail
| yes | head -n 1
| set -o pipefail
== 0
| one() {
|     if ! printf 'error: x\n' | grep -q 'error:'; then echo "$1 compiled=yes"; else echo "$1 compiled=no"; fi
| }
| export -f one
| printf '%s\n' a b | xargs -I{} bash -c 'one "$@"' _ {}
== 1
| one() {
|     if ! printf 'error: x\n' | to_end grep -q 'error:'; then echo "$1 compiled=yes"; else echo "$1 compiled=no"; fi
| }
| export -f one
| printf '%s\n' a b | xargs -I{} bash -c 'one "$@"' _ {}
== 0
| one() { printf 'error: x\n' | to_end grep -q 'error:'; }
| export -f one to_end
| printf '%s\n' a | xargs -I{} bash -c 'one "$@"' _ {}
== 1
| one() { printf 'error: x\n' | grep -q 'error:'; }
| export -f one
| one a
| printf '%s\n' a | xargs -I{} bash -c 'one "$@"' _ {}
== 1
| one() { printf 'error: x\n' | grep -q 'error:'; }
| export -f one
| export SHELLOPTS
| printf '%s\n' a | xargs -I{} bash -c 'one "$@"' _ {}
== 1
| output | sed '/x/q1'
== 1
| output | sed -n '/x/{p;q5}'
== 1
| output | awk 'END { print n } /x/ { n++; exit }'
== 1
| output | timeout -s KILL 5 grep -q x
== 1
| output | timeout -k 2 5 grep -q x
== 1
| output | nice -n 5 grep -q x
== 1
| output | env -u FOO grep -q x
== 1
| x=$(output | ( read -r first; echo "$first" ))
== 1
| output | { mapfile -n 1 -t a; echo "${a[0]}"; }
== 1
| first() { IFS= read -r line; printf '%s\n' "$line"; }
| x=$(output | first)
== 1
| first() { head -n 1 -; }
| x=$(output | first)
== 1
| has() { grep -q -- "$1" /dev/stdin; }
| output | has x
== 1
| ( set +o pipefail; yes | head -n 1 > /dev/null )
| x=$(output | head -n 1)
== 1
| output | while read -r line && [[ $line != END ]]; do echo "$line"; done
== 1
| output | for i in 1 2; do read -r line; echo "$line"; done
== 1
| output | cmp -n 4 - "$file"
== 1
| output | true
== 1 bare
| #!/usr/bin/env -S bash -eo pipefail
| output | head -n 1
== 1 bare
| #!/bin/bash
| shopt -so pipefail
| output | head -n 1
== 1 bare
| #!/bin/bash
| set -o "pipefail"
| output | head -n 1
== 0
| output | awk '/error/ { print "exit status: " $2 }'
| output | awk '{ printf "%s exit\n", $1 }'
| output | awk -v want=exit '$1 == want { n++ } END { print n }'
| output | awk '{ n++ } END { print n; exit }'
| output | awk '$2 / 2 > 1 { print }'
== 1
| output | awk '
|     /x/ { print }
|     /y/ { exit }
| '
== 0
| output | sed 's/ q / quit /g'
| output | sed 's;a;q;'
| output | sed -e 's/x/y/' -e 'y/abc/qrs/' | wc -l
| output | sed -n '/start/,/end/p'
== 0
| output | { read -r header; sort; }
| output | { IFS= read -r first; cat > "$rest"; }
| output | ( read -r header; while read -r line; do echo "$line"; done )
| parse() { read -r header; while read -r line; do echo "$line"; done; }
| output | parse
| skip() { head -n 1 > /dev/null; to_end grep -c x; }
| output | skip
== 1
| output | { echo "header"; }
== 0
| output | while read -r line; do
|     [[ -n $line ]] && echo "$line"
| done
| while ! grep -q -- "$1" <(output); do sleep 1; done
== 1
| output | while read -r line
| do
|     [[ $line == x ]] && break
| done
== 0
| if output | to_end grep -q good
| then
|     echo ok
| else
|     fail "no good"
| fi
== 1
| if a; then
|     :
| elif output | to_end grep -q bad; then
|     fail "bad"
| fi
CASES
    # A script without pipefail that one with pipefail sources.
    printf 'output | grep -q x\n' > "$dir/part.sh"
    printf 'set -euo pipefail\nsource "$(dirname "$0")/part.sh"\n' > "$dir/whole.sh"
    printf '%s\n' "$dir/part.sh" "$dir/whole.sh" > "$dir/sourced"
    entries "$dir/sourced" >> "$dir/list"
    expected[index + 1]=1
    expected[index + 2]=0
    mv "$dir/part.sh" "$dir/$((index + 1)).sh"
    cp "$dir/whole.sh" "$dir/$((index + 2)).sh"
    sed -i "s|$dir/part.sh|$dir/$((index + 1)).sh|; s|$dir/whole.sh|$dir/$((index + 2)).sh|" "$dir/list"
    index=$((index + 2))

    scan check < "$dir/list" > "$dir/findings"
    for (( line = 1; line <= index; line++ )); do
        got=$(grep -c "^$dir/$line.sh:" "$dir/findings" || true)
        if [[ $got != "${expected[line]}" ]]; then
            wrong=$((wrong + 1))
            echo "FAIL case $line: $got findings, not ${expected[line]}, in:" >&2
            sed 's/^/     /' "$dir/$line.sh" >&2
            grep -A 1 "^$dir/$line.sh:" "$dir/findings" | sed 's/^/     > /' >&2 || true
        fi
    done
    [[ $wrong -eq 0 ]] || { echo "FAIL $wrong of this check's $index cases" >&2; return 1; }
    echo "ok   this check's own cases: $index scripts, each with the findings it must have"

    # to_end itself, on a writer with more to write than a pipe holds (so
    # that the reader's early end is certain to meet a write). First the
    # ground this check stands on: without to_end the pipeline gives 141.
    # (With SIGPIPE as a terminal has it: where it is ignored from the
    # start, as in GitHub's runner, the writer fails with 1 instead.)
    big() { echo "the first line"; head -c 1048576 /dev/zero | tr '\0' 'x' | fold -w 64; echo "the last line"; }
    status=0
    env --default-signal=PIPE bash -c "set -o pipefail; $(declare -f big); big | grep -q 'the first line'" || status=$?
    [[ $status -eq 141 ]] || { echo "FAIL a writer of 1 MiB cut off by grep -q gives $status here, not 141: what this check guards against is not what happens" >&2; return 1; }
    status=0; big | to_end grep -q 'the first line' || status=$?
    [[ $status -eq 0 ]] || { echo "FAIL to_end grep -q: a line that is there gives $status" >&2; return 1; }
    status=0; big | to_end grep -q 'no such line' || status=$?
    [[ $status -eq 1 ]] || { echo "FAIL to_end grep -q: a line that is not there gives $status, not 1" >&2; return 1; }
    status=0; { big; exit 3; } | to_end grep -q 'the first line' || status=$?
    [[ $status -eq 3 ]] || { echo "FAIL to_end grep -q: a writer that fails with 3 gives $status" >&2; return 1; }
    status=0; cat "$work/no such file" 2> /dev/null | to_end grep -q 'the first line' || status=$?
    [[ $status -ne 0 ]] || { echo "FAIL to_end grep -q: a writer whose file is missing gives 0" >&2; return 1; }
    status=0; got=$(big | to_end head -n 1) || status=$?
    [[ $status -eq 0 && $got == "the first line" ]] || { echo "FAIL to_end head -n 1 gives $status and \"$got\"" >&2; return 1; }
    status=0; got=$(big | to_end awk '{ print; exit }') || status=$?
    [[ $status -eq 0 && $got == "the first line" ]] || { echo "FAIL to_end awk with exit gives $status and \"$got\"" >&2; return 1; }
    echo "ok   to_end on a writer of 1 MiB: grep -q finds a line that is there (0) and not one that is not (1), a failing writer's status stays (3), a missing file fails, head -n 1 and awk with exit give the first line and 0; without it the same pipeline gives 141"
}

mode=check
name=
case "${1:-}" in
    --self-test) mode=self-test; shift ;;
    --readers) mode=readers; shift ;;
    --readers=*) mode=readers; name=${1#--readers=}; shift ;;
    -*) echo "usage: tools/check_script_pipes.sh [--self-test | --readers[=NAME]] [FILE...]" >&2; exit 2 ;;
esac

if [[ $mode != readers ]]; then
    self_test
    if [[ $mode == self-test ]]; then echo PASS; exit 0; fi
fi
if [[ $# -gt 0 ]]; then
    printf '%s\n' "$@" > "$work/list"
else
    cd "$repo_root"
    scripts > "$work/list"
fi
entries "$work/list" > "$work/entries"
if [[ $mode == readers ]]; then
    if [[ -n $name ]]; then
        scan readers < "$work/entries" | awk -F'\t' -v name="$name" '$1 == name { print $2 }'
    else
        scan readers < "$work/entries" | cut -f1 | sort | uniq -c | sort -rn
    fi
    exit 0
fi
scan check < "$work/entries" > "$work/findings"
count=$(cat "$work/count")
if [[ $count -ne 0 ]]; then
    cat "$work/findings"
    echo "FAIL $count findings in $(grep -v '^    ' "$work/findings" | cut -d: -f1 | sort -u | wc -l) of $(wc -l < "$work/list") scripts: a pipe's answer that depends on its writer (the head of tools/check_script_pipes.sh says what to write instead)" >&2
    exit 1
fi
echo "ok   $(wc -l < "$work/list") scripts: no reader that stops early leaves its pipe's writer to SIGPIPE, no question whose found means failure is asked of a pipe"
echo PASS
