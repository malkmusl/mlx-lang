# mlx0 bootstrap compiler

Implement in Zig. Linux x86_64 first. `mlx0` exists only to bootstrap the canonical Mlx compiler. Keep dependencies minimal and follow `spec/` exactly.

Suggested Zig modules:

```text
source.zig
lexer.zig
newline.zig
token.zig
parser.zig
ast.zig
types.zig
sema.zig
comptime.zig
lir.zig
x86_64.zig
regalloc.zig
elf64.zig
link.zig
main.zig
```

## Building the compiler

mlx0 builds the self-hosted compiler, `compiler/selfhost/main.mlx`, into
mlx1, and the chain from mlx1 reaches the fixed point
(`compiler/selfhost/README.md`, "Bootstrapping"):

    ./mlx build bootstrap          # zig-out/bin/mlx0, mlx-lsp and mlx1
    tools/check_bootstrap.sh       # mlx0's tests, mlx1, the chain

`tests/mlx0` holds a small program for each thing mlx0 learned on the
way; each exits 13, built by mlx0 and by the canonical compiler
(`mlx-out/bin/compiler/mlx4 --quiet FILE -o OUT`), and
`tools/check_bootstrap.sh` runs them. A program mlx0 builds names its
functions in `.symtab` (`path:name`), so std.crash's report of a crash
in mlx1 names the frames. `--max-errors=N` (or `MLX0_MAX_ERRORS`; 0 for
none) sets how many errors mlx0 reports before it stops.

## Language server

mlx-lsp is the bootstrap Language Server Protocol implementation. Build it
with build.mlx's bootstrap group (zig builds it, again only when a Zig
source changed):

    ./mlx build mlx-lsp-zig
    ./zig-out/bin/mlx-lsp

An editor starts the binary over stdio; do not run it through a terminal
wrapper that writes non-protocol text to stdout. The current server supports
full-document synchronization, lexer/parser/sema diagnostics, completion,
document symbols, hover, and go-to-definition for open Mlx documents.
