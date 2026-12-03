from ed import Doc
d = Doc('SMART-RUNTIME.md')
d.rep("""| `crit2/park.mlx`, `park_rescan.mlx` (the critic's) |""",
"""| `rt3/eachreset.mlx` (round 3) | The critic's F7 with today's compiler: a body that leaves 1 KiB in the arena a run, 4 million runs. The fill word put back after every run: exits 13. Put back once a chunk of 1,250,000 runs (round 2's static grain for 10^7 items and no worker): the arena's bounds check traps (the process ends by SIGILL). Once a chunk of 19,231 (64 workers): exits 13. So with the reset a chunk the same program ends or traps by the number of workers |
| `crit2/park.mlx`, `park_rescan.mlx` (the critic's) |""")
d.rep("""| F7 | `parallel_for` over 10^7 items whose body leaves 1 KiB each: 19 MiB a chunk with 64 workers, 1.25 GiB and a failed arena check with none | **safe**: the fill word goes back after every run of the body (IF 9.6; 2.3) |""",
"""| F7 | `parallel_for` over 10^7 items whose body leaves 1 KiB each: 19 MiB a chunk with 64 workers, 1.25 GiB and a failed arena check with none | **safe**: the fill word goes back after every run of the body (IF 9.6; 2.3; probe `rt3/eachreset.mlx`) |""")
d.save()
