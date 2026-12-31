#!/usr/bin/env bash
# An array's length is a value known at compile time (spec types.xml,
# Arrays), with the self-hosted compiler:
# tests/294_array_length_constant_runtime.mlx runs (a module's constant,
# another module's, an expression over them),
# tests/426_aggregate_constant_lengths_runtime.mlx runs (a struct's own
# constants as its fields' lengths), and
# tests/529_array_length_local_constant_runtime.mlx runs: a constant
# declared inside the function, in every place a length is written (a
# declaration, a nested array, a pointer to an array, a field of a struct
# declared in the function, an array literal, `@sizeOf`, an alias declared
# in the function), a local constant that hides a module's, constants of
# nested blocks, a comptime parameter and a constant made of it. The
# programs in tests/support/array_lengths_invalid are rejected, each with
# the message that names its mistake: a length that is not known at compile
# time (a `var`, a parameter, a constant whose initializer runs; MLX-E5001),
# a negative one, an array literal with another number of elements than its
# type says (MLX-E4001); and, by the same rule, a local's written type that
# does not resolve at all and `@sizeOf` of what is no type. None of them
# may compile to a binding of no size.
# tests/531_comptime_values_exact_runtime.mlx runs the forms the second
# round of checks found wrong or not worked out (a defer's own scope, the
# saturating, wrapping-count and shift-combine operators, negative right
# shifts and remainders, enum(u64) values, u128 and i128 constants, types
# written with @fieldType and @Vector, sizes of types named by paths,
# lengths of arrays and strings, @offsetOf and @field by a constant's
# name).
# tests/532_comptime_pruning_runtime.mlx runs what a condition known at
# compile time removes and the checks of generated code refused (an arm of
# a match not taken, a branch of an `if` over a function's constant, the
# right side of `&&` and `||`, a loop never entered, a @compileError in a
# plain function's branch not selected).
# tests/533_generic_body_members_runtime.mlx runs the members a generic
# body reads that exist, now that one nothing declares is refused there.
# tests/534_wide_global_initializers_runtime.mlx runs globals of types
# wider than 64 bits given a negative value or one outside what the
# compiler holds at compile time.
# tests/530_comptime_values_runtime.mlx runs what is worked out at compile
# time where the code is generated as the program has it: integers at
# their type's width, a defer's and a generic signature's own scope,
# structs declared in generic bodies, generic methods called on a value,
# an aggregate's bool and a global's module, reflection, casts and
# characters as lengths. The fixtures also hold what is wrong at compile
# time (an overflow, a division by zero, a shift count, an array too large
# to have a size, `[_]T` given no array of T), what has to be known in a
# generic body (a comptime argument, a marked condition, a literal's
# length, a reflection builtin's name; with sema's help line), alignments
# and sentinels, and errors that must be said once.
#
#   tests/run_array_lengths.sh [compiler]
set -euo pipefail

# Runs a reader that may stop early (head) and reads the rest of its pipe,
# so the writer is not killed by SIGPIPE; returns the reader's status.
to_end() { local status=0; "$@" || status=$?; cat > /dev/null; return "$status"; }

repo_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo_root"
compiler=${1:-${MLX_COMPILER:-mlx-out/bin/compiler/mlx4}}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
failures=0

run() {
    local name=$1 what=$2
    local status=0
    # (A program that compiles does so without a word: a refusal that was
    # said and not meant is a fault too.)
    if ! "$compiler" --quiet "tests/$name.mlx" -o "$work/$name" > "$work/said" 2>&1 || [[ -s "$work/said" ]]; then
        echo "FAIL $name did not compile without a word: $(cat "$work/said")"
        failures=$((failures + 1))
        return
    fi
    (cd tests && "$work/$name") || status=$?
    if [[ $status -eq 13 ]]; then
        echo "ok   $name: $what"
    else
        echo "FAIL $name exited $status"
        failures=$((failures + 1))
    fi
}
run 294_array_length_constant_runtime "a module's constant, another module's and an expression over them as lengths"
run 426_aggregate_constant_lengths_runtime "a struct's own constants as its fields' lengths"
run 529_array_length_local_constant_runtime "a function's own constants as lengths, wherever a length is written"
run 530_comptime_values_runtime "compile-time values where the code is generated: typed integers, scopes of defers and generic signatures, structs of generic bodies, generic methods, reflection"
run 531_comptime_values_exact_runtime "a defer's block as a scope, every operator, enums of 2^63 and up, integers wider than 64 bits, types written with builtins and paths, lengths of arrays and strings"
run 532_comptime_pruning_runtime "what a condition known at compile time removes is not generated: arms of a match, branches of an if over a function's constant, the right side of && and ||, loops never entered"
run 533_generic_body_members_runtime "members a generic body reads: a type's constants and methods, an enum's values, a module's members, lengths, a field through a pointer, what an instance made of the body's own type parameter declares"
run 534_wide_global_initializers_runtime "globals of types wider than 64 bits: negative values, values outside what the compiler holds, computed at the start"

expect() {
    local fixture=$1 message=$2
    local output=""
    if output=$("$compiler" --quiet "tests/support/array_lengths_invalid/$fixture.mlx" -o "$work/$fixture" 2>&1); then
        echo "FAIL $fixture compiled"
        failures=$((failures + 1))
        return
    fi
    if [[ -e "$work/$fixture" ]]; then
        echo "FAIL $fixture: refused, and a program was written all the same"
        failures=$((failures + 1))
        return
    fi
    if [[ "$output" == *"$message"* ]]; then
        echo "ok   $fixture: $message"
    else
        echo "FAIL $fixture: expected '$message', got:"
        echo "$output" | to_end head -3
        failures=$((failures + 1))
    fi
}
unknown='MLX-E5001: the length of an array must be a compile-time-known integer'
expect variable "$unknown"
expect variable '`count` is a `var`: its value is not known at compile time'
expect parameter "$unknown"
expect parameter '`count` is a parameter or a capture: its value is not known at compile time'
expect runtime_constant "$unknown"
expect runtime_constant '`count` is a constant whose initializer is not known at compile time'
expect module_variable "$unknown"
expect module_runtime_constant "$unknown"
expect module_declaration "$unknown"
expect expression "$unknown"
expect expression '`extra` is a `var`: its value is not known at compile time'
expect nested "$unknown"
expect pointer "$unknown"
expect struct_field "$unknown"
expect alias "$unknown"
expect size_of "$unknown"
expect literal "$unknown"
expect return_type "$unknown"
expect hidden_constant "$unknown"
expect hidden_constant '`COUNT` is a `var`: its value is not known at compile time'
# (A generic function's body is first read where its code is generated.)
expect generic_body "$unknown"
expect generic_local "$unknown"
expect negative 'MLX-E4001: the length of an array cannot be negative'
expect literal_count 'MLX-E4001: `[3]u8` takes 3 elements, 2 given'
# A value worked out at compile time that is wrong is a compile error
# (spec memory-model.xml, Overflow and DivisionByZero; operators.xml,
# Shifts), never a value that wrapped around, a 0 or a crash of the
# compiler; one too large to have a size is no array.
fits_usize='MLX-E4001: the value of this expression does not fit in `usize` (0 to 18446744073709551615)'
expect overflow "$fits_usize"
expect typed_constant 'MLX-E4001: the value of this expression does not fit in `u8` (0 to 255)'
expect module_product "$fits_usize"
expect division 'MLX-E4001: this divides by zero at compile time'
expect generic_shift 'MLX-E4012: the shift count is negative or not below the width of the shifted type'
expect generic_division 'MLX-E4001: the value of this expression does not fit in `isize`'
too_large='MLX-E4001: an array this long does not fit in memory (its size is 2^60 bytes or more)'
expect too_large "$too_large"
expect too_large_literal "$too_large"
# `[_]T` takes the length of an array of T, and nothing else.
expect inferred_slice 'MLX-E4001: `[_]u8` takes the length of an array of `u8`, and this is `[]u8`'
expect inferred_element 'MLX-E4001: `[_]u8` takes the length of an array of `u8`, and this is `[2]u16`'
expect inferred_module 'MLX-E4001: `[_]u8` takes the length of an array of `u8`, and this is `[2]u16`'
expect generic_inferred 'MLX-E4001: `[_]T` takes the length of an array of T, and this initializer is none'
# What has to be known at compile time in a generic body, where the
# lowering is the first to read it, with sema's words and help line.
expect generic_comptime_argument 'MLX-E5001: the argument of a comptime parameter must be known at compile time'
expect generic_comptime_argument '`count` is a `var`: its value is not known at compile time'
expect generic_marked_condition 'MLX-E5001: the condition marked `comptime` is not known at compile time'
expect generic_marked_condition '`n` is a parameter or a capture: its value is not known at compile time'
expect generic_literal_length "$unknown"
expect generic_literal_length '`n` is a parameter or a capture: its value is not known at compile time'
expect generic_literal_count 'MLX-E4001: an array literal has as many elements as its type says'
expect generic_negative 'MLX-E4001: the length of an array cannot be negative'
expect generic_hidden_type 'MLX-E4001: this type could not be resolved'
expect generic_local_struct 'generic_local_struct.mlx:5:34: error: MLX-E5001: the length of an array must be a compile-time-known integer'
expect generic_local_struct '`n` is a parameter or a capture: its value is not known at compile time'
expect generic_expression 'generic_expression.mlx:4:17: error: MLX-E5001'
expect generic_expression '`extra` is a parameter or a capture: its value is not known at compile time'
expect generic_depth 'MLX-E5002: instances of generic functions nest more than 1000 deep here'
expect reflection_name 'MLX-E5001: the name a reflection builtin takes must be known at compile time'
expect reflection_name '`name` is a parameter or a capture: its value is not known at compile time'
# Alignments and sentinels are values known at compile time too.
expect alignment_variable 'MLX-E5001: the alignment of a pointer must be a compile-time-known integer'
expect alignment_variable '`alignment` is a `var`: its value is not known at compile time'
expect alignment_odd 'MLX-E7002: the alignment of a pointer is a power of two'
expect array_sentinel 'MLX-E4001: an array type has no sentinel'
# A name nothing declares is said as one; a float as a float.
expect unknown_name 'MLX-E3001: unknown name `ROMO`'
expect float_length '`HALF` is a float: the length of an array is an integer'
# What else was taken for a type of no size, or for a value, in silence: a
# local's written type that does not resolve (the initializer's type was
# taken instead), and a layout builtin given no type.
expect unknown_type 'MLX-E3001: unknown name `Mising`'
expect unknown_type 'MLX-E4001: this type could not be resolved'
expect generic_unknown_type 'MLX-E4001: this type could not be resolved'
expect generic_type_argument 'MLX-E5001: an argument of a generic type is a type, or an integer or bool known at compile time'
expect generic_type_argument '`count` is a parameter or a capture: its value is not known at compile time'

# The second round of checks (tests/531 holds what is valid): a defer's
# block is a scope of its own; a comptime argument and a generic type's
# argument are held by their parameter's type; an enum's value, an
# optional and a bool are no lengths; a @compileError, a cast, a literal,
# a field and a name of a generic body are checked where the code is
# generated, code after a return there too; reflection builtins say which
# field is missing; literals of 2^64 and up, mixed integer types, a known
# cast out of range, a quota not known and a value wider than the
# compiler holds are refused.
expect defer_scope 'MLX-E4001: expected `*[64]u8`, found `*[2]u8`'
expect defer_unknown 'MLX-E3001: unknown name `L`'
expect comptime_argument_range 'comptime_argument_range.mlx:9:27: error: MLX-E4001: the value of this expression does not fit in `u8` (0 to 255)'
expect type_argument_range 'MLX-E4001: the value of this expression does not fit in `u8` (0 to 255)'
expect enum_length 'MLX-E4001: this is a value of `Kind`, which is no integer (`@intFromEnum` gives its number)'
expect optional_length 'MLX-E4001: the length of an array is an integer, and this is a value of `?usize`'
expect generic_bool_length 'MLX-E4001: the length of an array is an integer, and this is a `bool`'
expect generic_compile_error 'generic_compile_error.mlx:4:17: error: MLX-E5003: too big'
expect generic_cast_unknown 'MLX-E3001: unknown name `Missing`'
expect generic_literal_unknown 'MLX-E3001: unknown name `Missing`'
expect generic_field_unknown 'MLX-E4001: `P` has no field `nope`'
expect generic_name_unknown 'MLX-E3001: unknown name `UNKNOWN`'
expect offsetof_field 'MLX-E5005: `Header` has no field `fourth`'
expect offsetof_name 'MLX-E5001: the name a reflection builtin takes must be known at compile time'
expect offsetof_name '`which` is a `var`: its value is not known at compile time'
expect fieldname_index 'MLX-E5005: `Pair` has 2 fields, and none at index 5'
expect tagof_struct 'MLX-E4001: @tagOf takes a tagged union or an enum, and this is `Pair`'
expect literal_range 'MLX-E4001: this integer is larger than the compiler holds (at most 18446744073709551615)'
expect mixed_length 'MLX-E4001: `u8` and `u16` do not mix'
expect cast_range 'MLX-E4002: this @intCast'"'"'s operand, known at compile time, does not fit in `u8` (0 to 255)'
expect quota_variable 'MLX-E5001: the quota @setEvalBranchQuota sets must be an integer known at compile time'
expect generic_dead_code "$unknown"
expect generic_dead_code '`n` is a parameter or a capture: its value is not known at compile time'
expect wide_length "$unknown"
expect wide_length '`C` is wider than the compiler works out at compile time'
expect generic_alignment 'MLX-E7002: the alignment of a pointer is a power of two'

# The third round (tests/532 holds what is valid): a condition known at
# compile time keeps what it selects, and that is generated and checked:
# the arm a match takes, the branch a function's constant takes, the
# right side of `&&` that the left does not decide, a loop entered, and in
# a plain function the branch selected (sema reads both).
expect pruned_arm_taken 'pruned_arm_taken.mlx:5:15: error: MLX-E5003: the arm taken'
expect pruned_local_taken 'pruned_local_taken.mlx:5:39: error: MLX-E4002: this @intCast'"'"'s operand, known at compile time, does not fit in `u8` (0 to 255)'
expect pruned_logical_reached 'pruned_logical_reached.mlx:4:33: error: MLX-E4002'
expect pruned_loop_entered 'pruned_loop_entered.mlx:4:29: error: MLX-E5003: an iteration'
expect pruned_plain_selected 'pruned_plain_selected.mlx:5:53: error: MLX-E5003: large K'
# A comptime parameter's argument has a kind and an integer type the
# parameter takes, a generic type's too, and one a generic body forwards.
expect type_argument_enum 'type_argument_enum.mlx:6:21: error: MLX-E4001: expected `usize`, found `Kind`'
expect type_argument_type 'type_argument_type.mlx:6:16: error: MLX-E4001: expected `u8`, found `u16`'
expect type_argument_bool 'MLX-E4001: expected `bool`, found `comptime_int`'
expect generic_forwarded_type 'generic_forwarded_type.mlx:4:48: error: MLX-E4001: expected `u8`, found `u16`'
# A member nothing declares, in a generic body (tests/533 holds what is
# valid): a field of an integer or a slice, a type's member, an enum's
# value, a store's target, a module's member.
expect generic_field_integer 'MLX-E4001: `u8` has no field `x`'
expect generic_field_slice 'MLX-E4001: `[]const u8` has no field `size`'
expect generic_member_unknown 'MLX-E3001: `P` has no member `NOPE`'
expect generic_enum_member 'MLX-E3001: `E` has no member `c`'
expect generic_store_unknown 'generic_store_unknown.mlx:3:5: error: MLX-E3001: unknown name `nowhere`'
expect generic_module_member 'MLX-E3001: unknown name `missing`'
# A string for a comptime parameter is said to be unsupported, not unknown.
expect comptime_string_argument 'MLX-E9001: a string or another slice as a comptime parameter'"'"'s argument is not supported by this compiler'
# A global's initializer (tests/534 holds what is valid): a cast known out
# of range is MLX-E4002 there too.
expect global_cast_range 'global_cast_range.mlx:4:14: error: MLX-E4002: this @intCast'"'"'s operand, known at compile time, does not fit in `u8` (0 to 255)'
# What planted bugs passed: a hexadecimal or binary literal of 2^64 and
# up, a field a struct lacks read through a pointer without `.*`
# (tests/531 checks a saturating shift of a negative value).
expect literal_range_hex 'MLX-E4001: this integer is larger than the compiler holds (at most 18446744073709551615)'
expect literal_range_binary 'MLX-E4001: this integer is larger than the compiler holds (at most 18446744073709551615)'
expect generic_field_through_pointer 'MLX-E4001: `P` has no field `nope`'

# An error said once: resolving a type again to say why a declaration
# failed reported its generic argument a second time, and an array
# literal's count was said by both checks.
once() {
    local file=$1 message=$2
    local output=""
    output=$("$compiler" --quiet "$file" -o "$work/once" 2>&1) || true
    local count
    count=$(printf '%s\n' "$output" | grep -cF -- "$message" || true)
    if [[ $count -eq 1 ]]; then
        echo "ok   $(basename "$file" .mlx): said once: $message"
    else
        echo "FAIL $(basename "$file" .mlx): '$message' said $count times"
        failures=$((failures + 1))
    fi
}
once tests/support/array_lengths_invalid/type_argument_variable.mlx 'MLX-E5001: an argument of a generic type is a type, or an integer or bool known at compile time'
once tests/335_type_mismatches.mlx '`[4]u8` takes 4 elements, 5 given'
expect size_of_value 'MLX-E5005: this builtin takes a type, and its argument is none that could be resolved'

if [[ $failures -ne 0 ]]; then
    echo "$failures array length checks failed"
    exit 1
fi
echo "all array length checks passed"
