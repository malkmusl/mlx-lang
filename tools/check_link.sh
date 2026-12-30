#!/usr/bin/env bash
# The compiler's object files, archives and linker
# (compiler/selfhost/object/relocatable.mlx, archive.mlx, link.mlx):
#
#   - relocatable_check: an object written and read back keeps its
#     sections, symbols and relocations; an archive its members (GNU ar
#     lists it and finds the members' bytes unchanged);
#   - link_check: two objects an ordinary C compiler made (gcc -c -fPIE),
#     one through an archive mlx-ar made, link into a program on libc
#     that runs as gcc's own link of them does;
#   - link_check at the linker's edges (weak symbols, relocations,
#     sections of the kinds gcc writes), each program run;
#   - what mlx-ld leaves when it fails, the disk is full or an input
#     changes under it, and how little memory it takes;
#   - the program's own addresses are in its file, constants in a segment
#     only read, and what mlx-ld says of its parts.
#
#   tools/check_link.sh [compiler]
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d /tmp/mlx-link.XXXXXX)
trap 'rm -rf -- "$work"' EXIT
fail() { echo "FAIL $1" >&2; exit 1; }

"$compiler" --quiet compiler/selfhost/object/relocatable_check.mlx -o "$work/relocatable_check" || fail "relocatable_check does not build"
"$compiler" --quiet compiler/selfhost/object/link_check.mlx -o "$work/link_check" || fail "link_check does not build"
"$compiler" --quiet compiler/cc/ar.mlx -o "$work/mlx-ar" || fail "mlx-ar does not build"
"$compiler" --quiet compiler/ld/main.mlx -o "$work/mlx-ld" || fail "mlx-ld does not build"
echo "ok   relocatable_check, link_check, mlx-ar and mlx-ld build"

(cd "$work" && ./relocatable_check > roundtrip.out) || fail "relocatable_check exited $?: $(tail -3 "$work/roundtrip.out")"
grep -q "^sections 4 symbols 8 relocations 3$" "$work/roundtrip.out" || fail "the object read back differs: $(head -3 "$work/roundtrip.out")"
grep -q "^symbol puts bind 1 kind 0 section 18446744073709551615" "$work/roundtrip.out" || fail "the undefined symbol was lost"
grep -q "^reloc section 0 offset 1 kind 4 symbol 7 addend -4$" "$work/roundtrip.out" || fail "the call relocation was lost"
grep -q "^member a_very_long_member_name.o 1200 bytes object true$" "$work/roundtrip.out" || fail "the long member name was lost"
if command -v ar > /dev/null; then
    (cd "$work" && ar t t.a) | to_end grep -q "^a_very_long_member_name.o$" || fail "GNU ar does not list the archive's long name"
    (cd "$work" && ar p t.a first.o | cmp -s - t.o) || fail "GNU ar reads other bytes from the archive than were written"
fi
echo "ok   an object and an archive written are read back unchanged (GNU ar reads the archive too)"

if command -v gcc > /dev/null; then
    cat > "$work/hello.c" <<'EOF_C'
#include <stdio.h>
#include <string.h>
int counter = 5;
static int table[4] = { 1, 2, 3, 4 };
int helper(int x);
const char *greeting(void);
int (*pointer)(int) = helper;
int main(int argc, char **argv) {
    printf("%s: %d %d %d %d\n", greeting(), helper(counter), pointer(2), table[3], argc);
    printf("strlen %zu\n", strlen(greeting()));
    return 7;
}
EOF_C
    cat > "$work/helper.c" <<'EOF_C'
#include <stdio.h>
extern int counter;
static char buffer[64];
const char *greeting(void) { snprintf(buffer, sizeof buffer, "hello(%d)", counter); return buffer; }
int helper(int x) { counter += x; return counter * 10; }
EOF_C
    (cd "$work" && gcc -c -fPIE -O1 hello.c helper.c) || fail "gcc does not compile the test"
    (cd "$work" && ./mlx-ar rcs libhelper.a helper.o) || fail "mlx-ar does not make the archive"
    (cd "$work" && ./link_check prog hello.o libhelper.a) || fail "link_check does not link gcc's objects"
    (cd "$work" && gcc -o reference hello.o helper.o) || fail "gcc does not link the reference"
    status=0
    (cd "$work" && ./prog a b > prog.out 2>&1) || status=$?
    reference_status=0
    (cd "$work" && ./reference a b > reference.out 2>&1) || reference_status=$?
    [[ $status -eq 7 && $reference_status -eq 7 ]] || fail "the linked program exited $status (gcc's $reference_status)"
    cmp -s "$work/prog.out" "$work/reference.out" || fail "the linked program prints otherwise than gcc's: $(diff "$work/prog.out" "$work/reference.out" | to_end head -4)"
    echo "ok   two gcc -fPIE objects, one from an archive, link into a program that runs as gcc's link of them"

    # The edges of the linker, each with objects gcc (or its assembler)
    # made. linked NAME EXPECTED INPUT...: link_check links the inputs
    # into NAME, which prints EXPECTED and then its exit status.
    linked() {
        local name=$1 expected=$2
        shift 2
        (cd "$work" && ./link_check "$name" "$@" > "$name.link" 2>&1) || fail "$name: link_check does not link: $(head -3 "$work/$name.link")"
        local output status=0
        output=$(cd "$work" && timeout 20 "./$name" 2>&1) || status=$?
        [[ "$output $status" == "$expected" ]] || fail "$name: prints '$output' and exits $status, not '$expected'"
    }

    # refused NAME MESSAGE INPUT...: link_check refuses to link the
    # inputs, saying MESSAGE.
    refused() {
        local name=$1 message=$2
        shift 2
        if (cd "$work" && ./link_check "$name" "$@" > "$name.link" 2>&1); then fail "$name: link_check links what it should refuse ($message)"; fi
        grep -qF -- "$message" "$work/$name.link" || fail "$name: link_check refuses otherwise than with '$message': $(head -3 "$work/$name.link")"
    }

    # Undefined weak symbols: an import marked weak, bound to a library's
    # definition when one has it (getpid), 0 when none does, from code
    # (GOTPCREL, a call through PLT32, a lea) and from data.
    cat > "$work/weak.c" <<'EOF_C'
#include <stdio.h>
extern int getpid(void) __attribute__((weak));
extern int mlx_absent_function(void) __attribute__((weak));
extern int mlx_absent_data __attribute__((weak));
int (*table[2])(void) = { getpid, mlx_absent_function };
int main(void) {
    int (*volatile p)(void) = getpid;
    int (*volatile q)(void) = mlx_absent_function;
    int *volatile d = &mlx_absent_data;
    printf("%s %s %s %s %s\n", p ? "bound" : "null", q ? "bound" : "null", d ? "bound" : "null", table[0] ? "bound" : "null", table[1] ? "bound" : "null");
    if (mlx_absent_function) mlx_absent_function();
    return getpid() > 0 ? 3 : 4;
}
EOF_C
    cat > "$work/weaklea.s" <<'EOF_S'
        .weak mlx_absent_lea
        .text
        .globl main
        .type main, @function
main:   leaq mlx_absent_lea(%rip), %rax
        testq %rax, %rax
        setne %al
        movzbl %al, %eax
        ret
EOF_S
    (cd "$work" && gcc -c -fPIE -O2 weak.c && gcc -c weaklea.s) || fail "gcc does not compile the weak test"
    linked weak "bound null null bound null 3" weak.o
    linked weaklea " 0" weaklea.o
    echo "ok   undefined weak symbols: a library's definition when it has one, else 0 (code and data)"

    # A displacement beyond rel32's reach (2 GiB: a code or data area that
    # large) is refused, as GNU ld's "relocation truncated to fit", not
    # wrapped.
    cat > "$work/farcode.s" <<'EOF_S'
        .text
        .globl main
        .type main, @function
main:   leaq main+0x90000000(%rip), %rax
        xorl %eax, %eax
        ret
EOF_S
    cat > "$work/fardata.s" <<'EOF_S'
        .data
        .globl d
d:      .quad 7
        .text
        .globl main
        .type main, @function
main:   leaq d+0x90000000(%rip), %rax
        xorl %eax, %eax
        ret
EOF_S
    (cd "$work" && gcc -c farcode.s fardata.s) || fail "gcc does not assemble the far tests"
    refused farcode "out of reach (over 2 GiB) to main" farcode.o
    refused fardata "out of reach (over 2 GiB)" fardata.o
    echo "ok   a 32-bit displacement over 2 GiB is refused, not wrapped"

    # An address in data has a 64-bit addend: added whole.
    cat > "$work/faraddend.c" <<'EOF_C'
#include <stdio.h>
#include <string.h>
int f(int x) { return x + 1; }
int d = 7;
unsigned long words[] = { (unsigned long)f + (24UL << 48), (unsigned long)&d + (24UL << 48), (unsigned long)puts + (3UL << 48), (unsigned long)&d - (1UL << 48) };
int main(void) {
    int (*g)(int) = (int (*)(int))(words[0] & 0xffffffffffffUL);
    int *p = (int *)(words[1] & 0xffffffffffffUL);
    printf("%d %lu %d %lu %lu %d\n", g(1), words[0] >> 48, *p, words[1] >> 48, words[2] >> 48, words[3] == (unsigned long)&d - (1UL << 48));
    return 0;
}
EOF_C
    (cd "$work" && gcc -O0 -fPIE -c faraddend.c -o faraddend.o) || fail "gcc does not compile faraddend.c"
    linked faraddend "2 24 7 24 3 1 0" faraddend.o
    echo "ok   an address in data with an addend over 32 bits"

    # STB_GNU_UNIQUE (g++'s static local of an inline function, a
    # template's static member): one copy in the program, not one per
    # object.
    if command -v g++ > /dev/null; then
        cat > "$work/unique.h" <<'EOF_C'
inline int &counter() { static int c = 0; return c; }
template <class T> struct Box { static int v; };
template <class T> int Box<T>::v = 0;
EOF_C
        cat > "$work/unique_a.cpp" <<'EOF_C'
#include "unique.h"
extern "C" void bump() { counter()++; Box<int>::v += 10; }
EOF_C
        cat > "$work/unique_main.cpp" <<'EOF_C'
#include <cstdio>
#include "unique.h"
extern "C" void bump();
int main() { bump(); bump(); counter()++; std::printf("%d %d\n", counter(), Box<int>::v); return 0; }
EOF_C
        (cd "$work" && g++ -c -fPIE -O1 -fno-exceptions -fno-rtti unique_a.cpp unique_main.cpp) || fail "g++ does not compile the unique test"
        linked unique "3 20 0" unique_main.o unique_a.o
        echo "ok   STB_GNU_UNIQUE symbols of two g++ objects are one"
    fi

    # An address in thread-local data (.rela.tdata) is refused, not
    # dropped (the variables read as 0).
    cat > "$work/tlsaddress.c" <<'EOF_C'
#include <stdio.h>
int g = 42;
static const char text[] = "hello";
__thread int *tp = &g;
__thread const char *ts = text;
int main(void) { printf("%d %s\n", tp ? *tp : -1, ts ? ts : "(null)"); return 0; }
EOF_C
    (cd "$work" && gcc -c -fPIE -O1 tlsaddress.c) || fail "gcc does not compile the TLS address test"
    refused tlsaddress "an address in thread-local data of tlsaddress.o" tlsaddress.o
    echo "ok   an address in thread-local data is refused"

    # A reference below the data area's start (symbol - 64) from code
    # (PC32) and from data (R_64): the addend kept apart from the
    # symbol's place, not wrapped into the zero data's range.
    cat > "$work/below.s" <<'EOF_S'
        .data
        .globl d
        .type d, @object
d:      .quad 42
        .globl pd
        .type pd, @object
pd:     .quad d-64
        .text
        .globl main
        .type main, @function
main:   leaq d-64(%rip), %rax
        movq 64(%rax), %rdx
        movq pd(%rip), %rcx
        movq 64(%rcx), %rax
        addq %rdx, %rax
        ret
EOF_S
    (cd "$work" && gcc -c below.s) || fail "gcc does not assemble the below test"
    linked below " 84" below.o
    echo "ok   symbol - k below the data area's start, from code and from data"

    # Extended section numbering (65280 sections or more: e_shnum 0,
    # e_shstrndx SHN_XINDEX, a symbol's section in .symtab_shndx), as
    # -ffunction-sections makes of a large C++ unit.
    {
        for ((section = 0; section < 65300; section++)); do echo ".section .t$section,\"ax\""; done
        printf '        .section .tlast,"ax"\n        .globl helper\n        .type helper, @function\nhelper: movl $7, %%eax\n        ret\n'
    } > "$work/many.s"
    printf 'int helper(void);\nint main(void) { return helper(); }\n' > "$work/many_main.c"
    (cd "$work" && gcc -c many.s && gcc -c -fPIE many_main.c) || fail "gcc does not compile the many sections test"
    linked many " 7" many_main.o many.o
    rm -f -- "$work/many.s" "$work/many.o"
    echo "ok   an object of over 65280 sections (extended section numbering)"

    # A malformed object is refused, not read out of bounds: the symbol
    # table's sh_link, then e_shstrndx, beyond the section headers.
    word() { od -An -t u"$2" -j "$1" -N "$2" "$3" | tr -d ' '; }
    cp "$work/many_main.o" "$work/badlink.o"
    headers=$(word 40 8 "$work/badlink.o")
    count=$(word 60 2 "$work/badlink.o")
    for ((section = 0; section < count; section++)); do
        if [[ $(word $((headers + section * 64 + 4)) 4 "$work/badlink.o") == 2 ]]; then
            printf '\377\377\377\177' | dd of="$work/badlink.o" bs=1 seek=$((headers + section * 64 + 40)) conv=notrunc status=none
        fi
    done
    cp "$work/many_main.o" "$work/badnames.o"
    printf '\376\377' | dd of="$work/badnames.o" bs=1 seek=62 conv=notrunc status=none
    refused badlink "not a relocatable object or an archive: badlink.o" badlink.o
    refused badnames "not a relocatable object or an archive: badnames.o" badnames.o
    echo "ok   an object whose section links lie outside it is refused"

    # .preinit_array, .init_array by priority (.init_array.00101 before
    # .init_array.00300 before .init_array) across objects, .fini_array
    # at exit in reverse: in the order gcc's own link runs them.
    cat > "$work/order_a.c" <<'EOF_C'
#include <stdio.h>
__attribute__((constructor)) static void a_plain(void) { printf("a plain\n"); }
__attribute__((constructor(300))) static void a_300(void) { printf("a 300\n"); }
__attribute__((destructor)) static void a_fini(void) { printf("a fini\n"); }
__attribute__((destructor(200))) static void a_fini200(void) { printf("a fini 200\n"); }
static void pre(void) { printf("a preinit\n"); }
__attribute__((section(".preinit_array"), used)) static void (*pre_entry)(void) = pre;
EOF_C
    cat > "$work/order_b.c" <<'EOF_C'
#include <stdio.h>
__attribute__((constructor(101))) static void b_101(void) { printf("b 101\n"); }
__attribute__((destructor(300))) static void b_fini300(void) { printf("b fini 300\n"); }
int main(void) { printf("main\n"); return 0; }
EOF_C
    (cd "$work" && gcc -c -fPIE -O1 order_a.c order_b.c && gcc -o order_reference order_a.o order_b.o) || fail "gcc does not compile the init order test"
    linked order "$(cd "$work" && ./order_reference) 0" order_a.o order_b.o
    echo "ok   preinit, init by priority and fini at exit run in gcc's order"

    # An init function is called with argc, argv and envp.
    cat > "$work/initargs.c" <<'EOF_C'
#include <stdio.h>
#include <string.h>
static int seen_argc = -1, seen_env = 0;
static const char *seen_argv = "";
__attribute__((constructor)) static void init(int argc, char **argv, char **envp) {
    seen_argc = argc;
    seen_argv = argv[argc - 1];
    for (; *envp; envp++) if (strcmp(*envp, "MLX_INIT_ARGS=yes") == 0) seen_env = 1;
}
int main(int argc, char **argv) { printf("%d %d %s %d\n", seen_argc, argc, seen_argv, seen_env); return 0; }
EOF_C
    (cd "$work" && gcc -c -fPIE -O1 initargs.c && ./link_check initargs initargs.o) || fail "initargs: link_check does not link"
    [[ "$(cd "$work" && MLX_INIT_ARGS=yes ./initargs x last 2>&1)" == "3 3 last 1" ]] || fail "initargs: an init function is not called with argc, argv and envp: $(cd "$work" && MLX_INIT_ARGS=yes ./initargs x last 2>&1 | to_end head -2)"
    echo "ok   init functions get argc, argv and envp"

    # Common symbols (gcc -fcommon): two tentative definitions are one,
    # of the larger size; an initialized definition replaces them.
    printf 'int shared_counter;\nvoid bump(void) { shared_counter++; }\n' > "$work/common_a.c"
    printf '#include <stdio.h>\nint shared_counter;\nlong big_common;\nvoid bump(void);\nint main(void) { bump(); bump(); printf("%%d\\n", shared_counter); return 0; }\n' > "$work/common_b.c"
    printf 'int shared_counter = 5;\nchar big_common[64];\n' > "$work/common_d.c"
    (cd "$work" && gcc -c -fPIE -O1 -fcommon common_a.c common_b.c common_d.c) || fail "gcc does not compile the common test"
    linked common "2 0" common_a.o common_b.o
    linked common_defined "7 0" common_a.o common_b.o common_d.o
    if command -v readelf > /dev/null; then
        readelf -sW "$work/common_defined" | to_end grep -qE ' 64 OBJECT +GLOBAL .* big_common$' || fail "two common symbols are not one of the larger size: $(readelf -sW "$work/common_defined" | grep big_common)"
    fi
    echo "ok   common symbols are merged, and an initialized definition replaces them"

    # gcc -fPIE's initial-exec TLS (`extern __thread`, R_X86_64_GOTTPOFF)
    # relaxed to local exec: mov and add forms, REX.R registers too.
    printf '__thread int tv = 5;\n__thread long other = 3;\n' > "$work/ie_a.c"
    printf '#include <stdio.h>\nextern __thread int tv;\nextern __thread long other;\nint main(void) { tv += 2; other += tv; printf("%%d %%ld\\n", tv, other); return 0; }\n' > "$work/ie_b.c"
    cat > "$work/ie_asm.s" <<'EOF_S'
.globl main
main:
    movq tv2@gottpoff(%rip), %r9
    movl %fs:(%r9), %eax
    movq $0, %r10
    addq tv2@gottpoff(%rip), %r10
    addl %fs:(%r10), %eax
    ret
.section .tdata,"awT",@progbits
.globl tv2
tv2: .long 21
EOF_S
    (cd "$work" && gcc -c -fPIE -O1 ie_a.c ie_b.c && gcc -c ie_asm.s) || fail "gcc does not compile the initial-exec test"
    linked initial_exec "7 10 0" ie_a.o ie_b.o
    linked initial_exec_asm " 42" ie_asm.o
    echo "ok   initial-exec thread-local references are relaxed to local exec"

    # A GOT reference with an immediate after it (addend -5), to an import
    # and to the program's own data.
    cat > "$work/gotaddend.s" <<'EOF_S'
.globl main
main:
    cmpq $0, puts@GOTPCREL(%rip)
    je 1f
    cmpq $0, gotlocal@GOTPCREL(%rip)
    je 1f
    movq gotlocal@GOTPCREL(%rip), %rax
    movl (%rax), %eax
    ret
1:  movl $1, %eax
    ret
.data
gotlocal: .long 9
EOF_S
    (cd "$work" && gcc -c gotaddend.s) || fail "gcc does not assemble gotaddend.s"
    linked gotaddend " 9" gotaddend.o
    # A library's variable read in place (gcc -fPIE's `stdout`) needs a
    # copy relocation: refused, naming the remedy.
    printf '#include <stdio.h>\nint main(void) { fprintf(stdout, "x=%%d\\n", 3); return 0; }\n' > "$work/libvar.c"
    (cd "$work" && gcc -c -fPIE -O1 libvar.c) || fail "gcc does not compile libvar.c"
    refused libvar "compile with -fPIC" libvar.o
    echo "ok   GOT references with an addend link; a library's variable read in place is refused with the remedy"

    # mlx-ld takes a library by the file's own name (libz.so, libz.so.1.3),
    # not by a directory's (meson's libfoo.so.1.2.p/) or a .so.o object's.
    mkdir -p "$work/v1.so.d"
    printf 'int main(void) { return 5; }\n' > "$work/sodir.c"
    (cd "$work" && gcc -c -fPIE sodir.c -o v1.so.d/m.o && cp v1.so.d/m.o x.so.o) || fail "gcc does not compile sodir.c"
    for input in v1.so.d/m.o x.so.o; do
        (cd "$work" && ./mlx-ld -o sodir v1.so.d/../$input > sodir.link 2>&1) || fail "mlx-ld does not link $input: $(head -3 "$work/sodir.link")"
        status=0
        (cd "$work" && timeout 20 ./sodir) || status=$?
        [[ $status == 5 ]] || fail "mlx-ld's program of $input exits $status, not 5"
        rm -f -- "$work/sodir"
    done
    if command -v readelf > /dev/null; then
        (cd "$work" && ./mlx-ld -o sodir v1.so.d/m.o libfoo.so.1.2 > sodir.link 2>&1) || fail "mlx-ld does not link with libfoo.so.1.2: $(head -3 "$work/sodir.link")"
        readelf -d "$work/sodir" | to_end grep -q 'NEEDED.*\[libfoo\.so\.1\.2\]' || fail "libfoo.so.1.2 is not a needed library"
    fi
    echo "ok   mlx-ld tells a library from an object by the file's own name"

    # The program is written beside its place and takes it once it is
    # whole: another link to the one before keeps it, a symbolic link
    # stays one, and a link that fails leaves the one before and nothing
    # else.
    (cd "$work" && ./mlx-ld -o placed common_a.o common_b.o && ln placed placed.before && ln -s placed placed.link && cp placed placed.copy) || fail "mlx-ld does not link the first program"
    (cd "$work" && ./mlx-ld -o placed.link hello.o libhelper.a) || fail "mlx-ld does not link through a symbolic link"
    [[ -L "$work/placed.link" ]] || fail "mlx-ld replaces the symbolic link and not its file"
    cmp -s "$work/placed.before" "$work/placed.copy" || fail "mlx-ld writes into the program another name links to"
    cmp -s "$work/placed" "$work/placed.copy" && fail "mlx-ld did not write the program"
    cp "$work/placed" "$work/placed.copy"
    echo mine > "$work/placed.new"
    (cd "$work" && ./mlx-ld -o placed hello.o libhelper.a) || fail "mlx-ld does not link the program again"
    [[ "$(cat "$work/placed.new")" == mine ]] || fail "mlx-ld takes a file of the user's own away"
    (cd "$work" && ! ./mlx-ld -o placed hello.o hello.o libhelper.a 2> placed.err) || fail "mlx-ld links main twice"
    (cd "$work" && ! ./mlx-ld -o /dev/full hello.o libhelper.a 2> full.err) || fail "mlx-ld writes to a full disk"
    grep -qF "no space left on the disk" "$work/full.err" || fail "a full disk is not named: $(head -3 "$work/full.err")"
    # (Not a megabyte of the 16 fits: the write itself fails.)
    printf 'char big[1 << 20] = { 1 };\n' > "$work/large.c"
    (cd "$work" && gcc -c -fPIE large.c) || fail "gcc does not compile large.c"
    (cd "$work" && ! (trap '' XFSZ; ulimit -f 512; exec ./mlx-ld -o placed hello.o libhelper.a large.o 2> limit.err)) || fail "mlx-ld writes over the limit"
    grep -qF "cannot write" "$work/limit.err" || fail "a file over the limit is not named: $(head -3 "$work/limit.err")"
    cmp -s "$work/placed" "$work/placed.copy" || fail "a link that failed changed the program before it"
    [[ ! -e "$work/placed.mlx-new" ]] || fail "a link that failed left placed.mlx-new"
    # (What a link that was killed left goes; what no link left stays.)
    mkdir "$work/placed.mlx-new"
    ln -s hello.o "$work/placed.mlx-new-1"
    head -c 100000 /dev/zero | tee "$work/placed.mlx-new-2" > "$work/placed.mlx-new-7"
    (cd "$work" && ./mlx-ld -o placed hello.o libhelper.a) || fail "mlx-ld does not link beside what others left"
    cmp -s "$work/placed" "$work/placed.copy" || fail "what a link that was killed left is in the program"
    [[ -d "$work/placed.mlx-new" && -L "$work/placed.mlx-new-1" && ! -e "$work/placed.mlx-new-2" && ! -e "$work/placed.mlx-new-7" ]] || fail "mlx-ld leaves or takes away the wrong files: $(cd "$work" && ls -d placed.mlx-new*)"
    rm -r -- "$work/placed.mlx-new" "$work/placed.mlx-new-1"
    # (As long a name as there can be.)
    long=$(printf 'n%.0s' {1..255})
    (cd "$work" && ./mlx-ld -o "$long" hello.o libhelper.a && ln "$long" placed.long && ./mlx-ld -o "$long" common_a.o common_b.o) || fail "mlx-ld does not write a program with a long name"
    cmp -s "$work/placed.long" "$work/placed" || fail "a program with a long name is written over in place"
    rm -f -- "$work/$long" "$work/placed.long"
    (cd "$work" && ln -s loop loop && ! ./mlx-ld -o loop hello.o libhelper.a 2> /dev/null) || fail "mlx-ld replaces a symbolic link to itself"
    echo "ok   the program takes its place whole or not at all"

    # Several that write one file at the same time (two builds in one
    # tree): each one's takes the place, whole; whoever looks meanwhile
    # finds a whole one.
    (cd "$work" && ./link_check --twice both 2> both.err) || fail "of three that write one file at once not each one's is there: $?"
    [[ "$(cd "$work" && echo both*)" == "both both.err" ]] || fail "three that write one file at once leave something else"
    (cd "$work" && printf 'char big[2 << 20] = { 1 };\nint main(void) { return big[0] - 1; }\n' > crowd.c && gcc -c -fPIE crowd.c && ./mlx-ld -o crowd crowd.o && cp crowd crowd.copy) || fail "mlx-ld does not link crowd.o"
    linkers=()
    for _ in 1 2 3 4; do
        (cd "$work" && for _ in {1..25}; do ./mlx-ld -o crowd crowd.o 2>> crowd.err || exit 1; done) &
        linkers+=($!)
    done
    partial=0
    for _ in {1..100}; do cmp -s "$work/crowd" "$work/crowd.copy" || partial=1; done
    failed=0
    for linker in "${linkers[@]}"; do wait "$linker" || failed=1; done
    (( failed == 0 )) || fail "a link fails because another one writes the same file: $(head -3 "$work/crowd.err")"
    (( partial == 0 )) || fail "a program is seen while it is written"
    [[ "$(cd "$work" && echo crowd.mlx-new*)" == "crowd.mlx-new*" ]] || fail "links at the same time leave $(cd "$work" && echo crowd.mlx-new*)"
    echo "ok   links that write one file at the same time all do, and nobody finds part of a program"

    # What is written in order goes to a pipe too; a program is not, and
    # says so. What a descriptor names is written itself, but never over
    # an input.
    (cd "$work" && ./mlx-ld -Map placed.map -o placed hello.o libhelper.a && ./mlx-ld -Map /dev/stdout -o placed hello.o libhelper.a | cat > piped.map) || fail "mlx-ld writes no map to a pipe"
    cmp -s "$work/placed.map" "$work/piped.map" || fail "the map in a pipe is another"
    (cd "$work" && ./mlx-ar rcs /dev/stdout helper.o common_a.o | cat > piped.a && ./mlx-ar rcs plain.a helper.o common_a.o) || fail "mlx-ar writes no archive to a pipe"
    cmp -s "$work/plain.a" "$work/piped.a" || fail "the archive in a pipe is another"
    (cd "$work" && ! ./mlx-ld -o /dev/stdout hello.o libhelper.a 2> piped.err | cat > /dev/null) || fail "mlx-ld writes a program to a pipe"
    grep -qF "as a pipe takes it" "$work/piped.err" || fail "a program for a pipe is not named: $(head -3 "$work/piped.err")"
    (cd "$work" && ./mlx-ld -o /dev/stdout hello.o libhelper.a > redirected) || fail "mlx-ld does not write the program to its output"
    cmp -s "$work/redirected" "$work/placed" || fail "the program in the output is another"
    cp "$work/hello.o" "$work/own.o"
    (cd "$work" && ! ./mlx-ld -o /dev/fd/9 own.o libhelper.a 9<> own.o 2> own.err) || fail "mlx-ld writes a program over its input"
    grep -qF "over its own input" "$work/own.err" || fail "a program over its input is not named: $(head -3 "$work/own.err")"
    cmp -s "$work/own.o" "$work/hello.o" || fail "mlx-ld damages the input it would write over"
    (cd "$work" && ./mlx-ld -o own.o own.o libhelper.a) || fail "mlx-ld does not replace its input"
    cmp -s "$work/own.o" "$work/placed" || fail "the program in its input's place is another"
    echo "ok   a pipe, a descriptor and a program in its input's place"

    # An archive cut short is refused: what was in the rest of it would be
    # taken for names of the libraries, and the program would link.
    size=$(stat -c %s "$work/libhelper.a")
    for cut in 30 68 $((size / 2)) $((size - 2)); do
        head -c "$cut" "$work/libhelper.a" > "$work/cut.a"
        (cd "$work" && ! ./mlx-ld -o cut hello.o cut.a 2> cut.err) || fail "mlx-ld links an archive cut short at $cut"
        grep -qF "an archive cut short or damaged: cut.a" "$work/cut.err" || fail "an archive cut short at $cut is not named: $(head -3 "$work/cut.err")"
    done
    (cat "$work/libhelper.a"; echo "no member") > "$work/cut.a"
    (cd "$work" && ! ./mlx-ld -o cut hello.o cut.a 2> /dev/null) || fail "mlx-ld links an archive that ends in something else"
    # (The first member's name, one letter of it another.)
    cp "$work/libhelper.a" "$work/cut.a"
    (cd "$work" && member=$(grep -abo 'helper.o/' cut.a | tail -1) && printf / | dd of=cut.a bs=1 seek="${member%%:*}" conv=notrunc status=none && ! ./mlx-ld -o cut hello.o cut.a 2> cut.err) || fail "mlx-ld passes over a member with a damaged name"
    grep -qF "an archive cut short or damaged: cut.a" "$work/cut.err" || fail "an archive with a damaged name is not named: $(head -3 "$work/cut.err")"
    printf '    .data\n    .p2align 31\nfar: .long 1\n' > "$work/far.s"
    (cd "$work" && gcc -c far.s) || fail "gcc does not assemble far.s"
    (cd "$work" && ! ./mlx-ld -o far hello.o libhelper.a far.o 2> far.err) || fail "mlx-ld places data at two gigabytes"
    grep -qF "not a relocatable object or an archive: far.o" "$work/far.err" || fail "a section aligned to 2 GiB is not named: $(head -3 "$work/far.err")"
    echo "ok   an archive cut short or damaged is refused"

    # An input that changes while it is read. mlx-ld waits for its last
    # input, a pipe, with the archive before it already mapped: an archive
    # replaced meanwhile (mlx-ar, another build) is linked as it was; one
    # written over is refused; one cut short ends the link. In neither is
    # there a program.
    mkfifo "$work/last.o"
    (cd "$work" && ./mlx-ld -o steady libhelper.a hello.o) || fail "mlx-ld does not link steady"
    # changing NAME COMMAND...: links with COMMAND run in between.
    changing() {
        local name=$1 linker
        shift
        rm -f -- "$work/$name"
        cp "$work/libhelper.a" "$work/changing.a"
        (cd "$work" && exec ./mlx-ld -o "$name" changing.a last.o 2> "$name.err") &
        linker=$!
        # (The pipe opens once mlx-ld is at it.)
        exec 7> "$work/last.o"
        (cd "$work" && "$@")
        cat "$work/hello.o" >&7
        exec 7>&-
        wait "$linker"
    }
    changing replaced sh -c './mlx-ar rcs changing.a helper.o && ./mlx-ar rcs changing.a common_a.o' || fail "mlx-ld does not link an archive that was replaced: $(head -3 "$work/replaced.err")"
    cmp -s "$work/replaced" "$work/steady" || fail "an archive replaced while it was linked changes the program"
    changing written sh -c 'sleep 0.01; cat libhelper.a > changing.a' && fail "mlx-ld links an archive written over meanwhile"
    grep -qF "written over while it was linked" "$work/written.err" || fail "an archive written over is not named: $(head -3 "$work/written.err")"
    changing written sh -c 'sleep 0.01; head -c "$(stat -c %s changing.a)" /dev/zero | dd of=changing.a conv=notrunc status=none' && fail "mlx-ld links an archive made zeros meanwhile"
    grep -qF "written over while it was linked" "$work/written.err" || fail "an archive made zeros is not named: $(head -3 "$work/written.err")"
    changing cut sh -c ': > changing.a' 2> /dev/null && fail "mlx-ld links an archive cut short meanwhile"
    [[ ! -e "$work/written" && ! -e "$work/cut" ]] || fail "an archive that changed left a program"
    echo "ok   an archive replaced while it is linked is harmless, one written over is refused"

    # A link holds what it is at, not its input or its output: 96 MiB of
    # data go through mlx-ld with 64 MiB of memory (beside the 1 GiB of
    # addresses every program has for its values).
    printf 'char big[96 << 20] = { 1 };\nint main(void) { return big[0] - 1; }\n' > "$work/large.c"
    (cd "$work" && gcc -c -fPIE large.c) || fail "gcc does not compile large.c"
    (cd "$work" && ulimit -d $((1048576 + 65536)) && exec ./mlx-ld -o large large.o) || fail "mlx-ld holds a large object in memory"
    "$work/large" || fail "the program of a large object does not run"
    rm -f -- "$work/large"
    (cd "$work" && ulimit -d $((1048576 + 65536)) && exec ./mlx-ar rcs large.a large.o) || fail "mlx-ar holds a large object in memory"
    rm -f -- "$work/large.a" "$work/large.o"
    echo "ok   a link and an archive of 96 MiB take less than 64 MiB of memory"

    # Zero data (.bss, an all-zero .data table the start fills) is in
    # memory only: a 16 MiB static array does not make a 16 MiB file.
    cat > "$work/bss.c" <<'EOF_C'
#include <stdio.h>
static char big[16 << 20];
int zeroed[4];
int *table[2] = { 0, 0 };
int set = 7;
int main(void) { big[(16 << 20) - 1] = 3; zeroed[3] = 4; table[1] = &set; printf("%d %d %d %d\n", big[(16 << 20) - 1], zeroed[3], *table[1], big[5]); return 0; }
EOF_C
    (cd "$work" && gcc -c -fPIE -O1 bss.c) || fail "gcc does not compile bss.c"
    linked bss "3 4 7 0 0" bss.o
    bss_size=$(stat -c %s "$work/bss")
    (( bss_size < 1048576 )) || fail "a program with 16 MiB of zero data is $bss_size bytes"
    echo "ok   zero data is in memory only, not in the file"

    # The program is at a fixed address: the addresses of its own functions
    # and variables that data holds are in the file, those of a library's
    # are not (0 until the start). Data nobody writes is in a segment that
    # is only read: writing there ends the program.
    cat > "$work/words.c" <<'EOF_C'
#include <stdio.h>
#include <unistd.h>
int own = 6;
static int add(int x) { return x + own; }
int (*mine)(int) = add;
int *variable = &own;
int (*theirs)(void) = getpid;
const int constants[4] = { 11, 12, 13, 14 };
int main(int argc, char **argv) {
    if (argc > 1) *(volatile int *)&constants[1] = 5;
    printf("%d %d %d %d\n", mine(1), *variable, theirs() == getpid(), constants[2]);
    return 0;
}
EOF_C
    (cd "$work" && gcc -c -fPIE -O1 words.c && ./mlx-ld -o words words.o) || fail "mlx-ld does not link words.o"
    [[ "$("$work/words")" == "7 6 1 13" ]] || fail "words prints '$("$work/words")'"
    status=0
    { "$work/words" write; } > /dev/null 2>&1 || status=$?
    [[ $status == 139 ]] || fail "a program that writes its constants exits $status, not by a segmentation fault"
    if command -v readelf > /dev/null && command -v nm > /dev/null; then
        readelf -SW "$work/words" > "$work/words.sections"
        addressof() { nm "$work/words" | awk -v name="$1" '$3 == name { print "0x" $1 }'; }
        # inFile NAME: the word at the variable NAME in the program's file.
        inFile() {
            local address offset start
            address=$(addressof "$1")
            read -r start offset < <(sed 's/^ *\[ *[0-9]*\]//' "$work/words.sections" | awk '$1 == ".data" { print "0x" $3, "0x" $4 }')
            word $((address - start + offset)) 8 "$work/words"
        }
        [[ $(inFile mine) == $(($(addressof add))) && $(inFile variable) == $(($(addressof own))) ]] || fail "the address of the program's own function or variable is not in its file"
        [[ $(inFile theirs) == 0 ]] || fail "the address of a library's function is in the file"
        grep -qE ' \.rodata +PROGBITS .* A +0 ' "$work/words.sections" || fail "the program's constants are not in a section only read"
    fi
    echo "ok   the program's own addresses are in its file, its constants in a segment only read"

    # What stays and what went, on the standard output: nothing goes of
    # objects that are not divided into parts.
    (cd "$work" && ./mlx-ld -o words.why --why-live=add --print-gc-sections words.o > why.out) || fail "mlx-ld does not link with --why-live and --print-gc-sections"
    grep -q '^        0           0 bytes: functions nobody refers to$' "$work/why.out" || fail "--print-gc-sections says something went of an undivided object: $(head -3 "$work/why.out")"
    grep -q '^add: not in the program, or of an object that is not divided into parts$' "$work/why.out" || fail "--why-live says otherwise of an undivided object: $(tail -3 "$work/why.out")"
    (cd "$work" && ./mlx-ld -o words.all --no-gc-sections words.o) || fail "mlx-ld does not link with --no-gc-sections"
    cmp -s "$work/words" "$work/words.why" && cmp -s "$work/words" "$work/words.all" || fail "the reports, or keeping all of undivided objects, change the program"
    echo "ok   --why-live, --print-gc-sections and --no-gc-sections"
else
    echo "skip gcc objects: no gcc"
fi
echo "check_link.sh: all checks passed"
