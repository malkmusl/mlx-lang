const std = @import("std");
const Node = @import("../../syntax/ast.zig").Node;
const Type = @import("../../semantic/type.zig").Type;
const Inst = @import("../lir.zig").Inst;

pub fn lower(builder: anytype, node_idx: Node.Index) std.mem.Allocator.Error!?Inst.Index {
    const node = builder.sema.ast_tree.nodes.get(node_idx);
    var expression = if (node.data.rhs == std.math.maxInt(u32))
        null
    else
        try builder.lowerTyped(node.data.rhs, builder.current_return_type.?);
    const return_type = builder.current_return_type.?;
    const expression_type = if (expression != null) builder.sema.type_pool.get(builder.sema.node_types.get(node.data.rhs).?) else null;
    const is_error_union = expression_type != null and expression_type.?.data == .error_union;
    const is_error_value = expression_type != null and expression_type.?.data == .error_set;
    // An aggregate is returned as the address of its bytes: the value
    // `return p` gives is p's as the return is reached, so a defer that
    // writes p (`defer p.x = 99`) runs on a copy's original.
    if (expression != null and !is_error_value and !is_error_union and isMemoryAggregate(builder, return_type) and hasCleanups(builder)) {
        expression = try builder.emitInst(.{ .opcode = .aggregate_copy, .type_id = return_type, .data = .{ .aggregate_copy = expression.? } });
    }
    try builder.emitCleanups(0, is_error_value);
    if (is_error_value) {
        _ = try builder.emitInst(.{ .opcode = .ret_error, .type_id = return_type, .data = .{ .ret_error = expression.? } });
    } else if (is_error_union and isSliceErrorUnion(builder, return_type)) {
        const length = try lengthOf(builder, expression.?, node.data.rhs) orelse return null;
        _ = try builder.emitInst(.{
            .opcode = .ret_error_union_slice,
            .type_id = return_type,
            .data = .{ .ret_error_union_slice = .{ .source = expression.?, .len = length } },
        });
    } else if (is_error_union) {
        _ = try builder.emitInst(.{ .opcode = .ret_error_union, .type_id = return_type, .data = .{ .ret_error_union = expression.? } });
    } else if (expression != null and isSliceErrorUnion(builder, return_type)) {
        // A slice where a `![]T` is returned succeeds with it: its pointer
        // and its length (a plain `ret` kept the pointer alone).
        const length = try lengthOf(builder, expression.?, node.data.rhs) orelse return null;
        _ = try builder.emitInst(.{
            .opcode = .ret_error_slice,
            .type_id = return_type,
            .data = .{ .ret_error_slice = .{ .ptr = expression.?, .len = length } },
        });
    } else if (expression != null and isSlice(builder, return_type)) {
        const length = try lengthOf(builder, expression.?, node.data.rhs) orelse return null;
        _ = try builder.emitInst(.{
            .opcode = .ret_slice,
            .type_id = return_type,
            .data = .{ .ret_slice = .{ .ptr = expression.?, .len = length } },
        });
    } else {
        _ = try builder.emitInst(.{ .opcode = .ret, .type_id = return_type, .data = .{ .ret = expression } });
    }
    return null;
}

/// A returned slice's length; one the lowering does not know is an error
/// at the value, not a return left out of the function.
fn lengthOf(builder: anytype, value: Inst.Index, node_index: Node.Index) !?Inst.Index {
    if (builder.slice_lengths.get(value)) |length| return length;
    try builder.refuse(node_index, "Stage 0 cannot lower this slice value: its length is not known here");
    return null;
}

fn isMemoryAggregate(builder: anytype, type_id: Type.Id) bool {
    return switch (builder.sema.type_pool.get(type_id).data) {
        .array, .@"struct", .@"union", .tuple => true,
        else => false,
    };
}

/// Whether leaving the function runs anything: a defer or an automatic
/// drop.
fn hasCleanups(builder: anytype) bool {
    for (builder.cleanup_stack.items) |cleanup| switch (cleanup) {
        .explicit => |entry| if (!entry.error_only) return true,
        .auto_drop => return true,
    };
    return false;
}

fn isSlice(builder: anytype, type_id: Type.Id) bool {
    const ty = builder.sema.type_pool.get(type_id);
    return ty.data == .pointer and ty.data.pointer.size == .Slice;
}

fn isSliceErrorUnion(builder: anytype, type_id: Type.Id) bool {
    const ty = builder.sema.type_pool.get(type_id);
    if (ty.data != .error_union) return false;
    const payload = builder.sema.type_pool.get(ty.data.error_union.payload);
    return payload.data == .pointer and payload.data.pointer.size == .Slice;
}
