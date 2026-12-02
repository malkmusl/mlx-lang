#!/usr/bin/env bash
# Checks that no shell script of this repository asks a pipe a question
# whose answer depends on how many bytes the writer had left.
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
# the pipeline's status is the reader's answer or the writer's own
# failure (a missing file, a program that ends with an error: the
# pipeline fails as before), never an accident of sizes. Not `|| true`
# behind the pipeline: that takes the writer's own failure away too.
#
# What this check reports:
#
#   - a pipe's reader that can stop early and is not run by `to_end`,
#     where pipefail is on (`set +o pipefail` ... `set -o pipefail`
#     around a pipeline whose writer never ends, `yes | head`, is the way
#     to say that the reader is meant to end the writer);
#   - `head`, `grep -q` and the like with no file to read and no
#     redirection, first in their pipeline: they read what their function
#     is given, which is a pipe's reader by another name;
#   - a loop that reads a pipe and is left by `break`, `return` or `exit`;
#   - a script that uses `to_end` and does not define it in the words
#     above, or runs it outside a function with nothing piped into it (it
#     would read the script's own input to its end).
#
# What it cannot see: a reader it does not know to stop early (a program
# of ours, `python3 -c` with a `break`; --readers lists every reader there
# is), a reader named by a variable, and a pipeline in a string that
# another shell runs (`bash -c '...'`), which has pipefail only if the
# string sets it.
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

function report(line, text, why) {
    findings++
    printf "%s:%d: %s\n    %s\n", display, line + offset, why, shown(text)
}

# A word without its quotes.
function bare(word) {
    gsub(/["']/, "", word)
    return word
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
    cased[L] = 0; in_pattern[L] = 0; loop[L] = 0
    braces[L] = 0; function_pending[L] = 0; function_open[L] = 0
}
function push_code(type) {
    push(type)
    clear_level(++ncode)
}
function pop_code() {
    boundary(")")
    if (ncode > 1) ncode--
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

# The words of a stage into W (1..n) without the words before its
# command; returns n. Sets `lead` to the first of those words and
# `lead_braces` to how many of them are `{`.
function words_of(text, W,    raw, n, m, k, w) {
    sub("^(" SEP "|\n)+", "", text)
    m = split(text, raw, "(" SEP "|\n)+")
    n = 0
    lead = ""
    lead_braces = 0
    for (k = 1; k <= m; k++) {
        w = raw[k]
        if (w == "") continue
        if (n == 0) {
            if (w ~ /^(if|then|else|elif|do|while|until|time|!|\{|function)$/) {
                if (lead == "") lead = w
                if (w == "{") lead_braces++
                if (w == "function") { k++; function_pending[ncode] = 1 }
                continue
            }
            # NAME=value before the command, and commands that run another.
            if (w ~ /^[A-Za-z_][A-Za-z_0-9]*=/) continue
            if (w ~ /^(command|exec|env|sudo|nice|nohup|builtin)$/) continue
            if (w == "timeout" || w == "stdbuf") {
                while (k < m && raw[k + 1] ~ /^-/) k++
                if (w == "timeout") k++
                continue
            }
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

# Why the command W[1..n] can stop before its input ends, or "".
function stops_early(W, n,    cmd, k, w, flags, program, scripts, has_e) {
    cmd = command_name(W[1])
    if (cmd == "head") return "`head` ends after what it prints"
    if (cmd == "read") return "`read` takes one line"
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
            if (w ~ /^-[A-Za-z]*e$/ || w == "--expression") { has_e = 1; scripts = scripts "\n" bare(W[++k]); continue }
            if (w ~ /^-[A-Za-z]*f$/ || w == "--file") { has_e = 1; k++; continue }
            if (w ~ /^-/) continue
            if (!has_e && scripts == "") scripts = w
        }
        if (scripts ~ /(^|[;{}[:space:]0-9$\/])[qQ]([;}[:space:]]|$)/) return "`sed` with `q` ends there"
        return ""
    }
    if (cmd ~ /^(awk|gawk|mawk|nawk)$/) {
        program = ""
        for (k = 2; k <= n; k++) {
            w = bare(W[k])
            if (w ~ /^-[Fvf]$/) { k++; continue }
            if (w ~ /^-/) continue
            program = W[k]
            break
        }
        # (An `exit` in END ends nothing early.)
        sub(/(^|[^A-Za-z0-9_])END([^A-Za-z0-9_]|$).*/, "", program)
        if (program ~ /(^|[^A-Za-z0-9_])exit([^A-Za-z0-9_]|$)/) return "`awk` with `exit` ends there"
        return ""
    }
    if (cmd == "od") { for (k = 2; k <= n; k++) if (bare(W[k]) ~ /^-[A-Za-z]*N/) return "`od -N` reads so many bytes"; return "" }
    if (cmd == "xxd") { for (k = 2; k <= n; k++) if (bare(W[k]) ~ /^-l/) return "`xxd -l` reads so many bytes"; return "" }
    if (cmd == "hexdump") { for (k = 2; k <= n; k++) if (bare(W[k]) ~ /^-[A-Za-z]*n/) return "`hexdump -n` reads so many bytes"; return "" }
    if (cmd == "dd") { for (k = 2; k <= n; k++) if (bare(W[k]) ~ /^count=/) return "`dd count=` reads so many blocks"; return "" }
    return ""
}

# Whether the command W[1..n], first in its pipeline, names what it
# reads: a file among its words, or a redirection of its input.
function names_its_input(W, n,    cmd, k, w, operands, own) {
    cmd = command_name(W[1])
    operands = 0
    # The words that are the command's own before its files: grep's
    # pattern, sed's script, awk's program (none with -e or -f).
    own = (cmd == "head") ? 0 : 1
    for (k = 2; k <= n; k++) {
        w = bare(W[k])
        if (W[k] ~ /^[0-9]*</) return 1
        if (W[k] ~ /^[0-9]*>/) { if (W[k] ~ /^[0-9]*>+&?$/) k++; continue }
        if (w == "--") { operands += n - k; break }
        if (cmd == "head") {
            if (w ~ /^-[nc]$/ || w == "--lines" || w == "--bytes") { k++; continue }
        } else if (cmd ~ /awk$/) {
            if (w ~ /^-f$/) { own = 0; k++; continue }
            if (w ~ /^-[Fv]$/) { k++; continue }
        } else {
            if (w ~ /^-[A-Za-z]*[ef]$/ || w == "--regexp" || w == "--file" || w == "--expression") { own = 0; k++; continue }
            if (cmd != "sed" && w ~ /^-[A-Za-z]*[ABCm]$/) { k++; continue }
            if (cmd != "sed" && (w ~ /^-[A-Za-z]*[rR]/ || w == "--recursive")) return 1
        }
        if (w ~ /^-./) continue
        operands++
    }
    return operands > own
}

# One stage of a pipeline, complete: `text` began at `line`; `piped` says
# that a pipe feeds it.
function examine(text, line, piped, L,    W, n, cmd, why, k) {
    n = words_of(text, W)
    for (k = 0; k < lead_braces; k++) {
        braces[L]++
        if (function_pending[L]) { function_open[L] = braces[L]; function_pending[L] = 0 }
    }
    if (n == 0) return
    cmd = command_name(W[1])
    if (cmd == "}") {
        if (function_open[L] == braces[L]) function_open[L] = 0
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
            if (W[k] ~ /^-[A-Za-z]*o$/ && W[k + 1] == "pipefail") pipefail = 1
            if (W[k] ~ /^\+[A-Za-z]*o$/ && W[k + 1] == "pipefail") pipefail = 0
        }
        return
    }

    # A loop that reads a pipe: left by break, return or exit?
    if (loop[L] > 0) {
        if (lead ~ /^(while|until)$/ || cmd ~ /^(for|select)$/) loop[L]++
        else if (cmd == "done") {
            if (--loop[L] == 0 && loop_left[L] != "") report(loop_line[L], loop_text[L], "a loop that reads a pipe is left by `" loop_left[L] "` before the pipe ends, and the pipe's writer dies of SIGPIPE when it has more to write: give the loop a file to read, or read the rest before leaving")
        } else if ((cmd == "break" && loop[L] == 1) || cmd == "return" || cmd == "exit") loop_left[L] = cmd
    } else if (piped && pipefail && lead ~ /^(while|until)$/) {
        loop[L] = 1; loop_line[L] = line; loop_text[L] = text; loop_left[L] = ""
    }

    if (mode == "readers") {
        if (piped) printf "%s\t%s:%d\n", cmd, display, line + offset
        return
    }

    if (cmd == HELPER) {
        used = line
        if (!piped && !in_function(L)) report(line, text, "`" HELPER "` outside a function with no pipe before it reads the script's own input to its end")
        return
    }
    if (!pipefail) return
    if (cmd == "read" && (!piped || lead ~ /^(while|until)$/)) return
    why = stops_early(W, n)
    if (why == "") return
    if (piped) {
        report(line, text, why ", and the pipe's writer dies of SIGPIPE when it has more to write: `| " HELPER " " cmd " ...`")
    } else if (cmd ~ /awk$/ && text ~ /["'][ \t\n]*BEGIN/) {
        # (awk 'BEGIN { ... }' reads nothing.)
    } else if (cmd !~ /^(od|xxd|hexdump|dd)$/ && !names_its_input(W, n)) {
        report(line, text, why ", and it reads what its function is given, a pipe as likely as not: `" HELPER " " cmd " ...`")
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
        examine(text, start[L], after[L], L)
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
function scan_line(line,    n, i, c, d, ctx, t, continued) {
    if (in_here) { here_line(line); return }
    t = line
    sub(/^[ \t]+/, "", t)
    if (t == CANON) defined = 1
    else if (t ~ ("^(function[ \t]+)?" HELPER "[ \t]*\\(\\)")) other_definition = line_number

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
                append_around("()")
                buf[ncode] = ""; lastc[ncode] = ""; after[ncode] = 0
                function_pending[ncode] = 1
                i += 2
                continue
            }
            if (d == "(" && at_command_start()) { append("((", 0); push("M"); i += 2; continue }
            if (in_pattern[ncode]) { append(c, 0); i++; continue }
            append(c, 0)
            push_code("P")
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
            boundary("&")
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

function scan_file(file, shown_as, line_offset, inherits,    line, status) {
    display = shown_as
    offset = line_offset
    sp = 0
    ncode = 1
    line_number = 1
    clear_level(1)
    nhere = 0; in_here = 0; nested_file = ""
    pipefail = inherits
    used = 0; defined = 0; other_definition = 0
    line_number = 0
    while ((status = (getline line < file)) > 0) {
        line_number++
        scan_line(line)
    }
    close(file)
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

BEGIN {
    SEP = "\001"
    NONBLANK = "[^ \t\n\001]"
    HELPER = "to_end"
    CANON = "to_end() { local status=0; \"$@\" || status=$?; cat > /dev/null; return \"$status\"; }"
    findings = 0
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
== 1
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
    big() { echo "the first line"; head -c 1048576 /dev/zero | tr '\0' 'x' | fold -w 64; echo "the last line"; }
    status=0
    bash -c "set -o pipefail; $(declare -f big); big | grep -q 'the first line'" || status=$?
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
    echo "FAIL $count findings in $(grep -v '^    ' "$work/findings" | cut -d: -f1 | sort -u | wc -l) of $(wc -l < "$work/list") scripts: a reader that stops early leaves its pipe's writer to SIGPIPE (the head of tools/check_script_pipes.sh says what to write instead)" >&2
    exit 1
fi
echo "ok   $(wc -l < "$work/list") scripts: no reader that stops early leaves its pipe's writer to SIGPIPE"
echo PASS
