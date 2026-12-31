#!/usr/bin/env bash
# (I), identity (docs/internals/threads/SMART-THREADS.md 4.0): whether a
# change left the programs of a fixed list as they were. Two modes,
# because one comparison cannot serve both kinds of step:
#
#   Ic  one tree, two compilers, for the steps that change the compiler
#       (C0, L0, L1, L2, L3, L4, L5, L6a, L6b, L12a): the list built from
#       TREE by COMPILER_A and by COMPILER_B, the files compared whole,
#       byte for byte. mlx4, mlx-cc and mlx-ld embed their version and
#       commit (mlx-out/version.mlx: a fresh self-build of a commit
#       differs from the installed mlx4 in those 75 bytes alone), so the
#       copy of a tree the list is built from has this script's version
#       module (VERSION "0.0.identity", no commit), the same in every
#       copy.
#   Is  two trees, one compiler, for the steps that edit sources and say
#       which programs stay the same (S1a, S1b, S2, and the migrations of
#       L0, L1, L6b and L7): the list built from TREE_A and from TREE_B
#       by COMPILER, and only what a loader maps compared: the ELF header
#       (without where the section headers are and how many), the
#       program headers and the bytes of every PT_LOAD segment (.text and
#       .data; a shared object's .dynsym, .dynstr, .hash, .rela.dyn and
#       .dynamic lie in them too); of libmlxcpp.a's objects, their
#       allocated sections, the relocations into them and their global
#       symbols. Not compared: .symtab and .strtab, whose names are
#       path:line:name, and .mlx_lines, the table of lines. A line added
#       to a source changes those and nothing that runs.
#
#   tools/check_threads_identity.sh [OPTIONS] Ic COMPILER_A COMPILER_B [TREE]
#   tools/check_threads_identity.sh [OPTIONS] Is TREE_A TREE_B [COMPILER]
#   tools/check_threads_identity.sh [OPTIONS] self-test [COMPILER]
#   tools/check_threads_identity.sh list
#
#   OPTIONS: -j JOBS (compiles at once, 2), --keep DIR (the copies and
#   what was built from them kept in DIR), --verbose (a line an item),
#   --except NAME (an item the change is meant to change, host/mlx-profile:
#   said, not held to identity; as often as there are such items).
#
# A TREE is a directory (a checkout: its tracked files and the new ones
# git does not ignore, as they are on disk) or a commit of this
# repository (git archive); by default this checkout. Of projects/webkit
# only port/mlx is copied: nothing else of the list is built from it. COMPILER is by
# default the one tools/ensure_compiler.sh names. The copies and the
# builds go to a directory of mktemp (TMPDIR): mlx-cc and mlx-ar are run
# from there to build libmlxcpp.
#
# The list (`list` prints it, with each item's compiler arguments, which
# are build.mlx's): mlx4, mlx-cc, mlx-ld, mlx-ar (it archives libmlxcpp),
# libmlxc.so.1 and libmlxcpp.a; every numbered test (tests/01 to the
# last); the desktop group's programs and plugin, and the rest of the
# desktop session build.mlx builds in groups of their own: the display
# manager (login: sentinel, aurora, umbra, which the compositor's Super+L
# starts), the boot splash (ignition, ignitionctl), the init that starts
# the session (impulse, impulsectl) and the network service (nexus,
# mlx-net); the compositor (kepler and its two modules); Nebula;
# Observatory (mlx-observatory, which mlx-codemap is a link to). The
# libraries in Mlx that C and C++ programs load (the libraries group):
# mlxlibc's libm.so.6, mlx-cheaders (which makes their headers), and
# the ones the WebKit port links (projects/webkit/build.mlx): mlx-unicode,
# mlx-zlib, mlx-xml2, mlx-sqlite3, mlx-freetype, mlx-harfbuzz, mlx-vulkan,
# mlx-glib and the port's own libmlxwebport.so and libmlxpixels.so (of
# projects/webkit/port/mlx, the one part of projects/webkit copied). And,
# native first, what build.mlx builds of these for brixOS: mlx4,
# libmlxc.so.1, the desktop with its display manager, splash and init,
# the compositor, Nebula and Observatory with --target=x86_64-brixos; and
# brixOS itself (the brix group): the kernel, brix-image (the boot
# image's maker, a host program), the tools of projects/brix/tools the
# image and the tools/check_brix*.sh checks build (for brixOS, and those
# the host runs for the host), tools/smp-spin, wget, ping, tar and every
# coreutils program for brixOS.
#
# Left out, by name: the WebKit port's C++ (projects/webkit's own files
# but port/mlx, and the webkit-mlx-* programs): it is compiled by mlx-cc
# and linked by mlx-ld with libmlxc.so.1, libmlxcpp and the libraries in
# Mlx above, which are in the list, so a step changes it only through
# those; a build of it takes hours. The coreutils programs for the host
# and the host's copies of the remaining brixOS tools, the same sources
# as their brixOS items. And Observatory's lavapipe:
# tools/check_observatory.sh draws Observatory on Mesa's software Vulkan
# driver, which is not built from this tree (and is not installed on
# every host); Observatory's binary is in the list.
#
# It says "same" or "DIFFERS" for each group and each item that differs,
# the counts, and exits 0 when every item is the same, 1 when one
# differs, 2 when it could not run. An item the compiler refuses in both
# builds counts as the same (the numbered tests that check a refusal);
# refused in one build only, it differs. An item that differs is told
# with where: the first address that differs and the function that holds
# it (from .symtab, whose names are path:line:name), in both files when
# they differ there; when the layout moved (a segment of another size), the
# functions whose size changed or that only one build has, because the
# first byte that differs is then most often a call in an earlier function
# that now points further on.
#
# A limit, said: mlx4 leaves out a function no one calls but keeps its
# string literals (the symbol __mlx_string_literals), so a function added
# and never called changes what is loaded, the literals and the code that
# refers past them (logserve and tests/461_logserve_runtime import
# sysinfo/report.mlx and do not call all of it: step 1 changed their
# literals and nothing they run). Such an item differs, and its report
# says "the literals of a function that is not emitted". Until mlx4 emits
# only the literals of the functions it emits (a compiler change, held
# with Ic), a step that says "the same" reads that line as what it is.
#
# self-test runs Ic with one compiler twice; Is with the tree twice; Is
# with a blank line added at the top of std/bootstrap/mem.mlx (which every
# program of std imports); Is with
# std/bootstrap/general_purpose_allocator.mlx's SLAB doubled; and Is with
# a function no one calls, with a literal, added to the end of mem.mlx.
# It passes when the first three say "same" for the whole list (and the
# blank line did change files, outside what is loaded), the fourth says a
# difference, and the fifth says a difference only of the literals for
# every item that differs (or identity, once mlx4 drops them).
set -euo pipefail
# to_end READER...: a pipe's reader that stops early (grep -q, head), and after
# it the pipe read to its end: the writer is not killed by SIGPIPE, which
# pipefail would take for the pipeline's failure (tools/check_script_pipes.sh).
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
# (A tree or a compiler named by a relative path is the caller's.)
caller=$(pwd)
cd "$repo_root"

usage() {
    sed -n '/^#   tools\/check_threads_identity.sh/p' "$0" | sed 's/^# *//' >&2
    exit 2
}

jobs=2
keep=""
verbose=0
excepted=" "
while [[ $# -gt 0 ]]; do
    case $1 in
    -j) jobs=$2; shift 2 ;;
    --keep) keep=$2; shift 2 ;;
    --verbose) verbose=1; shift ;;
    --except) excepted="$excepted$2 "; shift 2 ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    *) break ;;
    esac
done
mode=${1:-}
[[ -n "$mode" ]] || usage
shift

# The list. A line: group, name (host/ or brixos/ and the file), the
# compiler's arguments before -o (the source last), as build.mlx builds it.
# libmlxcpp.a is made by mlx-cc and mlx-ar of the same build; the numbered
# tests are added from the tree.
fixed_list() {
    cat <<'LIST'
toolchain	host/mlx4	compiler/selfhost/main.mlx
toolchain	host/mlx-cc	-O3 compiler/cc/main.mlx
toolchain	host/mlx-ld	-O3 compiler/ld/main.mlx
toolchain	host/mlx-ar	-O3 compiler/cc/ar.mlx
toolchain	host/libmlxc.so.1	--plugin --stack-arena --no-libc --soname=libmlxc.so.1 --entry=__mlx_start --init=__mlx_init compiler/libc/libc.mlx
desktop	host/vector	projects/desktop/terminal/main.mlx
desktop	host/flux	projects/shell/main.mlx
desktop	host/mlx-console	projects/console/main.mlx
desktop	host/orbit	projects/desktop/dock/main.mlx
desktop	host/horizon	projects/desktop/topbar/main.mlx
desktop	host/launch	projects/desktop/launcher/main.mlx
desktop	host/control	projects/desktop/settings/main.mlx
desktop	host/polaris	projects/desktop/files/main.mlx
desktop	host/pulsar	projects/desktop/pulsar/main.mlx
desktop	host/comet	projects/desktop/comet/main.mlx
desktop	host/lander	projects/desktop/installer/main.mlx
desktop	host/mlx-profile	tools/profile/main.mlx
desktop	host/mlx-capture	projects/desktop/capture/main.mlx
desktop	host/mlx-capture.so	--plugin projects/desktop/capture/obs.mlx
desktop	host/synapse	projects/desktop/ipc/main.mlx
desktop	host/mlx-ipc	projects/desktop/ipc/tool.mlx
desktop	host/resonance	projects/desktop/audio/main.mlx
desktop	host/mlx-audio	projects/desktop/audio/tool.mlx
desktop	host/scope	projects/desktop/permissions/main.mlx
desktop	host/beacon	projects/desktop/notifications/main.mlx
desktop	host/mlx-notify	projects/desktop/notifications/notify.mlx
desktop	host/sentinel	projects/desktop/login/main.mlx
desktop	host/aurora	projects/desktop/greeter/main.mlx
desktop	host/umbra	projects/desktop/lock/main.mlx
desktop	host/ignition	projects/desktop/splash/main.mlx
desktop	host/ignitionctl	projects/desktop/splash/tool.mlx
desktop	host/impulse	projects/init/main.mlx
desktop	host/impulsectl	projects/init/tool.mlx
desktop	host/nexus	projects/network/main.mlx
desktop	host/mlx-net	projects/network/tool.mlx
compositor	host/kepler	projects/desktop/compositor/main.mlx
compositor	host/libmlx-shell.so	--shared --no-libc projects/desktop/compositor/shell_module.mlx
compositor	host/libmlx-render.so	--shared --no-libc projects/desktop/compositor/render_module.mlx
nebula	host/nebula	projects/nebula/main.mlx
observatory	host/mlx-observatory	projects/observatory/main.mlx
brixos	brixos/mlx4	--target=x86_64-brixos compiler/selfhost/main.mlx
brixos	brixos/libmlxc.so.1	--plugin --target=x86_64-brixos --stack-arena --no-libc --soname=libmlxc.so.1 --entry=__mlx_start --init=__mlx_init compiler/libc/libc.mlx
brixos	brixos/flux	--target=x86_64-brixos projects/shell/main.mlx
brixos	brixos/mlx-console	--target=x86_64-brixos projects/console/brixos.mlx
brixos	brixos/kepler	--target=x86_64-brixos projects/desktop/compositor/main.mlx
brixos	brixos/vector	--target=x86_64-brixos projects/desktop/terminal/main.mlx
brixos	brixos/launch	--target=x86_64-brixos projects/desktop/launcher/main.mlx
brixos	brixos/orbit	--target=x86_64-brixos projects/desktop/dock/main.mlx
brixos	brixos/horizon	--target=x86_64-brixos projects/desktop/topbar/main.mlx
brixos	brixos/polaris	--target=x86_64-brixos projects/desktop/files/main.mlx
brixos	brixos/control	--target=x86_64-brixos projects/desktop/settings/main.mlx
brixos	brixos/pulsar	--target=x86_64-brixos projects/desktop/pulsar/main.mlx
brixos	brixos/comet	--target=x86_64-brixos projects/desktop/comet/main.mlx
brixos	brixos/lander	--target=x86_64-brixos projects/desktop/installer/main.mlx
brixos	brixos/synapse	--target=x86_64-brixos projects/desktop/ipc/main.mlx
brixos	brixos/sentinel	--target=x86_64-brixos projects/desktop/login/main.mlx
brixos	brixos/aurora	--target=x86_64-brixos projects/desktop/greeter/main.mlx
brixos	brixos/umbra	--target=x86_64-brixos projects/desktop/lock/main.mlx
brixos	brixos/ignition	--target=x86_64-brixos projects/desktop/splash/brixos.mlx
brixos	brixos/impulse	--target=x86_64-brixos projects/init/brixos.mlx
brixos	brixos/impulsectl	--target=x86_64-brixos projects/init/tool.mlx
brixos	brixos/nebula	--target=x86_64-brixos projects/nebula/main.mlx
brixos	brixos/observatory	--target=x86_64-brixos projects/observatory/main.mlx
libraries	host/mlx-cheaders	-O3 compiler/cc/cheaders.mlx
libraries	host/libm.so.6	--plugin --stack-arena --no-libc --soname=libm.so.6 compiler/libc/libm.mlx
libraries	host/libmlxunicode.so.1	--plugin --stack-arena --soname=libmlxunicode.so.1 compiler/libc/icu/icu.mlx
libraries	host/libmlxz.so.1	--plugin --stack-arena --soname=libmlxz.so.1 compiler/libc/zlib/zlib.mlx
libraries	host/libmlxxml2.so.2	--plugin --stack-arena --soname=libmlxxml2.so.2 compiler/libc/xml2/xml2.mlx
libraries	host/libmlxsqlite3.so.0	--plugin --stack-arena --soname=libmlxsqlite3.so.0 compiler/libc/sqlite3/sqlite3.mlx
libraries	host/libmlxfreetype.so.6	--plugin --stack-arena --soname=libmlxfreetype.so.6 compiler/libc/freetype/freetype.mlx
libraries	host/libmlxharfbuzz.so.0	--plugin --stack-arena --soname=libmlxharfbuzz.so.0 --library libmlxfreetype.so.6 compiler/libc/harfbuzz/harfbuzz.mlx
libraries	host/libmlxvulkan.so.1	--plugin --stack-arena --soname=libmlxvulkan.so.1 compiler/libc/vulkan/vulkan.mlx
libraries	host/libmlxglib.so.0	--plugin --stack-arena --soname=libmlxglib.so.0 compiler/libc/glib/glib.mlx
libraries	host/libmlxwebport.so	--plugin --soname=libmlxwebport.so projects/webkit/port/mlx/webport.mlx
libraries	host/libmlxpixels.so	--plugin --stack-arena --soname=libmlxpixels.so projects/webkit/port/mlx/pixels.mlx
brix	brixos/kernel	--target=x86_64-freestanding projects/brix/kernel/main.mlx
brix	host/brix-image	projects/brix/image/main.mlx
brix	brixos/smp-spin	--target=x86_64-brixos tools/smp-spin/main.mlx
brix	brixos/wget	--target=x86_64-brixos projects/wget/main.mlx
brix	brixos/ping	--target=x86_64-brixos projects/ping/main.mlx
brix	brixos/tar	--target=x86_64-brixos projects/tar/main.mlx
brix	host/brixfs	projects/brix/tools/brixfs/main.mlx
brix	host/brixfs-fuse	projects/brix/tools/brixfs-fuse/main.mlx
brix	host/ext2	projects/brix/tools/ext2/main.mlx
brix	host/brix-keymap	projects/brix/tools/keymap/main.mlx
brix	host/brix-screen	projects/brix/tools/screen/main.mlx
brix	host/floats	projects/brix/tools/floats/main.mlx
brix	host/signals	projects/brix/tools/signals/main.mlx
LIST
    # The brixOS tools of projects/brix/tools that the image and the
    # tools/check_brix*.sh checks build for brixOS.
    local tool
    for tool in as brixfs costs display events floats gpucalls kinds klogsave logpush logserve native netcalls objects placetest powerask privtest regions signals snapshot sysinfo threadtest vkinfo volume; do
        printf 'brix\tbrixos/%s\t--target=x86_64-brixos projects/brix/tools/%s/main.mlx\n' "$tool" "$tool"
    done
    printf 'brix\tbrixos/priv\t--target=x86_64-brixos projects/brix/priv/main.mlx\n'
    printf 'brix\tbrixos/privd\t--target=x86_64-brixos projects/brix/priv/service.mlx\n'
    # (The program the cost tool spawns, beside it.)
    printf 'brix\tbrixos/costs-end\t--target=x86_64-brixos projects/brix/tools/costs/end.mlx\n'
}

# The whole list for the tree $1: the fixed part, libmlxcpp.a, the
# coreutils programs for brixOS (the image's /bin) and every numbered test.
the_list() {
    fixed_list
    printf 'toolchain\thost/libmlxcpp.a\t(mlx-cc -c compiler/libcpp/*.cpp, mlx-ar rcs)\n'
    local source base
    for source in "$1"/projects/coreutils/*/main.mlx; do
        [[ -f "$source" ]] || continue
        base=$(basename "$(dirname "$source")")
        printf 'brix\tbrixos/coreutils/%s\t--target=x86_64-brixos projects/coreutils/%s/main.mlx\n' "$base" "$base"
    done
    for source in "$1"/tests/[0-9]*_*.mlx; do
        [[ -f "$source" ]] || continue
        base=$(basename "$source" .mlx)
        printf 'tests\thost/tests/%s\ttests/%s.mlx\n' "$base" "$base"
    done
}

if [[ "$mode" == list ]]; then
    the_list "$repo_root"
    echo "# left out: the WebKit port's C++ (built through mlx-cc, mlx-ld, libmlxc.so.1, libmlxcpp and the libraries in Mlx, which are in the list; hours to build), the host's coreutils and host copies of the other brixOS tools (the same sources as their brixOS items), Observatory's lavapipe (Mesa's Vulkan driver, not built from this tree)"
    exit 0
fi

command -v python3 > /dev/null || { echo "check_threads_identity.sh: python3 is needed to read the ELF files" >&2; exit 2; }
if [[ -n "$keep" ]]; then
    [[ $keep == /* ]] || keep=$caller/$keep
    mkdir -p "$keep"
    work=$(cd "$keep" && pwd)
else
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
fi

# What is compared: `whole A B` the files byte for byte, `loaded A B` what
# a loader maps of them. Exit 0 the same, 1 not (what differs on stdout).
cat > "$work/identity.py" <<'PY'
import re, struct, sys

SHF_ALLOC = 2
PT_LOAD = 1

def u16(b, o): return struct.unpack_from('<H', b, o)[0]
def u32(b, o): return struct.unpack_from('<I', b, o)[0]
def u64(b, o): return struct.unpack_from('<Q', b, o)[0]

class Elf:
    def __init__(self, b):
        self.b = b
        self.type = u16(b, 16)
        self.phoff, self.shoff = u64(b, 0x20), u64(b, 0x28)
        self.phentsize, self.phnum = u16(b, 0x36), u16(b, 0x38)
        self.shentsize, self.shnum, self.shstrndx = u16(b, 0x3a), u16(b, 0x3c), u16(b, 0x3e)
        self.sections = []
        if self.shoff and self.shoff + self.shnum * self.shentsize <= len(b):
            for i in range(self.shnum):
                o = self.shoff + i * self.shentsize
                self.sections.append(dict(name=u32(b, o), type=u32(b, o + 4), flags=u64(b, o + 8),
                    addr=u64(b, o + 16), offset=u64(b, o + 24), size=u64(b, o + 32), link=u32(b, o + 40),
                    info=u32(b, o + 44), align=u64(b, o + 48), entsize=u64(b, o + 56)))
            if self.shstrndx < len(self.sections):
                names = self.data(self.sections[self.shstrndx])
                for s in self.sections:
                    s['name'] = names[s['name']:names.find(b'\0', s['name'])].decode('latin-1')
        self.segments = []
        for i in range(self.phnum):
            o = self.phoff + i * self.phentsize
            self.segments.append(dict(type=u32(b, o), flags=u32(b, o + 4), offset=u64(b, o + 8),
                vaddr=u64(b, o + 16), filesz=u64(b, o + 32), memsz=u64(b, o + 40), align=u64(b, o + 48)))

    def data(self, s):
        return b'' if s['type'] == 8 else self.b[s['offset']:s['offset'] + s['size']]

    def header(self):
        # Without e_shoff, e_shnum and e_shstrndx: where the section
        # headers are, behind what is not loaded.
        head = bytearray(self.b[:64])
        for o, n in ((0x28, 8), (0x3c, 2), (0x3e, 2)):
            head[o:o + n] = bytes(n)
        return bytes(head)

    def section_at(self, address):
        for s in self.sections:
            if s['flags'] & SHF_ALLOC and s['addr'] <= address < s['addr'] + max(s['size'], 1):
                return s['name']
        return 'no section'

    # .symtab's functions and objects (mlx4 names them path:line:name;
    # its string literals are the one symbol __mlx_string_literals), as
    # (address, size, section index, name), in address order.
    def symbols(self):
        if not hasattr(self, 'table'):
            self.table = []
            table = next((s for s in self.sections if s['type'] == 2), None)
            if table and table['link'] < len(self.sections):
                strings = self.data(self.sections[table['link']])
                raw = self.data(table)
                for o in range(0, len(raw) - 23, 24):
                    name, info, shndx, value, size = u32(raw, o), raw[o + 4], u16(raw, o + 6), u64(raw, o + 8), u64(raw, o + 16)
                    if info & 15 in (1, 2) and value:
                        self.table.append((value, size, shndx, strings[name:strings.find(b'\0', name)].decode('latin-1')))
                self.table.sort()
        return self.table

    # The symbol that holds `address`, or the nearest one below it in its
    # section ("name+0x..."), or None.
    def symbol_at(self, address):
        below = None
        for value, size, shndx, name in self.symbols():
            if value > address:
                break
            if address < value + max(size, 1):
                return name
            below = (value, shndx, name)
        if below and shndx_of(self, address) == below[1]:
            return '%s+0x%x' % (below[2], address - below[0])
        return None

    # The bytes of the symbol `name`, or None.
    def symbol_bytes(self, name):
        for value, size, shndx, n in self.symbols():
            if n == name and shndx < len(self.sections):
                s = self.sections[shndx]
                return self.data(s)[value - s['addr']:value - s['addr'] + size]
        return None

    # Where `address` is: its section, and the symbol that holds it.
    def where(self, address):
        symbol = self.symbol_at(address)
        return self.section_at(address) + ((', in ' + symbol) if symbol else '')

def shndx_of(e, address):
    for i, s in enumerate(e.sections):
        if s['flags'] & SHF_ALLOC and s['addr'] <= address < s['addr'] + max(s['size'], 1):
            return i
    return None

def flags(f):
    return ''.join(c if f & bit else '' for c, bit in (('R', 4), ('W', 2), ('X', 1)))

# A part: (label, bytes, elf, address of its first byte or None).
def parts_of(b, prefix=''):
    if b[:8] == b'!<arch>\n':
        return archive_parts(b, prefix)
    if b[:4] != b'\x7fELF' or len(b) < 64:
        return [(prefix + 'the file', b, None, None)]
    e = Elf(b)
    parts = [(prefix + 'the ELF header', e.header(), None, None)]
    if e.type == 1:
        return parts + relocatable_parts(e, prefix)
    parts.append((prefix + 'the program headers', b[e.phoff:e.phoff + e.phnum * e.phentsize], None, None))
    for i, s in enumerate(e.segments):
        if s['type'] != PT_LOAD:
            continue
        data = bytearray(b[s['offset']:s['offset'] + s['filesz']])
        if s['offset'] == 0:
            data[:64] = e.header()
        label = '%ssegment %d (%s at 0x%x, %d bytes in memory)' % (prefix, i, flags(s['flags']), s['vaddr'], s['memsz'])
        parts.append((label, bytes(data), e, s['vaddr']))
    return parts

def relocatable_parts(e, prefix):
    parts = []
    symbols = []
    table = next((s for s in e.sections if s['type'] == 2), None)
    if table:
        strings = e.data(e.sections[table['link']])
        raw = e.data(table)
        for o in range(0, len(raw), 24):
            name, info, other, shndx = u32(raw, o), raw[o + 4], raw[o + 5], u16(raw, o + 6)
            text = strings[name:strings.find(b'\0', name)].decode('latin-1')
            if info & 15 == 3 and shndx < len(e.sections):
                text = e.sections[shndx]['name']
            symbols.append((text, info, shndx, u64(raw, o + 8), u64(raw, o + 16)))
    for s in e.sections:
        if s['flags'] & SHF_ALLOC:
            label = '%ssection %s (type %d, flags 0x%x, %d bytes, aligned %d)' % (prefix, s['name'], s['type'], s['flags'], s['size'], s['align'])
            parts.append((label, e.data(s), None, None))
    for s in e.sections:
        if s['type'] in (4, 9) and s['info'] < len(e.sections) and e.sections[s['info']]['flags'] & SHF_ALLOC:
            raw = e.data(s)
            step = 24 if s['type'] == 4 else 16
            lines = []
            for o in range(0, len(raw) - step + 1, step):
                info = u64(raw, o + 8)
                symbol = symbols[info >> 32][0] if (info >> 32) < len(symbols) else '?'
                addend = struct.unpack_from('<q', raw, o + 16)[0] if step == 24 else 0
                lines.append('0x%x %d %s %+d' % (u64(raw, o), info & 0xffffffff, symbol, addend))
            parts.append(('%srelocations of %s' % (prefix, e.sections[s['info']]['name']), '\n'.join(lines).encode(), None, None))
    lines = sorted('%s %d %s 0x%x %d' % (name, info, e.sections[shndx]['name'] if 0 < shndx < len(e.sections) else str(shndx), value, size)
                   for name, info, shndx, value, size in symbols if info >> 4 != 0)
    parts.append((prefix + 'the global symbols', '\n'.join(lines).encode(), None, None))
    return parts

def archive_parts(b, prefix):
    parts, names, longnames, at = [], [], b'', 8
    while at + 60 <= len(b):
        name = b[at:at + 16].decode('latin-1').rstrip()
        size = int(b[at + 48:at + 58].decode('latin-1').strip() or '0')
        body = b[at + 60:at + 60 + size]
        at += 60 + size + (size & 1)
        if name == '//':
            longnames = body
            continue
        if name in ('/', '/SYM64/'):
            continue
        if name.startswith('/') and name[1:].isdigit():
            start = int(name[1:])
            name = longnames[start:longnames.find(b'\n', start)].decode('latin-1')
        name = name.rstrip('/')
        names.append(name)
        parts += parts_of(body, '%s%s: ' % (prefix, name))
    return [(prefix + 'the members', '\n'.join(names).encode(), None, None)] + parts

# The first byte two parts differ at, in their common length (None: the
# same as far as the shorter goes).
def first_difference(da, db):
    n = min(len(da), len(db))
    if da[:n] == db[:n]:
        return None
    low, high = 0, n
    while high - low > 64:
        middle = (low + high) // 2
        if da[low:middle] != db[low:middle]:
            high = middle
        else:
            low = middle
    return next(i for i in range(low, high) if da[i] != db[i])

# Where the first difference of two parts is ("at 0x... (.text, in
# path:line:name)" in each file, or a byte offset), or what the longer has.
def where_parts(pa, pb):
    (label, da, ea, address_a), (_, db, eb, address_b) = pa, pb
    # (From the first section on: the ELF and program headers at the start
    # of the first segment are compared as parts of their own.)
    skip = 0
    if ea is not None and address_a is not None:
        starts = [s['addr'] for s in ea.sections if s['flags'] & SHF_ALLOC and address_a <= s['addr'] < address_a + len(da)]
        skip = min(starts) - address_a if starts else 0
    i = first_difference(da[skip:], db[skip:])
    if i is not None:
        i += skip
    if i is None:
        if len(da) == len(db):
            return None
        return 'the same up to the shorter one\'s end (%d bytes), then %d bytes more' % (min(len(da), len(db)), abs(len(da) - len(db)))
    if address_a is None or address_b is None:
        return 'the first difference at byte %d' % i
    text = 'the first difference at 0x%x (%s)' % (address_a + i, ea.where(address_a + i))
    there = eb.where(address_b + i)
    same_line_less = re.sub(r':[0-9]+:', ':', there) == re.sub(r':[0-9]+:', ':', ea.where(address_a + i))
    if address_b != address_a or not same_line_less:
        text += ', 0x%x (%s) in the second' % (address_b + i, there)
    return text

# mlx4 keeps the string literals of the functions it does not emit (a
# function no one calls is left out, its literals are not), so a function
# added and never called changes them, and the code that refers past them.
# What this says when they differ: the report then names them.
def literals(pa, pb):
    ea = next((p[2] for p in pa if p[2] is not None), None)
    eb = next((p[2] for p in pb if p[2] is not None), None)
    if ea is None or eb is None:
        return ''
    la, lb = ea.symbol_bytes('__mlx_string_literals'), eb.symbol_bytes('__mlx_string_literals')
    if la is None or lb is None or la == lb:
        return ''
    text = '; the string literals (__mlx_string_literals) differ: %d bytes against %d' % (len(la), len(lb))
    if not resized(pa, pb):
        # (Literals of one size move nothing after them: then a byte that
        # differs outside them is a change of its own.)
        other = outside_literals(pa, pb) if len(la) == len(lb) else None
        if other is None:
            text += ', and no function: the literals of a function that is not emitted (see the header)'
        else:
            text += ', of one size, and a byte outside them differs too, at %s: not only the literals' % other
    return text

# Where the first byte that differs outside the string literals is, in
# the parts of one size (None when every such byte is in them).
def outside_literals(pa, pb):
    for (_, da, e, address), (_, db, _, _) in zip(pa, pb):
        if da == db or len(da) != len(db) or e is None or address is None:
            continue
        for i in (i for i in range(len(da)) if da[i] != db[i]):
            where = e.where(address + i)
            if not where.endswith(', in __mlx_string_literals'):
                return '0x%x (%s)' % (address + i, where)
    return None

# When the layout moved, the first byte that differs is most often a call
# or an address in some earlier function that now points further on: the
# functions whose size changed (or that only one has) are what changed.
def resized(pa, pb):
    ea = next((p[2] for p in pa if p[2] is not None), None)
    eb = next((p[2] for p in pb if p[2] is not None), None)
    if ea is None or eb is None:
        return ''
    sa, sb = by_name(ea), by_name(eb)
    changed = sorted((sa[n][0], '%s %d bytes against %d' % (n, sa[n][1], sb[n][1])) for n in sa if n in sb and sa[n][1] != sb[n][1] and n != '__mlx_string_literals')
    only = sorted((sa[n][0], n) for n in sa if n not in sb)
    other = sorted((sb[n][0], n) for n in sb if n not in sa)
    text = ''
    if changed:
        text += '; of another size: ' + ', '.join(c[1] for c in changed[:3]) + (' and %d more' % (len(changed) - 3) if len(changed) > 3 else '')
    if only:
        text += '; only in the first: ' + ', '.join(c[1] for c in only[:3]) + (' and %d more' % (len(only) - 3) if len(only) > 3 else '')
    if other:
        text += '; only in the second: ' + ', '.join(c[1] for c in other[:3]) + (' and %d more' % (len(other) - 3) if len(other) > 3 else '')
    return text

# A symbol's name without its line (path:line:name: a line added above a
# function moves it and changes nothing), numbered where a file has two
# of one name; to (address, size).
def by_name(e):
    found = {}
    for value, size, shndx, name in e.symbols():
        key = re.sub(r':[0-9]+:([^:]*)$', r':\1', name)
        n = 2
        while key in found:
            key = re.sub(r'#[0-9]+$', '', key) + '#%d' % n
            n += 1
        found[key] = (value, size)
    return found

def loaded(a, b):
    pa, pb = parts_of(a), parts_of(b)
    la, lb = [p[0] for p in pa], [p[0] for p in pb]
    if la != lb:
        for i in range(max(len(la), len(lb))):
            x = la[i] if i < len(la) else 'nothing'
            y = lb[i] if i < len(lb) else 'nothing'
            if x != y:
                text = 'what is loaded is laid out otherwise: %s against %s' % (x, y)
                # Where the first loaded segment that differs starts to
                # differ, as far as the shorter of the two goes, and in
                # which function: the headers only say that sizes moved.
                for k in range(min(len(pa), len(pb))):
                    if pa[k][3] is not None and pb[k][3] is not None and pa[k][1] != pb[k][1]:
                        where = where_parts(pa[k], pb[k])
                        if where is not None:
                            text += '; %s: %s' % (pa[k][0], where)
                            break
                return text + resized(pa, pb) + literals(pa, pb)
    found = []
    for (label, da, e, address), (_, db, eb, address_b) in zip(pa, pb):
        if da == db:
            continue
        if len(da) != len(db):
            found.append('%s: %d bytes against %d, %s%s' % (label, len(da), len(db), where_parts((label, da, e, address), (label, db, eb, address_b)) or 'the same as far as both go', resized(pa, pb)))
            continue
        where = [i for i in range(len(da)) if da[i] != db[i]]
        text = '%s: %d bytes, the first at %s' % (label, len(where), ('0x%x' % (address + where[0])) if address is not None else ('byte %d' % where[0]))
        if e is not None:
            text += ' (%s)' % e.where(address + where[0])
        found.append(text)
    if not found:
        return None
    return '; '.join(found[:3]) + ('; and %d parts more' % (len(found) - 3) if len(found) > 3 else '') + literals(pa, pb)

def main():
    how, first, second = sys.argv[1], sys.argv[2], sys.argv[3]
    a, b = open(first, 'rb').read(), open(second, 'rb').read()
    if how == 'whole':
        if a == b:
            return 0
        if len(a) == len(b):
            count = sum(1 for x, y in zip(a, b) if x != y)
            text = '%d bytes of %d differ' % (count, len(a))
        else:
            text = 'the files have %d and %d bytes' % (len(a), len(b))
        inside = loaded(a, b)
        print(text + ('; what is loaded is the same' if inside is None else '; what is loaded too: ' + inside))
        return 1
    inside = loaded(a, b)
    if inside is None:
        return 0
    print(inside)
    return 1

sys.exit(main())
PY

# Copies the tree $1 (a directory or a commit) to the new directory $2, with
# the pinned version module.
copy_tree() {
    local source=$1 copy=$2
    mkdir -p "$copy"
    if [[ -d "$source" ]]; then
        if [[ -e "$source/.git" ]]; then
            (cd "$source" && git ls-files -z -co --exclude-standard) > "$copy.files"
            # (Not WebKit's sources but the port's Mlx side, nor build
            # output or worktrees.)
            { grep -zv -e '^projects/webkit/' -e '^mlx-out/' -e '^zig-out/' -e '^\.claude/' "$copy.files" || true
              grep -z '^projects/webkit/port/mlx/' "$copy.files" || true; } > "$copy.kept"
            (cd "$source" && tar --null --ignore-failed-read -T "$copy.kept" -cf - 2> /dev/null) | tar -C "$copy" -xf -
            rm -f "$copy.files" "$copy.kept"
        else
            tar -C "$source" --exclude=./.git --exclude=./mlx-out --exclude=./zig-out --exclude=./.claude --exclude=./projects/webkit -cf - . | tar -C "$copy" -xf -
            if [[ -d "$source/projects/webkit/port/mlx" ]]; then
                tar -C "$source" -cf - ./projects/webkit/port/mlx | tar -C "$copy" -xf -
            fi
        fi
    elif git rev-parse -q --verify "$source^{commit}" > /dev/null; then
        git archive --format=tar "$source" -- . ':(exclude)projects/webkit' | tar -C "$copy" -xf -
        if git cat-file -e "$source:projects/webkit/port/mlx" 2> /dev/null; then
            git archive --format=tar "$source" -- projects/webkit/port/mlx | tar -C "$copy" -xf -
        fi
    else
        echo "check_threads_identity.sh: $source is neither a directory nor a commit" >&2
        exit 2
    fi
    mkdir -p "$copy/mlx-out"
    printf '%s\n' "// The toolchain's version, pinned by tools/check_threads_identity.sh:" \
        "// the same in every tree it builds, so that no binary differs by it." \
        'pub const VERSION: []const u8 = "0.0.identity"' \
        'pub const COMMIT: []const u8 = ""' > "$copy/mlx-out/version.mlx"
}

# Builds item $3 (its arguments $4) of the tree $1 into the directory $2 with
# the compiler $5; its status ("built" or "refused") in $2/log/NAME.status.
build_one() {
    local tree=$1 out=$2 name=$3 arguments=$4 compiler=$5
    mkdir -p "$out/$(dirname "$name")" "$out/log/$(dirname "$name")"
    local -a words
    read -r -a words <<< "$arguments"
    if (cd "$tree" && "$compiler" --quiet "${words[@]}" -o "$out/$name") > "$out/log/$name.log" 2>&1 && [[ -f "$out/$name" ]]; then
        echo built > "$out/log/$name.status"
    else
        rm -f -- "$out/$name"
        echo refused > "$out/log/$name.status"
    fi
    return 0
}

# libmlxcpp.a of the tree $1, by the mlx-cc and mlx-ar built into $2.
build_libmlxcpp() {
    local tree=$1 out=$2 name=host/libmlxcpp.a
    local log="$out/log/$name.log"
    mkdir -p "$out/obj" "$out/log/host"
    : > "$log"
    local ok=1 source object
    local -a objects=()
    if [[ ! -x "$out/host/mlx-cc" || ! -x "$out/host/mlx-ar" ]]; then ok=0; fi
    for source in "$tree"/compiler/libcpp/*.cpp; do
        [[ $ok -eq 1 ]] || break
        object=obj/$(basename "$source" .cpp).o
        (cd "$tree" && MLX_CC_INCLUDE=compiler/cc/include "$out/host/mlx-cc" -c -o "$out/$object" "compiler/libcpp/$(basename "$source")") >> "$log" 2>&1 || ok=0
        objects+=("$object")
    done
    if [[ $ok -eq 1 ]] && (cd "$out" && host/mlx-ar rcs "$name" "${objects[@]}") >> "$log" 2>&1 && [[ -f "$out/$name" ]]; then
        echo built > "$out/log/$name.status"
    else
        rm -f -- "$out/$name"
        echo refused > "$out/log/$name.status"
    fi
}

# Builds the whole list of the tree $1 into $2 with the compiler $3.
build_list() {
    local tree=$1 out=$2 compiler=$3
    local started=$SECONDS running=0 group name arguments
    mkdir -p "$out"
    the_list "$tree" > "$out/list"
    # The toolchain first (libmlxcpp.a needs its mlx-cc and mlx-ar).
    while IFS=$'\t' read -r group name arguments; do
        [[ $group == toolchain && $name != host/libmlxcpp.a ]] || continue
        build_one "$tree" "$out" "$name" "$arguments" "$compiler" &
        running=$((running + 1))
        if (( running >= jobs )); then wait -n || true; running=$((running - 1)); fi
    done < "$out/list"
    wait
    running=0
    build_libmlxcpp "$tree" "$out"
    while IFS=$'\t' read -r group name arguments; do
        [[ $group != toolchain ]] || continue
        build_one "$tree" "$out" "$name" "$arguments" "$compiler" &
        running=$((running + 1))
        if (( running >= jobs )); then wait -n || true; running=$((running - 1)); fi
    done < "$out/list"
    wait
    local built refused
    built=$(find "$out/log" -name '*.status' -exec cat {} + | awk '$1 == "built" { n++ } END { print n + 0 }')
    refused=$(find "$out/log" -name '*.status' -exec cat {} + | awk '$1 == "refused" { n++ } END { print n + 0 }')
    echo "     built $tree with $compiler: $built built, $refused refused, in $((SECONDS - started)) s"
}

# Compares the builds $2 and $3 of the list ("whole" or "loaded": $1); a
# line a group, one an item that differs; the counts in $work/counts
# (items, the same, differ). Exit 0 when every item is the same.
compare_lists() {
    local how=$1 first=$2 second=$3
    local group name arguments a b result detail
    local items=0 same=0 differ=0 refused_both=0 changed_files=0 excepted_items=0
    : > "$work/groups"
    : > "$work/differences"
    while IFS=$'\t' read -r group name arguments; do
        items=$((items + 1))
        a=$(cat "$first/log/$name.status" 2> /dev/null || echo missing)
        b=$(cat "$second/log/$name.status" 2> /dev/null || echo missing)
        detail=""
        if [[ $a == refused && $b == refused ]]; then
            result=same
            refused_both=$((refused_both + 1))
            detail=" (refused by both)"
        elif [[ $a != built || $b != built ]]; then
            result=DIFFERS
            detail=": $a in the first build, $b in the second"
        elif cmp -s "$first/$name" "$second/$name"; then
            result=same
        else
            if detail=$(python3 -I "$work/identity.py" "$how" "$first/$name" "$second/$name"); then
                result=same
                changed_files=$((changed_files + 1))
                detail=" (the files differ outside what is loaded)"
            else
                result=DIFFERS
                detail=": $detail"
            fi
        fi
        if [[ $excepted == *" $name "* ]]; then
            # (Meant to change: said, and counted apart.)
            echo "excepted: $name ${result/DIFFERS/differs}$detail" >> "$work/differences"
            excepted_items=$((excepted_items + 1))
            if [[ $verbose -eq 1 ]]; then echo "excepted $name ($result)"; fi
            continue
        fi
        if [[ $result == same ]]; then same=$((same + 1)); else differ=$((differ + 1)); fi
        printf '%s\t%s\t%s\n' "$group" "$result" "${name#*/}" >> "$work/groups"
        if [[ $result == DIFFERS ]]; then echo "DIFFERS $name$detail" >> "$work/differences"; fi
        if [[ $verbose -eq 1 ]]; then echo "$result $name$detail"; fi
    done < "$first/list"
    # (An item only the second tree has: a numbered test added. Excepted
    # like any other item the change is meant to change.)
    while IFS=$'\t' read -r group name arguments; do
        if ! awk -F '\t' -v n="$name" '$2 == n { found = 1 } END { exit !found }' "$first/list"; then
            items=$((items + 1))
            if [[ $excepted == *" $name "* ]]; then
                echo "excepted: $name only in the second tree" >> "$work/differences"
                excepted_items=$((excepted_items + 1))
                if [[ $verbose -eq 1 ]]; then echo "excepted $name (only in the second tree)"; fi
                continue
            fi
            differ=$((differ + 1))
            printf '%s\t%s\t%s\n' "$group" DIFFERS "${name#*/}" >> "$work/groups"
            echo "DIFFERS $name: only in the second tree" >> "$work/differences"
        fi
    done < "$second/list"
    # A line a group: the same, or how many of it differ.
    local g
    for g in toolchain tests desktop compositor nebula observatory brixos libraries brix; do
        awk -F '\t' -v g="$g" '
            $1 == g { n++; if ($2 == "same") s++; else d++; names = names " " $3 }
            END {
                if (n == 0) { print "  none  " g; exit }
                if (g == "tests") names = " (" n " numbered files of tests)"
                if (g == "brix") names = " (" n " items: the kernel, brix-image, the tools, coreutils)"
                if (d == 0) print "same    " g ":" names
                else print "DIFFERS " g ": " d " of " n
            }' "$work/groups"
    done
    cat "$work/differences"
    echo "$items $same $differ $refused_both $changed_files" > "$work/counts"
    echo "     $items items: $same the same ($refused_both refused by both; $changed_files files that differ outside what is loaded), $differ differ, $excepted_items excepted"
    [[ $differ -eq 0 ]]
}

default_compiler() {
    local found
    found=$(tools/ensure_compiler.sh) || { echo "check_threads_identity.sh: no compiler (tools/ensure_compiler.sh)" >&2; exit 2; }
    (cd "$(dirname "$found")" && echo "$(pwd)/$(basename "$found")")
}

# $1 as an absolute path when it names a file or directory from where the
# script was started (else as it is: a commit).
absolute() {
    local path=$1
    [[ $path == /* ]] || path=$caller/$path
    if [[ -e $path ]]; then (cd "$(dirname "$path")" && echo "$(pwd)/$(basename "$path")"); else echo "$1"; fi
}

case $mode in
Ic)
    [[ $# -ge 2 ]] || usage
    compiler_a=$(absolute "$1")
    compiler_b=$(absolute "$2")
    tree=$(absolute "${3:-$repo_root}")
    [[ -x "$compiler_a" && -x "$compiler_b" ]] || { echo "check_threads_identity.sh: no compiler at $1 or $2" >&2; exit 2; }
    echo "(Ic) the list of $tree, built by $compiler_a and by $compiler_b, the files compared whole"
    copy_tree "$tree" "$work/tree"
    build_list "$work/tree" "$work/a" "$compiler_a"
    build_list "$work/tree" "$work/b" "$compiler_b"
    if compare_lists whole "$work/a" "$work/b"; then echo "ok   (Ic): identity"; else echo "FAIL (Ic): the binaries differ"; exit 1; fi
    ;;
Is)
    [[ $# -ge 2 ]] || usage
    compiler=${3:-}
    if [[ -z "$compiler" ]]; then compiler=$(default_compiler); else compiler=$(absolute "$compiler"); fi
    [[ -x "$compiler" ]] || { echo "check_threads_identity.sh: no compiler at $compiler" >&2; exit 2; }
    tree_a=$(absolute "$1")
    tree_b=$(absolute "$2")
    echo "(Is) the lists of $tree_a and of $tree_b, built by $compiler, what is loaded compared"
    copy_tree "$tree_a" "$work/tree-a"
    copy_tree "$tree_b" "$work/tree-b"
    build_list "$work/tree-a" "$work/a" "$compiler"
    build_list "$work/tree-b" "$work/b" "$compiler"
    if compare_lists loaded "$work/a" "$work/b"; then echo "ok   (Is): identity"; else echo "FAIL (Is): what is loaded differs"; exit 1; fi
    ;;
self-test)
    compiler=${1:-}
    if [[ -z "$compiler" ]]; then compiler=$(default_compiler); else compiler=$(absolute "$compiler"); fi
    status=0
    echo "self-test: the tree $repo_root, the compiler $compiler"
    copy_tree "$repo_root" "$work/tree"
    copy_tree "$repo_root" "$work/tree-again"
    copy_tree "$repo_root" "$work/tree-blank"
    copy_tree "$repo_root" "$work/tree-constant"
    copy_tree "$repo_root" "$work/tree-literal"
    printf '%s\n' '' '// (check_threads_identity.sh self-test: a function no one calls, with a literal.)' \
        'pub fn identityProbeUnused() -> []const u8 {' '    return "an unused literal for the identity probe"' '}' >> "$work/tree-literal/std/bootstrap/mem.mlx"
    { echo; cat "$work/tree-blank/std/bootstrap/mem.mlx"; } > "$work/mem.mlx"
    mv "$work/mem.mlx" "$work/tree-blank/std/bootstrap/mem.mlx"
    module=$work/tree-constant/std/bootstrap/general_purpose_allocator.mlx
    grep -q '^pub const SLAB: usize = 262144$' "$module" || { echo "self-test: general_purpose_allocator.mlx has no SLAB of 262144 any more (choose another constant)" >&2; exit 2; }
    sed -i 's/^pub const SLAB: usize = 262144$/pub const SLAB: usize = 524288/' "$module"
    build_list "$work/tree" "$work/first" "$compiler"
    build_list "$work/tree" "$work/second" "$compiler"
    echo "(Ic) one tree, the same compiler twice:"
    if compare_lists whole "$work/first" "$work/second"; then echo "ok   (Ic) the same compiler twice: identity"; else echo "FAIL (Ic) the same compiler twice: not identity"; status=1; fi
    build_list "$work/tree-again" "$work/again" "$compiler"
    echo "(Is) the same tree twice (two copies):"
    if compare_lists loaded "$work/first" "$work/again"; then echo "ok   (Is) the same tree twice: identity"; else echo "FAIL (Is) the same tree twice: not identity"; status=1; fi
    build_list "$work/tree-blank" "$work/blank" "$compiler"
    echo "(Is) a blank line at the top of std/bootstrap/mem.mlx:"
    if compare_lists loaded "$work/first" "$work/blank"; then
        read -r _ _ _ _ changed < "$work/counts"
        if [[ $changed -gt 0 ]]; then
            echo "ok   (Is) a blank line: identity ($changed files changed, none in what is loaded)"
        else
            echo "FAIL (Is) a blank line: no file changed at all (the test shows nothing)"
            status=1
        fi
    else
        echo "FAIL (Is) a blank line: not identity"
        status=1
    fi
    build_list "$work/tree-constant" "$work/constant" "$compiler"
    echo "(Is) SLAB doubled in std/bootstrap/general_purpose_allocator.mlx:"
    if compare_lists loaded "$work/first" "$work/constant"; then
        echo "FAIL (Is) a changed constant: identity reported"
        status=1
    else
        read -r _ _ differ _ _ < "$work/counts"
        echo "ok   (Is) a changed constant: a difference ($differ items)"
    fi
    # (A limit of (Is), said rather than hidden: the literal of a function
    # that is never called changes what is loaded, because mlx4 keeps it.
    # Each item that differs must say so, so that the report is not read
    # as a changed program.)
    build_list "$work/tree-literal" "$work/literal" "$compiler"
    echo "(Is) a function no one calls, with a string literal, at the end of std/bootstrap/mem.mlx:"
    if compare_lists loaded "$work/first" "$work/literal"; then
        echo "ok   (Is) an unused literal: identity (mlx4 now leaves out the literals of functions it does not emit; say so in the header)"
    else
        read -r _ _ differ _ _ < "$work/counts"
        unexplained=$(grep '^DIFFERS ' "$work/differences" | grep -vc 'the literals of a function that is not emitted' || true)
        if [[ $unexplained -eq 0 ]]; then
            echo "ok   (Is) an unused literal: $differ items differ, and each says that only the literals of a function that is not emitted changed"
        else
            echo "FAIL (Is) an unused literal: $unexplained of the $differ items that differ do not say it is only the literals"
            grep '^DIFFERS ' "$work/differences" | grep -v 'the literals of a function that is not emitted' | to_end head -n 5
            status=1
        fi
    fi
    exit $status
    ;;
*)
    usage
    ;;
esac
