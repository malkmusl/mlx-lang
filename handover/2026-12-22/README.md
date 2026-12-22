# Work in progress on 2026-12-22, as patches

Each file here is what one lane of work had changed but not yet committed
when this snapshot was taken (15:31 UTC). The lanes' commits themselves are
merged into this branch; these patches are only the unfinished remainder,
kept so that nothing is lost if the session that runs the lanes ends.
A patch is half-written work: it may not build. Each applies with
`git apply` on the commit named beside it (a commit of this branch's
history). This directory goes when the lanes have committed their work.

| Patch | Branch of the lane | On commit | Files | What it is |
|---|---|---|---|---|
| `cc-hunt.patch` | `wt-cc-hunt` | `95e9b716a` | 3 | mlx-cc and mlx4 miscompiles found by comparing with g++: the fix being built |
| `gates-g2.patch` | `wt-gates-g2` | `6195aa52d` | 1 | gate G2 follow-up |
| `gates-g3.patch` | `wt-gates-g3` | `36f2e24dd` | 2 | gate G3 follow-up |
| `items.patch` | `wt-items` | `e25c0cd8d` | 3 | open items: the launcher lists only apps that can start (TLS intermediates and the crash report's build id are committed) |
| `threads-kernel.patch` | `wt-threads-kernel` | `8048aecd4` | 22 | Smart Threads step 18 (K3): the part not yet committed |
| `threads-l1.patch` | `wt-threads-l1` | `883c04ec4` | 2 | Smart Threads step 15 (L1), head start |
| `threads-lang.patch` | `wt-threads-lang` | `2ef2dc259` | 3 | Smart Threads step 14 (L0): what its review is changing |
