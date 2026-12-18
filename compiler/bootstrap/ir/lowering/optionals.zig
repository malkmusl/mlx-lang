//! Optionals whose null is not a niche of their payload: `?u32`, `?f64`,
//! `?bool` (TypePool.taggedOptionalChild) and `?Point`, `?[4]u8`
//! (TypePool.optionalAggregateChild). In storage each is the payload's bytes
//! and then a presence byte, 1 or 0 (at 1 for a `?u8`, at 8 for a
//! `?usize`), as the selfhost compiler lays them out (TypePool.bitSizeOf).
//!
//! A tagged scalar one is two words as a value: the payload instruction,
//! with its presence beside it in `slice_lengths` (slices.zig stores and
//! loads both). An optional aggregate is an aggregate: the address of its
//! bytes, the presence byte among them.

const Node = @import("../../syntax/ast.zig").Node;
const Type = @import("../../semantic/type.zig").Type;
const Inst = @import("../lir.zig").Inst;

/// The address of the presence byte of an optional at `address` whose
/// payload is `child`: right after the payload's bytes.
pub fn presenceAddress(builder: anytype, address: Inst.Index, child: Type.Id) !Inst.Index {
    const offset_type = try builder.sema.type_pool.internSizeInt(false);
    const byte = try builder.sema.type_pool.internInt(false, 8);
    const size = builder.sema.type_pool.sizeOf(child) catch 8;
    const offset = try builder.emitInst(.{ .opcode = .const_i, .type_id = offset_type, .data = .{ .const_i = size } });
    return builder.emitInst(.{
        .opcode = .gep,
        .type_id = try builder.sema.type_pool.internPtr(byte, false),
        .data = .{ .gep = .{ .base = address, .index = offset, .stride = 1 } },
    });
}

/// The presence (1 or 0, a byte) of `value`, an optional of `type_id` held
/// as above; null with an error at `node_index` when it is not known here.
pub fn presence(builder: anytype, value: Inst.Index, type_id: Type.Id, node_index: Node.Index) !?Inst.Index {
    if (builder.sema.type_pool.optionalAggregateChild(type_id)) |child| {
        return try builder.emitInst(.{
            .opcode = .load,
            .type_id = try builder.sema.type_pool.internInt(false, 8),
            .data = .{ .load = .{ .ptr = try presenceAddress(builder, value, child) } },
        });
    }
    return builder.slice_lengths.get(value) orelse {
        try builder.refuse(node_index, "Stage 0 cannot lower this optional value: whether it is null is not known here");
        return null;
    };
}

/// `node_index` lowered where an optional aggregate of `type_id` (payload
/// `child`) is wanted: null is storage with presence 0, a value of the
/// payload's type is a copy of its bytes with presence 1, an optional is
/// itself.
pub fn lowerAggregate(builder: anytype, node_index: Node.Index, type_id: Type.Id, child: Type.Id) !?Inst.Index {
    const is_null = builder.sema.ast_tree.nodes.get(node_index).tag == .null_literal;
    if (!is_null) {
        const node_type = builder.sema.node_types.get(node_index) orelse return null;
        if (builder.sema.type_pool.get(node_type).data == .optional) return builder.lowerNode(node_index);
    }
    const size = builder.sema.type_pool.sizeOf(type_id) catch {
        try builder.refuse(node_index, "Stage 0 cannot lower an optional of a type without a layout");
        return null;
    };
    const payload_size = builder.sema.type_pool.sizeOf(child) catch 0;
    const payload = if (is_null) null else try builder.lowerTyped(node_index, child) orelse return null;
    const storage = try builder.emitInst(.{
        .opcode = .alloca,
        .type_id = type_id,
        .data = .{ .alloca = .{
            .id = builder.nextSyntheticLocal(),
            .size = @intCast(@max(size, 1)),
            .alignment = @intCast(builder.sema.type_pool.alignOf(type_id) catch 8),
        } },
    });
    if (payload) |bytes| {
        _ = try builder.emitInst(.{
            .opcode = .memory_copy,
            .type_id = child,
            .data = .{ .memory_copy = .{ .destination = storage, .source = bytes, .size = @intCast(payload_size) } },
        });
    }
    const byte = try builder.sema.type_pool.internInt(false, 8);
    const flag = try builder.emitInst(.{ .opcode = .const_i, .type_id = byte, .data = .{ .const_i = @intFromBool(payload != null) } });
    _ = try builder.emitInst(.{
        .opcode = .store,
        .type_id = byte,
        .data = .{ .store = .{ .ptr = try presenceAddress(builder, storage, child), .val = flag } },
    });
    return storage;
}
