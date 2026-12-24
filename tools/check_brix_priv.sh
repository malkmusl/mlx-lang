#!/usr/bin/env bash
# priv (projects/brix/priv): one command as root for who may, asked of the
# service privd over a native listener node, no set-uid program anywhere.
# A small image (flux, a few coreutils, impulse with the serial shell and
# privd) boots in QEMU; `as USER:GROUP flux` at the serial console gives a
# shell as that user, and there:
#
# - brix, in the group admin of the image's own rules, gets a root shell
#   and a command's exit status with the right password; a wrong one is
#   asked again; -n never asks; bert, in no rule, is refused; anna may run
#   only the program her rule names; a damaged line permits nothing;
# - the command's input and output go through pipes, its environment is
#   new, Ctrl-C ends it (130), Ctrl-Z stops it and fg goes on with it, and
#   priv ended by force takes it along;
# - a far end that is not the system's user's is told nothing;
# - /system/programs/privtest (projects/brix/tools/privtest) does on
#   terminals of its own what a window does: the five minutes a password
#   holds on one terminal, a changed size, the window's end;
# - a user in no rule (65534) can neither end the service or its place, nor
#   take out the rules or the logs' directory, nor read what is typed;
# - the kernel's log names each use and refusal, and the password is
#   nowhere on the serial line.
#
#   tools/check_brix_priv.sh [compiler]
set -euo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
for needed in qemu-system-x86_64 python3; do
    if ! command -v "$needed" > /dev/null; then
        echo "skip: no $needed"
        exit 0
    fi
done
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

brix=--target=x86_64-brixos
mkdir -p "$work/bin"
"$compiler" --quiet --target=x86_64-freestanding projects/brix/kernel/main.mlx -o "$work/kernel"
"$compiler" --quiet projects/brix/image/main.mlx -o "$work/brix-image"
"$compiler" --quiet $brix projects/shell/main.mlx -o "$work/bin/flux"
"$compiler" --quiet $brix projects/init/brixos.mlx -o "$work/bin/impulse"
"$compiler" --quiet $brix projects/brix/priv/main.mlx -o "$work/bin/priv"
"$compiler" --quiet $brix projects/brix/priv/service.mlx -o "$work/bin/privd"
"$compiler" --quiet $brix projects/brix/tools/privtest/main.mlx -o "$work/bin/privtest"
"$compiler" --quiet $brix projects/brix/tools/as/main.mlx -o "$work/bin/as"
for program in cat chmod printenv rm sleep wc whoami; do
    "$compiler" --quiet $brix "projects/coreutils/$program/main.mlx" -o "$work/bin/$program"
done

# The image's own rules and groups, two more accounts and their rules. The
# password of all three is this check's own.
settings=projects/brix/settings
hash='$6$privtest$UmHjeFwtMTeV0xrvsqX5duFE.20Zk8ejSfqs9uKupIMt/cLAZqAHXCaBItiLJs/ylMwsPYpgc/8haTA.AABfZ/'
printf 'Lauch-42.x\n' > "$work/word"
{ cat $settings/users; echo 'anna:x:1001:1001:anna:/users/anna:/system/programs/flux'; echo 'bert:x:1002:1002:bert:/users/bert:/system/programs/flux'; } > "$work/users"
{ cat $settings/groups; echo 'anna:x:1001:'; echo 'bert:x:1002:'; } > "$work/groups"
printf '%s\n' "root:!:0:0:99999:7:::" "brix:$hash:0:0:99999:7:::" "anna:$hash:0:0:99999:7:::" "bert:$hash:0:0:99999:7:::" > "$work/shadow"
{
    cat $settings/privileges
    echo 'user anna command /system/programs/whoami no-password'
    echo 'user anna as brix command /system/programs/printenv'
    echo 'user bert command whoami no-password'
} > "$work/privileges"
grep -q '^group admin$' "$work/privileges" || { echo "FAIL the image's rules have no group admin" >&2; exit 1; }
"$work/brix-image" "$work/kernel" "$work/brix.img" \
    settings/init/services/serial-shell.service=$settings/init/services/serial-shell.service \
    settings/init/services/priv.service=$settings/init/services/priv.service \
    "settings/users=$work/users" "settings/groups=$work/groups" "settings/shadow=$work/shadow" "settings/privileges=$work/privileges" \
    "share/privtest=$work/word" "$work/bin/"

exec python3 -I - "$work/brix.img" <<'PY'
import os, re, select, subprocess, sys, time

WORD = "Lauch-42.x"
PROMPT = r"\n\r[^\n\r]*[$#] \x1b\[K$"
ASKS = r"password of brix: "
qemu = subprocess.Popen(["qemu-system-x86_64", "-m", "256M", "-smp", "2", "-cpu", "max", "-display", "none", "-monitor", "none",
                         "-no-reboot", "-serial", "stdio", "-kernel", sys.argv[1]],
                        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
out = b""
at = 0
begun = time.time()

def plain(data):
    # (flux writes its line again for every key, from a return on.)
    text = re.sub(rb"\x1b\[[0-9;?]*[A-Za-z]", b"", data).replace(b"\r\n", b"\n")
    return re.sub(rb"[^\n]*\r", b"", text).decode("latin1")

def fail(what):
    qemu.kill()
    print("FAIL " + what, file=sys.stderr)
    print(plain(out)[-3000:], file=sys.stderr)
    sys.exit(1)

def pump(seconds):
    global out
    if select.select([qemu.stdout], [], [], seconds)[0]:
        data = os.read(qemu.stdout.fileno(), 65536)
        if not data:
            fail("QEMU ended")
        out += data

def until(pattern, what, seconds=30):
    global at
    wanted = re.compile(pattern.encode())
    end = time.time() + seconds
    while True:
        found = wanted.search(out, at)
        if found:
            said = plain(out[at:found.end()])
            at = found.end()
            return said
        if time.time() > end:
            fail(what + ": no " + pattern)
        pump(0.1)

def keys(text):
    qemu.stdin.write(text.encode("latin1"))
    qemu.stdin.flush()

def run(line, *answers):
    """Types the line, answers each question, and gives what it said."""
    keys(line + "\r")
    said = ""
    for answer in answers:
        said += until("password of [a-z]*: ", line)
        keys(answer)
    return said + until(PROMPT, line)

def check(what, said, *wanted):
    for pattern in wanted:
        if not re.search(pattern, said, re.M):
            print(said, file=sys.stderr)
            fail(what + ": not /" + pattern + "/")
    print("ok " + what)

right = WORD + "\r"
until(PROMPT, "the serial shell", 60)
check("a shell as brix", run("as 1000:1000 flux") + run("cd /temporary; whoami"), r"^brix$")
check("exit status with the right password", run("priv flux -c 'whoami; exit 7'; echo status $?", right), r"^root$", r"^status 7$")
check("a root shell", run("priv", right) + run("whoami") + run("exit 5") + run("echo status $?; whoami"), r"^root$", r"^status 5$", r"^brix$")
check("a wrong password is asked again", run("priv whoami", "falsch\r", right), r"^priv: wrong password$", r"^root$")
check("no password, no command", run("priv whoami; echo status $?", "\x04"), r"^priv: no password given$", r"^status 1$")
check("-n never asks", run("priv -n whoami; echo status $?"), r"^priv: refused: ", r"^status 1$")
said = run("priv -u brix printenv", right)
check("a new environment", run("SECRET=no LD_PRELOAD=no LANG=de_DE.UTF-8 PATH=/nowhere /system/programs/priv /system/programs/printenv", right),
      r"^PATH=/system/programs$", r"^HOME=/users/root$", r"^USER=root$", r"^SHELL=/system/programs/flux$", r"^LANG=de_DE.UTF-8$")
said = plain(out[out.rfind(b"password of brix"):])
names = sorted(set(re.findall(r"^([A-Z_]+)=", said, re.M)) - {"TERM"})
if names != ["HOME", "LANG", "PATH", "SHELL", "USER"]:
    fail("the environment has " + " ".join(names))
check("input and output through pipes", run("echo in put | priv cat | wc -c", right), r"^ *7$")
check("a program that is not there", run("priv nothing; echo status $?"), r"^status 127$")

keys("priv sleep 1000\r")
until(ASKS, "Ctrl-C")
keys(right)
time.sleep(1)
keys("\x03")
check("Ctrl-C ends a long command", until(PROMPT, "Ctrl-C", 5) + run("echo status $?"), r"^status 130$")

keys("priv flux -c 'sleep 2; echo went on'\r")
until(ASKS, "Ctrl-Z")
keys(right)
time.sleep(1)
keys("\x1a")
said = until(PROMPT, "Ctrl-Z", 5)
check("Ctrl-Z stops it, fg goes on", said + run("fg"), r"Stopped", r"^went on$")
run("priv whoami &")
time.sleep(0.5)
check("asked in front only", run("jobs"), r"Stopped")
check("and then", run("fg", right), r"^root$")

run("flux -c 'sleep 2; kill -9 $(cat pid)' &")
check("priv killed while it asks", run("flux -c 'echo $$ > pid; exec priv whoami'") + run("echo echoed"), r"password of brix: ", r"^echoed$")
run("flux -c 'sleep 3; kill -9 $(cat pid)' &")
said = run("flux -c 'echo $$ > pid; exec priv sleep 1000'", right)
check("priv killed takes the command along", said + run("privtest gone sleep"), r"signal 9", r"^gone: yes$")
run("exit")

run("as 1002:1002 flux")
check("who is in no rule is refused", run("priv whoami; echo status $?") + run("exit"), r"^priv: refused: ", r"^status 1$")
run("as 1001:1001 flux")
check("a rule's one command", run("priv whoami"), r"^root$")
check("and no other", run("priv cat /system/settings/shadow; echo status $?") + run("exit"), r"^priv: refused: ", r"^status 1$")

said = run("privtest")
check("a window's terminal", said, r"^the terminals are given back: yes$")
if re.search(r": NO$", said, re.M) or len(re.findall(r": yes$", said, re.M)) != 14:
    fail("privtest: " + said)
for line in re.findall(r"^(.*): yes$", said, re.M):
    print("ok   " + line)

# What any user might do to the service, the rules and the password.
said = run("as 65534:65534 privtest outsider")
if re.search(r": NO$", said, re.M) or len(re.findall(r": yes$", said, re.M)) != 9:
    fail("privtest outsider: " + said)
for line in re.findall(r"^(.*): yes$", said, re.M):
    print("ok   " + line)
check("and the service still serves", run("as 1001:1001 priv whoami"), r"^root$")

# Somebody else's listener where privd's was. (Only root can make room for
# one: /system/services is root's.)
check("nobody else may listen there", run("as 1000:1000 privtest fake"), r"^fake: no listener for this user$")
run("chmod 777 /system/services; rm /system/services/priv")
run("as 1000:1000 privtest fake &")
until("fake: listens", "a false service")
check("a false service is told nothing", run("as 1000:1000 priv whoami") + until("messages: [0-9]+", "a false service"),
      r"^priv: the far end of /system/services/priv is not the system's user", r"^fake: asked, messages: 0$")

run("cat /temporary/logs/priv.log")
said = "\n".join(re.findall(r"priv: .*", run("cat /devices/klog")))
check("the kernel's log", said,
      r"priv: brix \(1000\) runs /system/programs/flux as root: allowed \(password\)$",
      r"priv: brix \(1000\) .*: refused, wrong password",
      r"priv: bert \(1002\) .*whoami as root: refused",
      r"priv: anna \(1001\) runs /system/programs/whoami as root: allowed \(no password needed\)$",
      r"priv: anna \(1001\) runs /system/programs/cat as root: refused",
      r"priv: /system/settings/privileges, line [0-9]+")
if "shadow" in said.replace("/system/settings/privileges", "") or "whoami; exit" in said:
    fail("an argument is in the log")
print("ok   without arguments")
qemu.kill()
if b"Lauch" in out:
    fail("the password is on the serial line or in a log")
print("ok nothing of the password on the serial line")
print("check_brix_priv: all good, %.0f seconds in QEMU" % (time.time() - begun))
PY
