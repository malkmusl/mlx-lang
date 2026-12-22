# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (19:38 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `a37f5a47c` | 63 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `gates-g3.patch` | `wt-gates-g3` | `e5e1b997a` | 7 | gate G3 follow-up |
| `gates-g4a.commits.patch` | `wt-gates-g4a` | `a37f5a47c` | 73 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `gates-g4a.patch` | `wt-gates-g4a` | `5df03638f` | 1 | gate G4 follow-up |
| `gpu.patch` | `wt-gpu` | `a518300ba` | 12 | GPU performance: the item being built |
| `scroll-review.commits.patch` | `wt-scroll-review` | `a37f5a47c` | 3 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-k6.patch` | `wt-threads-k6` | `6ca505a8d` | 14 | Smart Threads K6: the descriptor table |
| `threads-kernel.patch` | `wt-threads-kernel` | `68ca064f6` | 6 | Smart Threads step 18 (K3): the part not yet committed |
| `threads-l4.patch` | `wt-threads-l4` | `f95c424d5` | 2 | Smart Threads step 17 (L4), head start |
| `unpack.patch` | `wt-unpack` | `ebc6634bf` | 20 | brixOS: packed boot-archive files unpacked piece by piece |
