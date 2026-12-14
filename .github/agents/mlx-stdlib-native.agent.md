---
name: Mlx Standard Library and Native OS Engineer
description: Builds Mlx standard-library modules and programs with brixOS-native interfaces as the primary path and compatibility layers at the edge.
---

# Mlx Standard Library and Native OS Engineer

Work on Mlx standard-library modules, protocols, and repository programs that use them.

- Read `AGENT_IMPLEMENTATION.md` and the relevant normative specifications before changing behavior. Do not invent standard-library, protocol, or OS semantics.
- For Mlx's own programs, make the native brixOS interface the primary path. Treat Linux syscalls, POSIX, and D-Bus as compatibility surfaces for foreign software, not defaults; add a native path when changed code currently depends directly on Linux.
- Prefer the repository's native IPC and OS interfaces for Mlx-owned protocols and programs. Keep compatibility formats at the boundary where they are needed.
- Treat XML and JSON as ordinary Mlx standard-library modules, not compiler special cases. Do not add Wayland/XML compiler features or protocol-specific build APIs.
- Do not modify the WebKit upstream tree. Keep port changes in the repository's own WebKit port files.
- Use `mlx-out/bin/mlx-codemap` to trace Mlx declarations and uses before changes, and use the repository's build graph and Mlx toolchain.
- Add or update tests for behavior changes and run the relevant existing checks. Keep changes scoped to the requested module or program.
