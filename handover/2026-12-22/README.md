# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (06:13 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `db20043ba` | 11 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow` | `db20043ba` | 179 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow` | `5eadf655f` | 32 |  |
| `raw-wrap.commits.patch` | `wt-raw-enforce` | `db20043ba` | 432 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.commits.patch` | `wt-voyager-fast` | `db20043ba` | 80 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `5a6f99eba` | 10 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `db20043ba` | 157 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `38afa14ea` | 7 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `db20043ba` | 230 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-load.patch` | `wt-voyager-load` | `110194296` | 8 |  |
