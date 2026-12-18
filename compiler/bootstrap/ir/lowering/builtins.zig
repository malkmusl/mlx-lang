const std = @import("std");
const operator_lowering = @import("operators.zig");
const Node = @import("../../syntax/ast.zig").Node;
const Inst = @import("../lir.zig").Inst;
const builtin = @import("../../semantic/builtin.zig");
const aggregate_lowering = @import("aggregate.zig");
const atomic_lowering = @import("atomics.zig");
const atomics = @import("../../semantic/builtins/atomics.zig");

pub fn lower(builder: anytype, node_idx: Node.Index) std.mem.Allocator.Error!?Inst.Index {
    const node = builder.sema.ast_tree.nodes.get(node_idx);
    if (builder.sema.dynamic_fields.get(node_idx)) |field| {
        return aggregate_lowering.lowerFieldResolved(builder, field.base_node, field.offset, field.type_id);
    }
    if (builder.sema.reflected_strings.get(node_idx)) |value| {
        const literal_id = try builder.lir.addStringLiteral(value);
        const result = try builder.emitInst(.{
            .opcode = .string_literal,
            .type_id = builder.sema.node_types.get(node_idx) orelse 0,
            .data = .{ .string_literal = literal_id },
        });
        const length_type = try builder.sema.type_pool.internSizeInt(false);
        const length = try builder.emitInst(.{
            .opcode = .const_i,
            .type_id = length_type,
            .data = .{ .const_i = value.len },
        });
        try builder.slice_lengths.put(result, length);
        return result;
    }
    if (builder.sema.const_values.get(node_idx)) |value| {
        return try builder.emitInst(.{
            .opcode = .const_i,
            .type_id = builder.sema.node_types.get(node_idx) orelse 0,
            .data = .{ .const_i = value },
        });
    }

    const name_token = builder.sema.ast_tree.tokens[node.data.lhs];
    const source = builder.sema.diags.source_manager.getFile(builder.sema.source_id).?.content;
    const kind = builtin.lookup(source[name_token.start..name_token.end]) orelse return null;
    if (atomics.isAtomic(kind)) return atomic_lowering.lower(builder, node_idx, kind);
    if (kind == .frameAddress) {
        return try builder.emitInst(.{
            .opcode = .frame_address,
            .type_id = builder.sema.node_types.get(node_idx) orelse 0,
            .data = .{ .frame_address = {} },
        });
    }
    const extra_start = node.data.rhs;
    const argument_count = builder.sema.ast_tree.extra_data[extra_start];
    const value_argument: ?u32 = switch (kind) {
        .move, .discardError, .intFromPtr, .intFromEnum => 0,
        .intCast,
        .floatCast,
        .floatFromInt,
        .intFromFloat,
        .ptrCast,
        .alignCast,
        .bitCast,
        .ptrFromInt,
        .enumFromInt,
        => 1,
        else => null,
    };
    if (kind == .tagOf and argument_count == 1) {
        const value_node = builder.sema.ast_tree.extra_data[extra_start + 1];
        const value_type = builder.sema.node_types.get(value_node) orelse return null;
        return if (builder.sema.type_pool.get(value_type).data == .@"union")
            aggregate_lowering.lowerTag(builder, value_node)
        else
            builder.lowerNode(value_node);
    }
    if (value_argument) |argument_index| {
        if (argument_index < argument_count) {
            const value_node = builder.sema.ast_tree.extra_data[extra_start + 1 + argument_index];
            const value = try builder.lowerNode(value_node) orelse return null;
            if (kind == .move) try builder.markMoved(value_node);
            const target_type = builder.sema.node_types.get(node_idx) orelse 0;
            const source_type = builder.sema.node_types.get(value_node) orelse 0;
            const converted = switch (kind) {
                .floatCast, .floatFromInt, .intFromFloat, .intCast => try builder.emitInst(.{
                    .opcode = .cast,
                    .type_id = target_type,
                    .data = .{ .cast = .{ .value = value, .source_type = source_type } },
                }),
                .bitCast, .ptrCast, .alignCast, .ptrFromInt, .enumFromInt => try builder.emitInst(.{
                    .opcode = .bitcast,
                    .type_id = target_type,
                    .data = .{ .bitcast = value },
                }),
                // A function's address is the usize a call goes to.
                .intFromPtr => if (builder.sema.type_pool.get(source_type).data == .function)
                    try builder.emitInst(.{
                        .opcode = .bitcast,
                        .type_id = target_type,
                        .data = .{ .bitcast = value },
                    })
                else
                    value,
                else => value,
            };
            // An integer cast keeps the value's low bits as the target holds
            // them (`@intCast(u32, -1)` is 0xFFFFFFFF, its register too).
            if (kind == .intCast and isInteger(builder, source_type) and isInteger(builder, target_type)) {
                return try operator_lowering.wrapToWidth(builder, converted, target_type);
            }
            // So does a bit cast between integers of one width and another
            // signedness: `@bitCast(u8, @intCast(i8, -8))` is 0xF8 in its
            // register (zero-extended), as a u8 is everywhere else; an i8
            // from a u8 is sign-extended.
            if (kind == .bitCast and isInteger(builder, source_type) and isInteger(builder, target_type)) {
                return try operator_lowering.wrapToWidth(builder, converted, target_type);
            }
            return converted;
        }
    }
    return null;
}

fn isInteger(builder: anytype, type_id: u32) bool {
    return switch (builder.sema.type_pool.get(type_id).data) {
        .integer, .size_int => true,
        else => false,
    };
}
