from ed import Doc
d = Doc('SMART-RUNTIME.md')
d.rep("""`mmapAt` adds the middle again, `process.mlx:568-571`; a discard a tiny""",
"""`mmapAt` adds the middle again, `process.mlx:568, 573`; a discard a tiny""")
d.rep("""  workload**, `tests/threads/single_speed.mlx` (2,000 allocations and
  frees in each size class, 2,000 lock and once passes, 200 turns, 200
  small file reads: about a million instructions), whose count is compared
  operation by operation against 8.1's budget on every host.""",
"""  workload**, `tests/threads/single_speed.mlx` (2,000 allocations and
  frees in each size class, 200 of a block above 32 KiB, 2,000 lock and
  once passes, 200 turns, 200 small file reads, 200 passes of sql's
  mutex: about a million instructions), whose count is compared
  operation by operation against 8.1's budget on every host.""")
d.save()
