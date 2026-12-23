#!/usr/bin/env bash
# The assembler of @asm (compiler/selfhost/backend/x86_64/assembler) against
# what is not ours: GNU as and llvm-mc for the bytes, the processor for what
# an instruction reads and writes. None of them is in any build; without
# them the numbered tests 912 to 916 and 920 hold the assembler to tables
# that were made with them.
#
#   tables     the forms are sorted and written as forms.mlx reads them
#   messages   every message is in spec/00-language/asm.xml and is the answer
#              of a case (tests/support/asm_*.txt), and the other way round
#   crypto     the texts of std/src/crypto/x86_64 whole: GNU as' bytes and
#              references
#   encodings  tests/support/asm_encodings.txt still has GNU as' bytes
#   sweep      each form with every register, address and limit of a number,
#              some 140 000 instructions: GNU as' bytes, llvm-mc a second
#              witness
#   processor  each form that a program may run is run, with registers,
#              flags and memory filled in different ways: nothing depends on
#              what the table does not name, nothing else changes
#   damaged    20 000 damaged texts: each is read or refused with a message
#
#   tools/check_assembler.sh [--compiler COMPILER] [PART ...]
#
# A minute on a machine with nothing else to do; every part by default. What
# cannot run here (no GNU as, no llvm-mc, no memory to run instructions in)
# is named and is the exit code 3 when nothing failed.
set -uo pipefail

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}
if [[ ${1:-} == --compiler ]]; then compiler=$2; shift 2; fi
parts=("$@")
if (( ${#parts[@]} == 0 )); then parts=(tables messages crypto encodings sweep processor damaged); fi
for part in "${parts[@]}"; do
    case $part in
        tables|messages|crypto|encodings|sweep|processor|damaged) ;;
        *) echo "check_assembler.sh: no part \`$part\`"; exit 2 ;;
    esac
done
if [[ ! -x $compiler ]]; then echo "check_assembler.sh: no compiler at $compiler"; exit 2; fi
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
if ! "$compiler" tools/assembler/driver.mlx -o "$work/driver" > "$work/build.log" 2>&1; then
    cat "$work/build.log"
    echo "check_assembler.sh: tools/assembler/driver.mlx does not compile"
    exit 1
fi

failures=0
missing=0
# part NAME NEEDS COMMAND...: the command, when the program NEEDS is there.
# It ends with 2 when it could not check.
part() {
    local name=$1 needs=$2 status=0
    shift 2
    [[ " ${parts[*]} " == *" $name "* ]] || return 0
    if [[ -n $needs ]] && ! command -v "$needs" > /dev/null; then
        echo "NOT RUN $name: there is no $needs"
        missing=$((missing + 1))
        return 0
    fi
    "$@" > "$work/$name.log" 2>&1 || status=$?
    if (( status == 0 )); then
        echo "ok      $name: $(tail -n 1 "$work/$name.log")"
    elif (( status == 2 )); then
        echo "NOT RUN $name: $(tail -n 1 "$work/$name.log")"
        missing=$((missing + 1))
    else
        echo "FAIL    $name"
        tail -n 40 "$work/$name.log"
        failures=$((failures + 1))
    fi
}

part tables "" python3 tools/assembler/tables.py compiler/selfhost/backend/x86_64/assembler/forms_*.mlx
part messages "" python3 tools/assembler/messages.py spec/00-language/asm.xml tests/support/asm_refusals.txt tests/support/asm_effects.txt
part crypto as python3 tools/assembler/whole.py "$work/driver"
part encodings as python3 tools/assembler/table.py --check tests/support/asm_encodings.txt
part sweep as python3 tools/assembler/sweep.py "$work/driver"
if [[ " ${parts[*]} " == *" sweep "* ]] && command -v as > /dev/null && ! command -v llvm-mc > /dev/null; then
    echo "NOT RUN sweep's second witness: there is no llvm-mc"
    missing=$((missing + 1))
fi
part processor "" python3 tools/assembler/processor.py "$work/driver"
part damaged "" python3 tools/assembler/damaged.py "$work/driver"

if (( failures != 0 )); then echo "assembler: $failures parts failed"; exit 1; fi
if (( missing != 0 )); then echo "assembler: what ran passed, $missing parts could not run here"; exit 3; fi
echo "assembler: all checks passed"
