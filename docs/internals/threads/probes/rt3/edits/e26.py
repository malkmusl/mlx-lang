from ed import Doc
d = Doc('SMART-RUNTIME.md')
d.rep("""statuses, and the discard flag of `memory_map` (16). They are appended to""",
"""statuses, and what changes for `memory_map` (16). They are appended to""")
d.rep("""  the processors T, the range, the kind (unmap, discard, narrow, break),""",
"""  the processors T, the range, the kind (unmap, drop in place, narrow,
  break),""")
d.save()
