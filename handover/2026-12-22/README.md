# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (19:07 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `67cb825da` | 32 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `cc-hunt.patch` | `wt-cc-hunt` | `92ede5640` | 3 | mlx-cc and mlx4 miscompiles found by comparing with g++: the fix being built |
| `gates-g2.patch` | `wt-gates-g2` | `f050a5a19` | 9 | gate G2 follow-up |
| `gates-g3.patch` | `wt-gates-g3` | `8aa813ece` | 7 | gate G3 follow-up |
| `gates-g4a.commits.patch` | `wt-gates-g4a` | `67cb825da` | 17 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `gates-g4a.patch` | `wt-gates-g4a` | `59c62b257` | 9 | gate G4 follow-up |
| `gpu.patch` | `wt-gpu` | `ebc6634bf` | 13 | GPU performance: the item being built |
| `items.patch` | `wt-items` | `32dd43332` | 4 | open items: the launcher lists only apps that can start (TLS intermediates and the crash report's build id are committed) |
| `scroll-review.patch` | `wt-scroll-review` | `3bcfa7be0` | 1 | the mouse wheel's review |
| `threads-k6.patch` | `wt-threads-k6` | `6ca505a8d` | 12 | Smart Threads K6: the descriptor table |
| `threads-kernel.patch` | `wt-threads-kernel` | `d1ea55bc8` | 3 | Smart Threads step 18 (K3): the part not yet committed |
| `threads-l4.patch` | `wt-threads-l4` | `ebc6634bf` | 19 | Smart Threads step 17 (L4), head start |
| `unpack.patch` | `wt-unpack` | `ebc6634bf` | 20 | brixOS: packed boot-archive files unpacked piece by piece |
