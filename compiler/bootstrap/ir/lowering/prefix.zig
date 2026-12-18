const Node = @import("../../syntax/ast.zig").Node;
const Inst = @import("../lir.zig").Inst;
const lvalue = @import("lvalue.zig");

pub fn lower(builder: anytype, node_index: Node.Index) !?Inst.Index {
    const node = builder.sema.ast_tree.nodes.get(node_index);
    const operator = builder.sema.ast_tree.tokens[node.main_token].tag;
    return switch (operator) {
        .keyword_try => lowerTry(builder, node_index),
        .keyword_comptime => builder.lowerNode(node.data.lhs),
        .ampersand => lowerAddressOf(builder, node_index),
        .bang => lowerLogicalNot(builder, node_index),
        .minus => lowerNegate(builder, node_index),
        .tilde => lowerComplement(builder, node_index),
        else => null,
    };
}

fn lowerTry(builder: anytype, node_index: Node.Index) !?Inst.Index {
    const node = builder.sema.ast_tree.nodes.get(node_index);
    const operand = try builder.lowerNode(node.data.lhs) orelse return null;
    const bool_type = try builder.sema.type_pool.internPrimitive(.bool_type);
    const error_test = try builder.emitInst(.{
        .opcode = .error_test,
        .type_id = bool_type,
        .data = .{ .error_test = operand },
    });
    const error_block = try builder.newBlock();
    const success_block = try builder.newBlock();
    _ = try builder.emitInst(.{
        .opcode = .condbr,
        .type_id = 0,
        .data = .{ .condbr = .{ .cond = error_test, .true_dest = error_block, .false_dest = success_block } },
    });

    builder.current_block = error_block;
    try builder.emitCleanups(0, true);
    _ = try builder.emitInst(.{
        .opcode = .ret_error,
        .type_id = builder.current_return_type.?,
        .data = .{ .ret_error = error_test },
    });

    builder.current_block = success_block;
    const result = try builder.emitInst(.{
        .opcode = .error_payload,
        .type_id = builder.sema.node_types.get(node_index) orelse 0,
        .data = .{ .error_payload = operand },
    });
    if (builder.slice_lengths.get(operand)) |length| try builder.slice_lengths.put(result, length);
    return result;
}

fn lowerAddressOf(builder: anytype, node_index: Node.Index) !?Inst.Index {
    const node = builder.sema.ast_tree.nodes.get(node_index);
    const operand_type = builder.sema.node_types.get(node.data.lhs) orelse return null;
    if (isAggregate(builder, operand_type)) return builder.lowerNode(node.data.lhs);
    const address = try lvalue.lowerAddress(builder, node.data.lhs) orelse return null;
    // A local's storage address carries the local's type (an f64 for
    // `var held: f64`); the value of `&held` is a pointer, passed in an
    // integer register, not in xmm0.
    const pointer_type = builder.sema.node_types.get(node_index) orelse return address;
    if (builder.lir.insts.items[address].type_id == pointer_type) return address;
    return try builder.emitInst(.{ .opcode = .bitcast, .type_id = pointer_type, .data = .{ .bitcast = address } });
}

fn isAggregate(builder: anytype, type_id: u32) bool {
    return switch (builder.sema.type_pool.get(type_id).data) {
        .array, .@"struct", .@"union", .tuple => true,
        else => false,
    };
}

fn lowerLogicalNot(builder: anytype, node_index: Node.Index) !?Inst.Index {
    const node = builder.sema.ast_tree.nodes.get(node_index);
    const operand = try builder.lowerNode(node.data.lhs) orelse return null;
    const result_type = builder.sema.node_types.get(node_index) orelse return null;
    const zero = try builder.emitInst(.{ .opcode = .const_i, .type_id = result_type, .data = .{ .const_i = 0 } });
    const result = try builder.emitInst(.{
        .opcode = .icmp,
        .type_id = result_type,
        .data = .{ .icmp = .{ .predicate = .eq, .lhs = operand, .rhs = zero } },
    });
    return result;
}

fn lowerNegate(builder: anytype, node_index: Node.Index) !?Inst.Index {
    const node = builder.sema.ast_tree.nodes.get(node_index);
    const operand = try builder.lowerNode(node.data.lhs) orelse return null;
    const result_type = builder.sema.node_types.get(node_index) orelse return null;
    const literal = builder.lir.insts.items[operand];
    if (literal.opcode == .const_f) {
        // A negative literal is a literal (its width is the reader's).
        return try builder.emitInst(.{ .opcode = .const_f, .type_id = literal.type_id, .data = .{ .const_f = -literal.data.const_f } });
    }
    const value_type = builder.sema.type_pool.get(result_type);
    if (value_type.data == .primitive and (value_type.data.primitive == .f32_type or value_type.data.primitive == .f64_type)) {
        // A float's negation flips its sign bit (IEEE 754): -(0.0) is -0.0,
        // which 0.0 - x is not. (A float's bits are its register's.)
        const sign: u64 = if (value_type.data.primitive == .f32_type) 0x8000_0000 else 0x8000_0000_0000_0000;
        const mask = try builder.emitInst(.{ .opcode = .const_i, .type_id = result_type, .data = .{ .const_i = sign } });
        return try builder.emitInst(.{ .opcode = .bit_xor, .type_id = result_type, .data = .{ .bit_xor = .{ .lhs = operand, .rhs = mask } } });
    }
    const zero = try builder.emitInst(.{ .opcode = .const_i, .type_id = result_type, .data = .{ .const_i = 0 } });
    const result = try builder.emitInst(.{ .opcode = .sub, .type_id = result_type, .data = .{ .sub = .{ .lhs = zero, .rhs = operand } } });
    return result;
}

fn lowerComplement(builder: anytype, node_index: Node.Index) !?Inst.Index {
    const node = builder.sema.ast_tree.nodes.get(node_index);
    const operand = try builder.lowerNode(node.data.lhs) orelse return null;
    const result_type = builder.sema.node_types.get(node_index) orelse return null;
    const mask = try builder.emitInst(.{ .opcode = .const_i, .type_id = result_type, .data = .{ .const_i = ~@as(u64, 0) } });
    const result = try builder.emitInst(.{ .opcode = .bit_xor, .type_id = result_type, .data = .{ .bit_xor = .{ .lhs = operand, .rhs = mask } } });
    return result;
}
