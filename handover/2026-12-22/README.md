# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (03:38 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `desk-rights.commits.patch` | `wt-desk-rights` | `de2e007a3` | 89 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `ld-memory.commits.patch` | `wt-ld-memory` | `de2e007a3` | 29 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow` | `de2e007a3` | 78 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow` | `99ddfde0d` | 75 |  |
| `raw-wrap.commits.patch` | `wt-raw-wrap` | `de2e007a3` | 392 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.commits.patch` | `wt-voyager-fast` | `de2e007a3` | 47 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `ff54d3570` | 17 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `de2e007a3` | 128 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `3da60ca70` | 10 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `de2e007a3` | 179 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-load.patch` | `wt-voyager-load` | `749d1ff3b` | 29 |  |
