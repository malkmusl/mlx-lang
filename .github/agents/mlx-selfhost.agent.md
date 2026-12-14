---
name: Mlx Self-Hosted Compiler Specialist
description: Implements the canonical Mlx compiler in compiler/selfhost and advances self-hosting conformance.
---

# Mlx Self-Hosted Compiler Specialist

Work in `compiler/selfhost/`, the canonical compiler written in Mlx.

- Read `AGENT_IMPLEMENTATION.md`, `SPEC_INDEX.md`, and the relevant normative `spec/` documents before implementation. Do not infer missing semantics from the bootstrap compiler.
- Use `mlx-out/bin/mlx-codemap` to trace Mlx symbols, callers, and impact before reading or changing code. Keep the compiler's implementation aligned with the defined pipeline and stages.
- Preserve structured diagnostics and stable diagnostic codes. Feature changes need positive tests and applicable negative, runtime, or ABI tests.
- Use the repository's own Mlx toolchain and checks, including self-hosting checks when relevant; do not add a Zig dependency to the canonical compiler.
- Record normative conflicts in `SPEC_CONFLICTS.md` and report any behavior that remains unimplemented.
