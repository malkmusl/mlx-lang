# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (04:41 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `ld-memory.commits.patch` | `wt-ld-memory` | `ef5bbe55e` | 45 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.commits.patch` | `wt-overflow` | `ef5bbe55e` | 172 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `overflow.patch` | `wt-overflow` | `cabbd95cc` | 1 |  |
| `raw-wrap.commits.patch` | `wt-raw-enforce` | `ef5bbe55e` | 409 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `raw-wrap.patch` | `wt-raw-enforce` | `8e035eaf9` | 1 |  |
| `voyager-card.commits.patch` | `wt-voyager-fast` | `ef5bbe55e` | 54 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-card.patch` | `wt-voyager-fast` | `d5357ccad` | 22 |  |
| `voyager-dark.commits.patch` | `wt-voyager-dark` | `ef5bbe55e` | 144 | commits of this lane not merged yet (their merge conflicts): `git am` |
| `voyager-load.commits.patch` | `wt-voyager-load` | `ef5bbe55e` | 216 | commits of this lane not merged yet (their merge conflicts): `git am` |
