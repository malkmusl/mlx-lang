# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (03:07 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `desk-rights.commits.patch` | `wt-desk-rights` | `c86dedf35` | 69 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `ld-memory.commits.patch` | `wt-ld-memory` | `c86dedf35` | 29 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow` | `c86dedf35` | 57 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `raw-wrap.commits.patch` | `wt-raw-wrap` | `c86dedf35` | 370 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `raw-wrap.patch` | `wt-raw-wrap` | `0cb9af3e9` | 22 |  |
| `voyager-card.commits.patch` | `wt-voyager-fast` | `c86dedf35` | 40 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `6a03b2e55` | 21 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `c86dedf35` | 116 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-dark.patch` | `wt-voyager-dark` | `b6c61c79b` | 8 |  |
| `voyager-load.commits.patch` | `wt-voyager-load` | `c86dedf35` | 163 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-load.patch` | `wt-voyager-load` | `4f6cc3e1c` | 22 |  |
