G2's runnable approximations: ownership without classes, on this tree's
mlx4 (worktree gates-g2, base 988ffb08b). `./run.sh FILE.mlx [-O0|-O2]`
builds into the scratch directory under nice -n 15 and runs each program
under a 60-second bound (each ran in well under a second). Results, at
-O0 and at -O2 alike:

k1_paramalias.mlx         exits 3   K1 still holds as merged: a by-value aggregate
                                    parameter follows a write to the global and to the
                                    slice it came from. K1's copy is still needed.
k1_constcopy.mlx          exits 0   `const local = cfg` is a real copy at -O0 and -O2:
                                    K1's way back holds today (a fixture keeps it).
const_atomic_fold.mlx     exits 1   a `const` local written by an atomic through `&c`
                                    is not folded today: the shape K5's "declare it
                                    `const`" needs works; L3 needs a fixture so that
                                    it stays so for @shared places (finding F9).
byvalue_owner_return.mlx  exits 173 finding F1: the by-value owner is dropped at the
                                    callee's return, before the caller reads the
                                    address the callee returned.
byvalue_guard_return.mlx  exits 13  finding F1, the lock form: the caller writes
                                    through the guard's data with the lock released.
row5_lexical_extent.mlx   exits 173 finding F2 as a sequence: the owner is dropped
                                    inside the scope after the block that declared the
                                    captured view, before the "task" reads it.

Added by the check of the preparation (the same script, the same bound;
each run finished in well under a second; -O0 and -O2 alike):

for_operand_mutated.mlx   exits 173 finding G1: the view a `for` takes in its head
                                    is held by no binding; the body changes the owner
                                    and the next iteration reads the old block.
index_borrow_then_mutable exits 173 finding G2: a view and a mutable use of its owner
                                    in one index expression (not an argument list).
k1_other_aggregates.mlx   exits 2   finding G3: a by-value tuple parameter is the
                                    caller's storage, as a struct is; an optional is
                                    copied (bit 1 clear). K1 names structs and arrays.
const_from_global.mlx     exits 0   row 7's premise holds today: `const a = global`,
                                    `= arr[1]` and `= p.*` are copies, not names of
                                    the source's storage.
generic_double_move.mlx   exits 2   finding G4: a second `@move` of a by-value
                                    parameter inside a generic function is accepted
                                    and the value is dropped twice.
generic_double_move_plain refused   the same in a function that is not generic:
                                    MLX-E6001 "value moved here" (build fails, rc 7).

Added by the follow-up (G4 as a defect of the compiler as merged; the
same script with G2_SCRATCH set to the follow-up's scratch directory;
each run well under a second; -O0 and -O2 alike; the same results with
the step 14 compiler as built in worktree threads-lang, 2ef2dc259):

generic_double_move.mlx           exits 2   (rerun) a second @move of a by-value parameter
                                            in a generic function: one value dropped twice.
generic_use_after_move.mlx        exits 99  a generic function reads its parameter after
                                            moving it into a callee that dropped it: 99 is
                                            what the deinit wrote (a read of a dropped value).
generic_use_after_move_plain.mlx  refused   the same, not generic: MLX-E6001 (rc 7).
generic_method_double_move.mlx    exits 2   a method with a `comptime T` parameter on a type
                                            that is not generic: the same double drop.
generic_type_method_double_move   refused   a method of a generic type, Holder(T): analyzed
                                            per instance today, MLX-E6001 (rc 7).
generic_copy_owner.mlx            exits 3   a generic function called with an owner type
                                            copies its parameter twice (`const a = x`): three
                                            drops of one value.
generic_copy_owner_plain.mlx      refused   the same, not generic: MLX-E6002 (rc 7).

Added by the adversarial check of the follow-up (the same script with
G2_SCRATCH set to its own scratch directory; -O0 and -O2 alike; the
G4 programs above rerun with the same results):

assign_target_then_mutable.mlx    exits 7   G2's sentence ("one full expression": an
                                            argument list, a literal, an index, the operands
                                            of an operator) does not name an assignment: the
                                            target's address into a view is taken first, the
                                            right side reallocates, the store lands in the
                                            old block.
for_pointer_capture_local_array   exits 99  G1's sentence makes a statement's captures borrow
                                            bindings only when the operand is a borrow;
                                            `for *x in boxes` over a local array of owners
                                            takes `&boxes[i]`, the body moves the array, and
                                            the capture reads a dropped element's block.
l3/undefined_depth.mlx            builds    (with threads-l3's own mlx4, dd59aa7fd) step 16's
                                            `undefinedFault` stops at 12 levels and answers
                                            "no fault": a pointer to a sealed type 14 arrays
                                            deep may be `undefined` (3 levels: MLX-E7010).
comptime_value_double_move.mlx    exits 2   G4 reaches further than generic types: `isGeneric`
                                            is true for any `comptime` parameter, so a function
                                            whose types are concrete (`x: Owner`) and whose one
                                            generic part is `comptime n: usize` is not checked
                                            either: one value dropped twice.
