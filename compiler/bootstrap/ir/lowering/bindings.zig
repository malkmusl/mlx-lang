const std = @import("std");
const Node = @import("../../syntax/ast.zig").Node;
const Inst = @import("../lir.zig").Inst;
const slices = @import("slices.zig");
const globals = @import("globals.zig");

pub fn lower(builder: anytype, node_idx: Node.Index) std.mem.Allocator.Error!?Inst.Index {
    return switch (builder.sema.ast_tree.nodes.get(node_idx).tag) {
        .const_decl => lowerConst(builder, node_idx),
        .var_decl => lowerVar(builder, node_idx),
        .identifier => lowerIdentifier(builder, node_idx),
        else => unreachable,
    };
}

fn lowerConst(builder: anytype, node_idx: Node.Index) std.mem.Allocator.Error!?Inst.Index {
    const node = builder.sema.ast_tree.nodes.get(node_idx);
    const identifier_token_index = node.data.lhs;
    const expression_node = builder.sema.ast_tree.extra_data[node.data.rhs + 1];
    const type_id = builder.sema.node_types.get(node_idx) orelse 0;
    const declaration_type = builder.sema.type_pool.get(type_id);
    if (declaration_type.data == .primitive and declaration_type.data.primitive == .type_type) return null;

    const token = builder.sema.ast_tree.tokens[identifier_token_index];
    const source = builder.sema.diags.source_manager.getFile(builder.sema.source_id).?.content;
    const name = source[token.start..token.end];
    const expression = try ownedValue(builder, expression_node, (try builder.lowerTyped(expression_node, type_id)) orelse return null, type_id);
    const address = try slices.local(builder, identifier_token_index, type_id);

    try builder.var_addresses.put(name, address);
    try slices.storeValue(builder, address, expression, type_id, node_idx);
    try builder.pushAutoDrop(address, type_id, node_idx);
    return expression;
}

fn lowerVar(builder: anytype, node_idx: Node.Index) std.mem.Allocator.Error!?Inst.Index {
    const node = builder.sema.ast_tree.nodes.get(node_idx);
    const identifier_token_index = node.data.lhs;
    const init_node = builder.sema.ast_tree.extra_data[node.data.rhs + 1];
    const type_id = builder.sema.node_types.get(node_idx) orelse return null;
    const rhs = try ownedValue(builder, init_node, try builder.lowerTyped(init_node, type_id) orelse return null, type_id);

    const token = builder.sema.ast_tree.tokens[identifier_token_index];
    const source = builder.sema.diags.source_manager.getFile(builder.sema.source_id).?.content;
    const name = source[token.start..token.end];
    const address = try slices.local(builder, identifier_token_index, type_id);

    try builder.var_addresses.put(name, address);
    try slices.storeValue(builder, address, rhs, type_id, node_idx);
    try builder.pushAutoDrop(address, type_id, node_idx);
    return null;
}

/// An aggregate value is the address of its storage. A variable owns its
/// storage: initialized from a place (another variable, a field, an element,
/// what a pointer points to), it gets a copy, not the place's address. A
/// literal, a call's result and an undefined value are storage of their own.
fn ownedValue(builder: anytype, value_node: Node.Index, value: Inst.Index, type_id: u32) std.mem.Allocator.Error!Inst.Index {
    if (!builder.sema.type_pool.isAggregateValue(type_id)) return value;
    switch (builder.sema.ast_tree.nodes.get(value_node).tag) {
        .aggregate_literal, .array_literal, .tuple_literal, .undefined_literal, .call => return value,
        else => {},
    }
    return builder.emitInst(.{ .opcode = .aggregate_copy, .type_id = type_id, .data = .{ .aggregate_copy = value } });
}

fn lowerIdentifier(builder: anytype, node_idx: Node.Index) std.mem.Allocator.Error!?Inst.Index {
    const node = builder.sema.ast_tree.nodes.get(node_idx);
    const type_id = builder.sema.node_types.get(node_idx) orelse return null;
    // (A constant optional whose null is no niche of its payload, `?u8`,
    // is read from its storage: its folded value is 0 for null and for 0.)
    const token = builder.sema.ast_tree.tokens[node.main_token];
    const source = builder.sema.diags.source_manager.getFile(builder.sema.source_id).?.content;
    const name = source[token.start..token.end];
    if (builder.sema.const_values.get(node_idx)) |value| {
        if (!optionalWithPresence(builder, type_id)) {
            return try builder.emitInst(.{ .opcode = .const_i, .type_id = type_id, .data = .{ .const_i = value } });
        }
        // A module's constant: its initializer, as the optional.
        if (!builder.var_addresses.contains(name)) {
            const declaration = builder.sema.resolved_decls.get(node_idx) orelse null;
            if (declaration != null and declaration.? < builder.sema.ast_tree.nodes.len and
                builder.sema.ast_tree.nodes.get(declaration.?).tag == .const_decl)
            {
                const initializer = builder.sema.ast_tree.extra_data[builder.sema.ast_tree.nodes.get(declaration.?).data.rhs + 1];
                return builder.lowerTyped(initializer, type_id);
            }
            try builder.refuse(node_idx, "Stage 0 cannot lower this constant optional");
            return null;
        }
    }
    const type_data = builder.sema.type_pool.types.items[type_id];

    const resolved = builder.sema.resolved_decls.get(node_idx);
    const namesFunctionDeclaration = if (resolved) |declaration_index|
        builder.sema.ast_tree.nodes.get(declaration_index).tag == .fn_decl
    else
        false;
    if (type_data.data == .function and namesFunctionDeclaration) {
        // A method named in its own aggregate (`none()` inside the struct)
        // is the method's symbol, not a module function's.
        const symbol_name = if (builder.sema.methodForDeclaration(resolved.?)) |method| method.qualified_name else name;
        const symbol = try builder.lir.internModuleSymbol(builder.sema.module_id orelse 0, symbol_name);
        return try builder.emitInst(.{
            .opcode = .func_sym,
            .type_id = type_id,
            .data = .{ .func_sym = symbol },
        });
    }

    if (try globals.named(builder, node_idx)) |global| {
        return try slices.loadValue(builder, try globals.address(builder, global.word, type_id), type_id);
    }
    const address = builder.var_addresses.get(name) orelse return null;
    return try slices.loadValue(builder, address, type_id);
}

/// An optional with a presence byte (optionals.zig): `?u8`, `?Point`.
fn optionalWithPresence(builder: anytype, type_id: u32) bool {
    return builder.sema.type_pool.taggedOptionalChild(type_id) != null or
        builder.sema.type_pool.optionalAggregateChild(type_id) != null;
}
