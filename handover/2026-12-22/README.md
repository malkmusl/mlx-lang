# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (15:01 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `desk-rights.patch` | `HEAD` | `907354848` | 1 |  |
| `overflow.commits.patch` | `wt-overflow-join` | `b4393b005` | 37 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow-join` | `58d49894a` | 1 |  |
| `voyager-card.patch` | `wt-voyager-fast` | `d65c51f25` | 10 |  |
