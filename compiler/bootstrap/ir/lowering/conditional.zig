const Node = @import("../../syntax/ast.zig").Node;
const Inst = @import("../lir.zig").Inst;
const slices = @import("slices.zig");

pub fn lower(builder: anytype, node_index: Node.Index) !?Inst.Index {
    const node = builder.sema.ast_tree.nodes.get(node_index);
    const start = node.data.lhs;
    const condition_node = builder.sema.ast_tree.extra_data[start];
    const has_else = node.data.rhs > start + 2;
    if (builder.sema.const_values.get(condition_node)) |condition| {
        const type_id = builder.sema.node_types.get(node_index) orelse 0;
        if (condition != 0) return branchValue(builder, builder.sema.ast_tree.extra_data[start + 1], type_id);
        if (has_else) return branchValue(builder, builder.sema.ast_tree.extra_data[start + 2], type_id);
        return null;
    }

    const condition = try builder.lowerNode(condition_node) orelse return null;
    const then_block = try builder.newBlock();
    const else_block = try builder.newBlock();
    const merge_block = try builder.newBlock();
    const result_type = builder.sema.node_types.get(node_index) orelse 0;
    const result_address = if (has_else and builder.hasRuntimeValuePublic(result_type))
        try slices.local(builder, 0xc000_0000 | node_index, result_type)
    else
        null;
    _ = try builder.emitInst(.{
        .opcode = .condbr,
        .type_id = 0,
        .data = .{ .condbr = .{ .cond = condition, .true_dest = then_block, .false_dest = if (has_else) else_block else merge_block } },
    });

    builder.current_block = then_block;
    const then_value = try branchValue(builder, builder.sema.ast_tree.extra_data[start + 1], result_type);
    if (!builder.currentBlockTerminatedPublic()) {
        if (result_address) |address| if (then_value) |value| {
            try slices.storeValue(builder, address, value, result_type, builder.sema.ast_tree.extra_data[start + 1]);
        };
        _ = try builder.emitInst(.{ .opcode = .br, .type_id = 0, .data = .{ .br = .{ .dest = merge_block } } });
    }

    if (has_else) {
        builder.current_block = else_block;
        const else_value = try branchValue(builder, builder.sema.ast_tree.extra_data[start + 2], result_type);
        if (!builder.currentBlockTerminatedPublic()) {
            if (result_address) |address| if (else_value) |value| {
                try slices.storeValue(builder, address, value, result_type, builder.sema.ast_tree.extra_data[start + 2]);
            };
            _ = try builder.emitInst(.{ .opcode = .br, .type_id = 0, .data = .{ .br = .{ .dest = merge_block } } });
        }
    }

    builder.current_block = merge_block;
    if (result_address) |address| return try slices.loadValue(builder, address, result_type);
    return null;
}

/// A branch's value; where the result is an optional whose null is no
/// niche (`?u32`, `?Point`: optionals.zig), as one
/// (null, or a value with its presence: LirBuilder.lowerTyped), and where
/// it is an f32 or f64, with the bits of that type (the literal of `if c
/// { 1.0 } else { x }` with an f32 x was stored as the low half of an
/// f64: 0.0).
pub fn branchValue(builder: anytype, branch: Node.Index, result_type: u32) !?Inst.Index {
    if (builder.sema.type_pool.taggedOptionalChild(result_type) != null or
        builder.sema.type_pool.optionalAggregateChild(result_type) != null or
        builder.sema.type_pool.get(result_type).isFloat()) return builder.lowerTyped(branch, result_type);
    return builder.lowerNode(branch);
}
