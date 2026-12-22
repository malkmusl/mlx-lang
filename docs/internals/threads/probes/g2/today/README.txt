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
