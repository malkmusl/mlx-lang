from ed import Doc
d = Doc('SMART-RUNTIME.md')
d.rep("""86 globals whether it is made safe and wrapped (68) or left unwrapped,
   so that a thread entry that reaches it is refused (18).""",
"""86 globals whether it is made safe and wrapped (69) or left unwrapped,
   so that a thread entry that reaches it is refused (17).""")
d.rep("- **made safe and wrapped (68):**", "- **made safe and wrapped (69):**")
d.rep("- **left unwrapped (18):**", "- **left unwrapped (17):**")
d.rep("""| `diagnostics.mlx` | 10 frame-timeline globals (62) | **left** | nothing: the timeline belongs to the thread that draws. A task or a Safe Thread that reaches `diagnostics`' frame functions is E7008; a renderer on a Safe Thread waits for a timeline a thread (not planned) |""",
"""| `diagnostics.mlx` | `gpuMemory` | wrapped | set once by compare-exchange; the record behind it under its own lock (`gpuLock`, `diagnostics.mlx:453-471`), which already waits through `pages.sleepOn` |
| `diagnostics.mlx` | the 9 frame-timeline globals (62 sites with `gpuMemory`'s) | **left** | nothing: the timeline belongs to the thread that draws. A task or a Safe Thread that reaches `diagnostics`' frame functions is E7008; a renderer on a Safe Thread waits for a timeline a thread (not planned) |""")
d.rep("""`tinypage_allocator.mlx:140-156`, `debug_allocator.mlx:142-158`,
  `diagnostics.mlx:455-471`).""",
"""`tinypage_allocator.mlx:141-156`, `debug_allocator.mlx:143-158`,
  `diagnostics.mlx:453-471`).""")
d.rep("""**Four are in the closure** (the heap, the
tiny pages, the debug allocator, diagnostics' log): they keep their own""",
"""**Four are in the closure** (the heap, the
tiny pages, the debug allocator, diagnostics' GPU record): they keep their own""")
d.save()
