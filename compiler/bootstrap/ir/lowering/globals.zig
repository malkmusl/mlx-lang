//! A module's variables, and its constants with a value at run time, live in
//! the program's static storage (.bss), not in a frame: a word, or a slice's
//! two, as a local's storage is. An aggregate also has its bytes there, and
//! its word holds their address, as a local aggregate's slot does. Each
//! module has an initializer that writes them; _start runs every imported
//! module's, then the root's, before main.

const std = @import("std");
const Node = @import("../../syntax/ast.zig").Node;
const Type = @import("../../semantic/type.zig").Type;
const Inst = @import("../lir.zig").Inst;
const slices = @import("slices.zig");

pub const Key = struct {
    /// The address of the Sema that analyzed the declaration's module.
    owner: usize,
    declaration: Node.Index,
};

pub const Slot = struct {
    /// The global holding the value (an aggregate's: the address of `bytes`).
    word: u32,
    /// An aggregate's own bytes.
    bytes: ?u32 = null,
};

/// The type of a module-level declaration that needs storage at run time,
/// or null: a type, a module, a value known at compile time, a function, an
/// extern, a declaration without a run-time value.
pub fn storageType(sema: anytype, declaration: Node.Index) ?Type.Id {
    const node = sema.ast_tree.nodes.get(declaration);
    if (node.tag != .var_decl and node.tag != .const_decl) return null;
    if (node.decl_flags.extern_decl) return null;
    if (sema.const_values.contains(declaration) or sema.type_values.contains(declaration) or sema.module_values.contains(declaration)) return null;
    const type_id = sema.node_types.get(declaration) orelse return null;
    switch (sema.type_pool.get(type_id).data) {
        .primitive => |primitive| switch (primitive) {
            .void_type, .noreturn_type, .type_type, .anytype_type, .comptime_int_type, .comptime_float_type, .null_type, .undefined_type => return null,
            else => {},
        },
        else => {},
    }
    return type_id;
}

pub fn isMemoryAggregate(sema: anytype, type_id: Type.Id) bool {
    return switch (sema.type_pool.get(type_id).data) {
        .array, .@"struct", .@"union", .tuple => true,
        else => false,
    };
}

/// The storage of `declaration` in the module `sema` analyzed, made on first
/// use (a module's functions may name another module's variables before that
/// module is lowered), or null when it has none.
pub fn slot(builder: anytype, sema: anytype, declaration: Node.Index) std.mem.Allocator.Error!?Slot {
    const key: Key = .{ .owner = @intFromPtr(sema), .declaration = declaration };
    if (builder.global_slots.get(key)) |existing| return existing;
    const type_id = storageType(sema, declaration) orelse return null;
    var result: Slot = .{ .word = undefined };
    if (isMemoryAggregate(sema, type_id)) {
        const size = sema.type_pool.sizeOf(type_id) catch return null;
        const alignment = sema.type_pool.alignOf(type_id) catch 8;
        result.bytes = try builder.lir.addGlobal(std.math.cast(u32, size) orelse return null, @intCast(@max(alignment, 8)));
    }
    result.word = try builder.lir.addGlobal(if (slices.isSlice(builder, type_id)) slices.storage_size else 8, 8);
    try builder.global_slots.put(key, result);
    return result;
}

/// The global storage `node_index` names, if it names a module's variable:
/// an identifier resolved to one of this module's, or a field of a module.
pub fn named(builder: anytype, node_index: Node.Index) std.mem.Allocator.Error!?Slot {
    const sema = builder.sema;
    switch (sema.ast_tree.nodes.get(node_index).tag) {
        .identifier => {
            const declaration = sema.resolved_decls.get(node_index) orelse return null;
            const key: Key = .{ .owner = @intFromPtr(sema), .declaration = declaration };
            return builder.global_slots.get(key);
        },
        .field_access => {
            const external = sema.external_decls.get(node_index) orelse return null;
            if (external.is_function or external.analysis_address == 0) return null;
            if (sema.const_values.contains(node_index)) return null;
            const SemaType = @TypeOf(sema.*);
            const owner: *SemaType = @ptrFromInt(external.analysis_address);
            // (An aggregate's constant is a declaration of its own kind.)
            if (!isModuleLevel(owner, external.declaration)) return null;
            return slot(builder, owner, external.declaration);
        },
        else => return null,
    }
}

fn isModuleLevel(sema: anytype, declaration: Node.Index) bool {
    const tree = &sema.ast_tree;
    const root = tree.nodes.get(tree.nodes.len - 1);
    for (tree.extra_data[root.data.lhs..root.data.rhs]) |child| {
        if (child == declaration) return true;
    }
    return false;
}

/// The address of the word of `global`, typed as the value it holds (as a
/// local's address is).
pub fn address(builder: anytype, global: u32, type_id: Type.Id) !Inst.Index {
    return builder.emitInst(.{ .opcode = .global_addr, .type_id = type_id, .data = .{ .global_addr = global } });
}

/// Writes the initial value of `declaration` (one of this module's, with
/// storage) into its storage. A variable left undefined keeps its zeroes.
pub fn initialize(builder: anytype, declaration: Node.Index) !void {
    const sema = builder.sema;
    const global = (try slot(builder, sema, declaration)) orelse return;
    const type_id = storageType(sema, declaration).?;
    const node = sema.ast_tree.nodes.get(declaration);
    const init_node = sema.ast_tree.extra_data[node.data.rhs + 1];
    const is_undefined = sema.ast_tree.nodes.get(init_node).tag == .undefined_literal;
    const word = try address(builder, global.word, type_id);
    if (global.bytes) |bytes| {
        const storage = try address(builder, bytes, type_id);
        if (!is_undefined) {
            const value = (try builder.lowerTyped(init_node, type_id)) orelse return;
            const size = sema.type_pool.sizeOf(type_id) catch return;
            _ = try builder.emitInst(.{
                .opcode = .memory_copy,
                .type_id = type_id,
                .data = .{ .memory_copy = .{ .destination = storage, .source = value, .size = @intCast(size) } },
            });
        }
        _ = try builder.emitInst(.{ .opcode = .store, .type_id = type_id, .data = .{ .store = .{ .ptr = word, .val = storage } } });
        return;
    }
    if (is_undefined) return;
    const value = (try builder.lowerTyped(init_node, type_id)) orelse return;
    try slices.storeValue(builder, word, value, type_id, declaration);
}
