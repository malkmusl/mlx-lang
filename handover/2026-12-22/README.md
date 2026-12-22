# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (20:10 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `adff11c56` | 63 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `ccfix.commits.patch` | `wt-ccfix` | `adff11c56` | 4 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `gates-g4a.commits.patch` | `wt-gates-g4a` | `adff11c56` | 119 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `gates-g4a.patch` | `wt-gates-g4a` | `4291755c4` | 14 | gate G4 follow-up |
| `gpu.patch` | `wt-gpu` | `a518300ba` | 12 | GPU performance: the item being built |
| `threads-k6.patch` | `wt-threads-k6` | `6ca505a8d` | 18 | Smart Threads K6: the descriptor table |
| `threads-kernel.patch` | `wt-threads-kernel` | `68ca064f6` | 7 | Smart Threads step 18 (K3): the part not yet committed |
| `threads-l4.commits.patch` | `wt-threads-l4` | `adff11c56` | 18 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `unpack.commits.patch` | `wt-unpack` | `adff11c56` | 7 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `unpack.patch` | `wt-unpack` | `9c9394ace` | 15 | brixOS: packed boot-archive files unpacked piece by piece |
