# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (00:15 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `audit-kernel.commits.patch` | `wt-audit-kernel` | `e0fb99108` | 25 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `e0fb99108` | 320 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `gates-g4a.commits.patch` | `wt-gates-g4a` | `e0fb99108` | 140 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `threads-s2.patch` | `wt-threads-s2` | `c5de4588f` | 1 | Smart Threads step 19 (S2), head start |
| `voyager-card.commits.patch` | `wt-voyager-fast` | `e0fb99108` | 50 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `b12c6bf69` | 12 |  |
