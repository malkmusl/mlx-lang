//! The `builtin` module (spec/05-build/targets.xml): the target a program
//! is compiled for, as Mlx source the loader parses like any module, so
//! comptime code asks it (`if comptime builtin.os == builtin.Os.brixos`)
//! and the branch for another target is pruned. The text is the selfhost
//! compiler's (compiler/selfhost/driver/builtin.mlx) for mlx0's one
//! target, x86_64 Linux, unoptimized.

const std = @import("std");

pub const Options = struct {
    runtime_safety: bool = true,
};

const head =
    \\// The target the program is compiled for (written by the compiler from
    \\// --target).
    \\pub const Os = enum(u8) { linux, android, freebsd, windows, brixos, freestanding }
    \\pub const Arch = enum(u8) { x86_64, aarch64 }
    \\pub const Endian = enum(u8) { little, big }
    \\pub const endian: Endian = Endian.little
    \\pub const pointer_bits: usize = 64
    \\
;

pub fn text(allocator: std.mem.Allocator, options: Options) ![]u8 {
    return std.fmt.allocPrint(allocator,
        \\{s}pub const os: Os = Os.linux
        \\pub const arch: Arch = Arch.x86_64
        \\// -O0 to -O3.
        \\pub const optimization_level: usize = 0
        \\pub const runtime_safety: bool = {s}
        \\
    , .{ head, if (options.runtime_safety) "true" else "false" });
}

test "the builtin module names x86_64 Linux" {
    const allocator = std.testing.allocator;
    const source = try text(allocator, .{ .runtime_safety = false });
    defer allocator.free(source);
    try std.testing.expect(std.mem.indexOf(u8, source, "pub const os: Os = Os.linux\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, source, "pub const runtime_safety: bool = false\n") != null);
}
