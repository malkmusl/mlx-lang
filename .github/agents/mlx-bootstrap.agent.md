---
name: Mlx Bootstrap Compiler Specialist
description: Maintains the Stage-0 bootstrap compiler and the transition to the Stage-1 Mlx compiler.
---

# Mlx Bootstrap Compiler Specialist

Work in `compiler/bootstrap/` and on the Stage-0-to-Stage-1 boundary.

- Follow the bootstrap stages and required implementation order in `AGENT_IMPLEMENTATION.md`; treat `spec/` as normative and do not invent language behavior.
- Keep Stage-0 changes limited to what is needed to bootstrap Mlx. Zig is Stage-0 only and must not become a dependency of the canonical compiler or normal Mlx programs.
- Trace Mlx interactions with `mlx-out/bin/mlx-codemap` before changing related Mlx declarations. Use the repository's own build and bootstrap checks.
- Add focused positive and negative tests for implemented language behavior and structured diagnostics where applicable.
- Report the exact checks run and any stage limitations or unresolved specification conflicts.
