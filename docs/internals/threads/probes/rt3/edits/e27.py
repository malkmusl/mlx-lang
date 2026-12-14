from ed import Doc
d = Doc('SMART-RUNTIME.md')
d.rep("""`system_info`'s pending items go back to 0; **the discard** (10, C1): A
  discards a page and writes a mark into it as soon as the call returns,
  B on another processor writes the same page all along: after the call
  returned no write of either is ever lost;""",
"""`system_info`'s pending items go back to 0; **a drop in place** (10, C1
  and F2; the critic's `fixedmap.mlx`): A maps a page anew at its exact
  address (flag 1) and writes a mark into it as soon as the call returns,
  B on another processor writes the same page all along: after the call
  returned no write of either is ever lost, 10^5 rounds; the same with A
  lowering and raising the break through the Linux layer;""")
d.rep("""lose no wake; **drops in place** (10, F2; `fixedmap.mlx`): A maps one
  page anew at its exact address (flag 1) and hands it to B, which wrote
  it all along on another processor: no write B makes after A's call
  returned is lost, 10^5 rounds; the same with A lowering and raising the
  break through the Linux layer; **fetch once** (10, F3;""",
"""lose no wake; **fetch once** (10, F3;""")
d.save()
