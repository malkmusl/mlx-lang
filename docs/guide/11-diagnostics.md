# Diagnostics

**Normative source:** [`spec/02-compiler/diagnostics.xml`](../../spec/02-compiler/diagnostics.xml)
(the diagnostic model) and
[`spec/02-compiler/diagnostics/codes.xml`](../../spec/02-compiler/diagnostics/codes.xml)
(the stable code catalog). This page cross-references that catalog with the
fixtures in `tests/` that exercise each code, where one exists in the guide's
scope (see [README](README.md) for what's out of scope).

Every diagnostic has a stable code (`MLX-E####` for errors, `MLX-W####` for
warnings), a compiler phase, and a severity. Codes are stable for the Mlx 1.x
line; only their human-readable message text may improve. `mlx check
--diagnostic-format=json` emits the machine-readable form, and `mlx explain
CODE` prints a long-form explanation.

A compile-error fixture is checked with `tests/run_error.sh`:

```sh
./tests/run_error.sh tests/09_type_errors.mlx MLX-E4001
```

## Source and lexer (`MLX-E1xxx`)

| Code | Name |
| --- | --- |
| `MLX-E1001` | `InvalidUtf8` |
| `MLX-E1002` | `InvalidCharacter` |
| `MLX-E1003` | `UnterminatedString` |
| `MLX-E1004` | `InvalidEscape` |

## Parser and grammar (`MLX-E2xxx`)

| Code | Name | Example fixture |
| --- | --- | --- |
| `MLX-E2001` | `UnexpectedToken` | — |
| `MLX-E2002` | `ExpectedExpression` | — |
| `MLX-E2003` | `ExpectedClosingDelimiter` | — |
| `MLX-E2004` | `InvalidStatementTermination` | `tests/230_trace_syntax_error.mlx` (invalid statement terminator) |

## Name/module resolution (`MLX-E3xxx`)

| Code | Name | Example fixture |
| --- | --- | --- |
| `MLX-E3001` | `UnknownIdentifier` | `12_unknown_builtin.mlx` |
| `MLX-E3002` | `DuplicateDeclaration` | — |
| `MLX-E3003` | `PrivateDeclaration` | `tests/76_import_private_error.mlx` — see [Modules](10-modules.md) |
| `MLX-E3004` | `ImportNotFound` | `tests/77_import_not_found_error.mlx` — see [Modules](10-modules.md) |
| `MLX-E3005` | `CyclicComptimeImport` | `tests/modules/157_cycle_a.mlx` / `tests/modules/157_cycle_b.mlx`, exercised by `tests/158_selfhost_module_errors_runtime.mlx` |

## Types, sema, control flow (`MLX-E4xxx`)

| Code | Name | Example fixture |
| --- | --- | --- |
| `MLX-E4001` | `TypeMismatch` | `tests/09_type_errors.mlx` — see [Basics](01-basics.md) |
| `MLX-E4002` | `IntegerOutOfRange` | `tests/19_cast_out_of_range.mlx` — see [Basics](01-basics.md) |
| `MLX-E4003` | `InvalidCast` | — |
| `MLX-E4004` | `MissingReturn` | `tests/32_function_missing_return.mlx`, `tests/41_error_nonvoid_missing_return.mlx` — see [Functions](04-functions.md), [Errors](07-errors.md) |
| `MLX-E4005` | `NonExhaustiveMatch` | `tests/84_match_non_exhaustive.mlx`, `tests/98_nonexhaustive_enum_requires_else.mlx` — see [Control flow](03-control-flow.md) |
| `MLX-E4006` | `InvalidEnumValue` | — |
| `MLX-E4007` | `DuplicateEnumValue` | `tests/99_enum_duplicate_value.mlx` — see [Types and aggregates](05-types-and-aggregates.md) |
| `MLX-E4008` | `UnhandledErrorUnion` | `tests/36_try_requires_error_function.mlx`, `tests/39_unhandled_error_union.mlx` — see [Errors](07-errors.md) |
| `MLX-E4009` | `InvalidDiscardedError` | — |
| `MLX-E4010` | `InvalidNoreturnPath` | — |
| `MLX-E4011` | `InvalidIntegerWidth` | — |
| `MLX-E4012` | `InvalidShiftCount` | `tests/90_invalid_shift_count.mlx` |
| `MLX-E4013` | `ShiftOverflow` | — |
| `MLX-E4014` | `InvalidOperatorOperands` | — |
| `MLX-E4015` | `InvalidCompoundAssignmentTarget` | — |
| `MLX-E4016` | `InvalidBlockUse` | `tests/threads/e4016_block_type.mlx`, `e4016_store_block.mlx` and the other `e4016_*` fixtures — see [Functions](04-functions.md) |

## Comptime and reflection (`MLX-E5xxx`)

| Code | Name | Example fixture |
| --- | --- | --- |
| `MLX-E5001` | `ComptimeRuntimeDependency` | `tests/74_comptime_runtime_dependency.mlx`, `tests/109_comptime_argument_runtime_dependency.mlx` — see [Comptime and generics](08-comptime-and-generics.md); an array length that is not known at compile time, `tests/support/array_lengths_invalid/variable.mlx` and its neighbours (`tests/run_array_lengths.sh`) — see [the diagnostics reference](../reference/diagnostics-selfhost.md) |
| `MLX-E5002` | `ComptimeBranchQuotaExceeded` | `tests/233_selfhost_comptime_diagnostic_runtime.mlx` |
| `MLX-E5003` | `CompileErrorBuiltin` | `tests/13_compile_error_builtin.mlx` — see [Comptime and generics](08-comptime-and-generics.md) |
| `MLX-E5004` | `ComptimeCycle` | — |
| `MLX-E5005` | `InvalidTypeReflection` | `tests/24_reflection_schema_gap.mlx` (`@languageVersion`) — see [Comptime and generics](08-comptime-and-generics.md); a layout builtin given what is no type, `tests/support/array_lengths_invalid/size_of_value.mlx` |

## Copyability, `@move`, initialization state (`MLX-E6xxx`)

| Code | Name | Example fixture |
| --- | --- | --- |
| `MLX-E6001` | `UseAfterMove` | `tests/03_move.mlx` — see [Ownership](06-ownership.md) |
| `MLX-E6002` | `CopyOfNoCopyType` | `tests/02_nocopy_error.mlx`, `tests/223_noncopy_local_copy_error.mlx`, `tests/224_noncopy_representation_copy_error.mlx` — see [Ownership](06-ownership.md) |
| `MLX-E6003` | `MoveFromInvalidSource` | — |
| `MLX-E6004` | `UseOfUninitializedValue` | — |
| `MLX-E6005` | `UseOfPartiallyMovedValue` | — |
| `MLX-E6006` | `InvalidAutomaticDeinitializer` | `tests/217_autodrop_signature_error.mlx` — see [Ownership](06-ownership.md) |
| `MLX-E6007` | `BorrowEscapes` | `tests/threads/e6007_assign_borrow.mlx`, `e6007_borrow_escapes_call.mlx` and the other `e6007_*` fixtures — see [the reference](../reference/diagnostics-selfhost.md) |
| `MLX-E6008` | `BorrowedOwnerChanged` | `tests/threads/e6008_mutate_while_borrowed.mlx`, `e6008_same_call.mlx` and the other `e6008_*` fixtures — see [the reference](../reference/diagnostics-selfhost.md) |
| `MLX-E6009` | `InvalidCapture` | `tests/threads/e6009_capture_kinds.mlx`, `e6009_var_shared_capture.mlx` — see [the reference](../reference/diagnostics-selfhost.md) |
| `MLX-E6010` | `OverwriteOfInitializedValue` | — (not emitted yet: `mlx4` says it as `MLX-W6002`, "`o` still holds a value", and as `MLX-E6002` for a class-qualified type) |
| `MLX-E6011` | `FrameReturned` | `tests/threads/e6011_frame_returned.mlx`: `return &x` of a local, and whatever leads there — see [the reference](../reference/diagnostics-selfhost.md) |
| `MLX-W6002` | `OwnershipRuleNotYetAnError` | a warning: the program is built. `tests/threads/warning_channel.mlx`, `tests/threads/e6002_*.mlx`, `tests/threads/e6001_*.mlx` — see [Ownership](06-ownership.md), "The rules the compiler holds a program to", and [the reference](../reference/diagnostics-selfhost.md) |

## Pointer, memory, safety, atomics (`MLX-E7xxx`)

| Code | Name | Example fixture |
| --- | --- | --- |
| `MLX-E7001` | `InvalidDereference` | — |
| `MLX-E7002` | `AlignmentViolation` | `tests/18_invalid_pointer_alignment.mlx` — see [Unsafe and safety](09-unsafe-and-safety.md) |
| `MLX-E7003` | `InvalidUnionAccess` | — |
| `MLX-E7004` | `UnsafeOperationOutsideUnsafeBlock` | `tests/14_unsafe_ptr_builtin.mlx`; the raw boundary's rules, each with a `help:` line that says what to write: `tests/threads/e7004_*.mlx` (a call of an `extern("syscall")` function: `e7004_raw_system_call.mlx`) — see [Unsafe and safety](09-unsafe-and-safety.md) |
| `MLX-E7005` | `InvalidAtomicOrdering` | — |
| `MLX-E7006` | `LocalAddressCrossesThread` | `tests/threads/e7006_capture_slice.mlx`, `e7006_result_local.mlx`, `e7006_thread_captures.mlx` — see [the reference](../reference/diagnostics-selfhost.md) |
| `MLX-E7007` | `UnsynchronizedSharedAccess` | `tests/threads/e7007_shared_direct.mlx`, `e7007_shared_copy.mlx`, `e7007_owned_atomic_load.mlx` — see [the reference](../reference/diagnostics-selfhost.md) |
| `MLX-E7008` | `ThreadReachesUnsynchronizedGlobal` | `tests/threads/e7008_task_global.mlx`, `e7008_address_ways.mlx`, `e7008_shared_parts.mlx`, `e7008_reduce_combine.mlx`, `e7008_thread_global.mlx`, `e7008_drop_entry.mlx`, `e7008_task_std_global.mlx` — see [Unsafe and safety](09-unsafe-and-safety.md), "Several threads" |
| `MLX-E7009` | `WriteThroughImmutable` | `tests/threads/e7009_write_immutable.mlx`, `e7009_owned_through_const.mlx` |
| `MLX-E7010` | `InvalidClassConversion` | `tests/threads/e7010_immutable_to_mut.mlx`, `e7010_local_to_immutable.mlx`, `e7010_owned_undefined.mlx`, `e7010_undefined_pointer_to_sealed.mlx` |
| `MLX-E7011` | `SharedPlacement` | `tests/threads/e7011_shared_holds_local.mlx`, `e7011_owned_pointee_local.mlx` and the other `e7011_*` fixtures |
| `MLX-E7012` | `ForeignCallInThread` | `tests/threads/e7012_foreign_call.mlx`, `e7012_thread_foreign.mlx` |
| `MLX-E7013` | `SealedType` | `tests/threads/e7013_sealed_literal.mlx`, `e7013_sealed_undefined.mlx`, `e7013_sealed_method.mlx`, `e7013_many_pointer_index.mlx`, `e7013_shared_allocator_literal.mlx` |
| `MLX-E7015` | `ArenaReleasedUnderTasks` | `tests/threads/e7015_turns_in_task.mlx`, `e7015_turn_in_scope.mlx` |
| `MLX-E7016` | `BlockingUnderGuard` | `tests/threads/e7016_join_under_guard.mlx`, `e7016_block_under_guard.mlx`, `e7016_drop_under_guard.mlx`, `e7016_parallel_under_guard.mlx` — see [Locks and waits](../reference/memory-and-concurrency.md#locks-and-waits) |
| `MLX-E7017` | `LockOrder` | `tests/threads/e7017_relock.mlx`, `e7017_order_through_call.mlx`, `e7017_bounded_under_leaf.mlx` |
| `MLX-E7018` | `SiblingWaitInTask` | `tests/threads/e7018_channel_in_task.mlx`, `e7018_mark_hides_wait.mlx`, `e7018_unmarked_raw_wait.mlx` and the other `e7018_*` fixtures |

## ABI, extern, target legality (`MLX-E8xxx`)

| Code | Name | Example fixture |
| --- | --- | --- |
| `MLX-E8001` | `UnsupportedAbiType` | — |
| `MLX-E8002` | `InvalidExternSignature` | — |
| `MLX-E8003` | `MissingCpuFeature` | `tests/asm/effects.mlx` ([Inline assembly](../reference/assembly.md)) |
| `MLX-E8010` | `InvalidAssemblyText` | `tests/asm/places.mlx` |
| `MLX-E8011` | `InvalidAssemblyOperand` | `tests/asm/operands.mlx`, `shared.mlx`, `tuple.mlx` |
| `MLX-E8012` | `UndeclaredAssemblyEffect` | `tests/asm/effects.mlx` |
| `MLX-E8013` | `InvalidAssemblyFlow` | `tests/asm/effects.mlx` |

## Lowering, codegen, object writer, linker (`MLX-E9xxx`)

| Code | Name | Example fixture |
| --- | --- | --- |
| `MLX-E9001` | `UnsupportedInstructionLowering` | `tests/22_float_builtin_lowering.mlx`, `tests/25_atomic_signature_gap.mlx` — documented Stage-0 gaps, confirmed by name in `SPEC_CONFLICTS.md` (`tests/186_threadlocal_runtime.mlx`, once the TLS gap's fixture, now runs: a `threadlocal` left where no thread-local area is gets this code, see [the reference](../reference/diagnostics-selfhost.md)). `tests/26_vector_signature_gap.mlx` documents the same kind of gap for vector builtins, but `SPEC_CONFLICTS.md` doesn't name its exact code. |
| `MLX-E9002` | `RelocationOverflow` | — |
| `MLX-E9003` | `ObjectFormatViolation` | — |

## Warnings (`MLX-Wxxxx`)

| Code | Name | Example fixture |
| --- | --- | --- |
| `MLX-W3001` | `UnusedLocal` | — |
| `MLX-W3002` | `UnusedImport` | — |
| `MLX-W4001` | `UnreachableCode` | — |
| `MLX-W6001` | `RedundantMove` | `tests/21_redundant_move_warning.mlx` — see [Ownership](06-ownership.md) |
| `MLX-W7001` | `LargeTaskCapture` | `tests/threads/w7001_large_capture.mlx` |
| `MLX-W7004` | `LinuxThreadOnBrix` | `tests/threads/w7004_spawn_brixos.mlx`, built with `--target=x86_64-brixos` |
| `MLX-W7005` | `AtomicWriteThroughConst` | `tests/threads/w7005_atomic_through_const.mlx` |

`-Werror` promotes every warning to an error without changing its code.

## A note on completeness

A handful of these codes (marked `—` above) don't yet have a fixture in the
guide's scope, or their fixture lives in the compiler-internals/self-hosting
suite rather than a single-feature test. Following this repository's own
rule ("the implementation must never silently invent behavior"), this guide
lists the code and its normative name from `codes.xml` without inventing a
usage example for it — check the corresponding `spec/00-language/*.xml`
chapter for the rule it enforces.
