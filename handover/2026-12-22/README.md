# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (00:46 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `cc-hunt.commits.patch` | `wt-cc-hunt` | `484ef34ad` | 324 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.commits.patch` | `wt-desk-rights` | `484ef34ad` | 13 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `desk-rights.patch` | `wt-desk-rights` | `df340afdd` | 11 |  |
| `gates-g4a.commits.patch` | `wt-gates-g4a` | `484ef34ad` | 140 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow` | `484ef34ad` | 21 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow` | `b2b37c3c3` | 7 |  |
| `raw-wrap.commits.patch` | `wt-raw-wrap` | `484ef34ad` | 145 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `raw-wrap.patch` | `wt-raw-wrap` | `79a9dbc0d` | 98 |  |
| `threads-s2.patch` | `wt-threads-s2` | `249ebc24e` | 2 | Smart Threads step 19 (S2), head start |
| `voyager-card.commits.patch` | `wt-voyager-fast` | `484ef34ad` | 382 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `a80644d8d` | 11 |  |
