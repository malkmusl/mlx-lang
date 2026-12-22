# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (21:40 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-toolchain.commits.patch` | `wt-audit-toolchain` | `3634c3ae6` | 27 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `3634c3ae6` | 285 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `gates-g4a.commits.patch` | `wt-gates-g4a` | `3634c3ae6` | 140 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `items.patch` | `wt-items` | `00f77f1aa` | 3 | open items: the launcher lists only apps that can start (TLS intermediates and the crash report's build id are committed) |
| `scroll-review.commits.patch` | `wt-scroll-review` | `3634c3ae6` | 5 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-kernel.patch` | `wt-threads-kernel` | `a3397ff0b` | 1 | Smart Threads step 18 (K3): the part not yet committed |
| `threads-l4.patch` | `wt-threads-l4` | `386386e79` | 18 | Smart Threads step 17 (L4), head start |
| `threads-s2.commits.patch` | `wt-threads-s2` | `3634c3ae6` | 52 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-s2.patch` | `wt-threads-s2` | `00a74272b` | 60 | Smart Threads step 19 (S2), head start |
| `unpack.patch` | `wt-unpack` | `c43788899` | 2 | brixOS: packed boot-archive files unpacked piece by piece |
