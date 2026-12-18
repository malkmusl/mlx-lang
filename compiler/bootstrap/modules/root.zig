//! Module graph, import resolution and package lookup live here.

pub const resolver = @import("resolver.zig");
pub const loader = @import("loader.zig");
pub const namespace = @import("namespace.zig");
pub const builtin_module = @import("builtin_module.zig");
