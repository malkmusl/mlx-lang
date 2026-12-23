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
#     sections of the kinds gcc writes), each program run.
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
    refused badlink "not a relocatable object: badlink.o" badlink.o
    refused badnames "not a relocatable object: badnames.o" badnames.o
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
else
    echo "skip gcc objects: no gcc"
fi
echo "check_link.sh: all checks passed"
