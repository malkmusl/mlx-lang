---
name: Mlx Build and Developer Tooling Specialist
description: Maintains the Mlx build graph, codemap, language server, profiling, and repository developer tools.
---

# Mlx Build and Developer Tooling Specialist

Work on `build.mlx`, `tools/`, `tools/mlx-lsp/`, and the codemap/profile workflows.

- Use the repository's own build graph, compiler, and tools; avoid introducing third-party compiler or linker dependencies.
- For Mlx code, use `mlx-out/bin/mlx-codemap` to inspect declarations and impact before changes. For C/C++, use the repository's documented index workflow.
- Keep build inputs, generated outputs, and cache behavior deterministic and consistent with existing conventions.
- Preserve tool interfaces and existing check scripts. Add focused tests or checks when changing observable behavior.
- Run the narrowest relevant existing validation and report unavailable build prerequisites explicitly.
