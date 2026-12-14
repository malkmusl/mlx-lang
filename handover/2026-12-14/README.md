# Work in progress, saved as patches (2026-12-14)

Applied to the tree since (unverified beyond a build and three QEMU
checks): the programs on the card, the card's work record with Pulsar's
GPU tab, and the card's start without a digit after the boot screen.
What is left here is not applied, and none of it is verified. Each
patch is the state of a piece of work when it was stopped.

| File | What | Against | State |
|---|---|---|---|
| wf7-direct.worktree.patch | the compositor's frames written into the picture on the card (no readback) | 6ec718017 | unfinished |
| bootstrap.patch | the Zig stage 0 compiler (mlx0) taught the language the compiler's sources use | 7089e95b0 | first round; ./mlx build bootstrap still fails. progress.md says where it stands, survey.md what is left |

6ec718017 and 7089e95b0 have the same tree. Apply with
`git apply --3way FILE` on a branch of its own, build, and run the
checks before anything goes further.

Not begun beyond its design: klogsave following the kernel log and the
compositor logs onto the brixfs volumes (compositor.NAME.log beside
boot.log, the boot before's kept, appended and synced every two seconds).
