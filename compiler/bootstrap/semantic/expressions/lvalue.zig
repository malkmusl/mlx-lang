const Node = @import("../../syntax/ast.zig").Node;
const Scope = @import("../scope.zig").Scope;
const Type = @import("../type.zig").Type;

pub fn validateMutable(sema: anytype, node_index: Node.Index, scope: *Scope, operator_start: u32) !Type.Id {
    return validateMutableWithState(sema, node_index, scope, operator_start, false);
}

pub fn validateReinitialization(sema: anytype, node_index: Node.Index, scope: *Scope, operator_start: u32) !Type.Id {
    return validateMutableWithState(sema, node_index, scope, operator_start, true);
}

fn validateMutableWithState(sema: anytype, node_index: Node.Index, scope: *Scope, operator_start: u32, allow_moved: bool) !Type.Id {
    const node = sema.ast_tree.nodes.get(node_index);
    const type_id = if (allow_moved and node.tag == .identifier) blk: {
        const token = sema.ast_tree.tokens[node.main_token];
        const source = sema.diags.source_manager.getFile(sema.source_id).?.content;
        const symbol = scope.get(source[token.start..token.end]) orelse break :blk try sema.analyzeNode(node_index, scope);
        try sema.node_types.put(node_index, symbol.type_id);
        // (Lowering finds a module's variable by its declaration.)
        try sema.resolved_decls.put(node_index, symbol.decl_node);
        break :blk symbol.type_id;
    } else try sema.analyzeNode(node_index, scope);
    if (!isAddressable(sema, node_index)) {
        try sema.reportError(4015, .sema, operator_start, "Assignment target is not addressable storage");
        return type_id;
    }
    if (isConstStorage(sema, node_index, scope)) {
        try sema.reportError(4015, .sema, operator_start, "Cannot assign to const storage");
    }
    return type_id;
}

/// `_` as an assignment's target: `_ = value` works the value out and drops it.
pub fn isDiscard(sema: anytype, node_index: Node.Index) bool {
    const node = sema.ast_tree.nodes.get(node_index);
    if (node.tag != .identifier) return false;
    const token = sema.ast_tree.tokens[node.main_token];
    const source = sema.diags.source_manager.getFile(sema.source_id).?.content;
    return token.end - token.start == 1 and source[token.start] == '_';
}

pub fn isAddressable(sema: anytype, node_index: Node.Index) bool {
    const node = sema.ast_tree.nodes.get(node_index);
    return switch (node.tag) {
        .identifier, .field_access, .array_access => true,
        .unary_op => sema.ast_tree.tokens[node.main_token].tag == .dot_asterisk,
        else => false,
    };
}

pub fn isConstStorage(sema: anytype, node_index: Node.Index, scope: *Scope) bool {
    const node = sema.ast_tree.nodes.get(node_index);
    return switch (node.tag) {
        .identifier => blk: {
            const token = sema.ast_tree.tokens[node.main_token];
            const source = sema.diags.source_manager.getFile(sema.source_id).?.content;
            break :blk if (scope.get(source[token.start..token.end])) |symbol| symbol.is_const else true;
        },
        .field_access => blk: {
            // A module's declaration: its variables are storage to assign.
            if (sema.external_decls.get(node_index)) |external| {
                if (external.is_function or external.analysis_address == 0) break :blk true;
                const SemaType = @TypeOf(sema.*);
                const owner: *const SemaType = @ptrFromInt(external.analysis_address);
                break :blk owner.ast_tree.nodes.get(external.declaration).tag != .var_decl;
            }
            break :blk isConstStorage(sema, node.data.lhs, scope);
        },
        .array_access => blk: {
            const container_id = sema.node_types.get(node.data.lhs) orelse break :blk true;
            const container = sema.type_pool.get(container_id);
            // A const binding containing a mutable pointer does not make the
            // pointee const. Arrays, in contrast, inherit their binding's
            // mutability because the storage is the binding itself.
            if (container.data == .pointer) break :blk container.data.pointer.is_const;
            break :blk isConstStorage(sema, node.data.lhs, scope);
        },
        .unary_op => blk: {
            const pointer_id = sema.node_types.get(node.data.lhs) orelse break :blk true;
            const pointer = sema.type_pool.get(pointer_id);
            break :blk pointer.data != .pointer or pointer.data.pointer.is_const;
        },
        else => true,
    };
}
