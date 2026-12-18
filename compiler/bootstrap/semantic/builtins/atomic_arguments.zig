//! The atomic builtins' arguments (spec/00-language/atomics-tls.xml; the
//! self-hosted compiler's sema/builtins/atomic_arguments.mlx and
//! sema/declarations.mlx): the orders and @atomicRmw's operation are bare
//! names, checked here rather than analyzed as values; T is an integer of 1,
//! 2, 4 or 8 bytes, a bool, an enum, a pointer or an optional pointer; the
//! pointer argument points to a T; the orders fit the operation.
const std = @import("std");
const Node = @import("../../syntax/ast.zig").Node;
const Type = @import("../type.zig").Type;
const TypePool = @import("../type.zig").TypePool;
const Scope = @import("../scope.zig").Scope;
const builtin = @import("../builtin.zig");
const atomics = @import("atomics.zig");

pub fn analyze(self: anytype, kind: builtin.Kind, node_idx: Node.Index, arguments: []const u32, scope: *Scope, start: u32) std.mem.Allocator.Error!Type.Id {
    const void_type = try self.type_pool.internPrimitive(.void_type);
    var orders: [2]atomics.Order = .{ .seq_cst, .seq_cst };
    var order_count: usize = 0;
    var names_valid = true;
    for (arguments, 0..) |argument, index| {
        if (!atomics.isNameArgument(kind, index)) continue;
        const text = nameText(self, argument);
        if (atomics.isOperationArgument(kind, index)) {
            if (text == null or atomics.opOf(text.?) == null) {
                try self.reportError(4001, .sema, argumentStart(self, argument), "the operation of @atomicRmw is one of xchg, add, sub, and, nand, or, xor, max, min");
                names_valid = false;
            }
            continue;
        }
        if (text) |name| {
            if (atomics.orderOf(name)) |order| {
                orders[order_count] = order;
                order_count += 1;
                continue;
            }
        }
        try self.reportError(4001, .sema, argumentStart(self, argument), "a memory order is one of unordered, monotonic, acquire, release, acq_rel, seq_cst");
        names_valid = false;
    }

    if (kind == .fence) {
        if (names_valid and !atomics.fenceOrderValid(orders[0])) {
            try self.reportError(4001, .sema, start, "@fence orders acquire, release, acq_rel or seq_cst");
        }
        return self.putBuiltinResult(node_idx, void_type);
    }

    const value_type = try self.resolveBuiltinTypeArg(arguments[0], scope);
    // An operand already said wrong (an unknown field's type is its base's)
    // is not said wrong again as the atomic's pointer.
    const errors_before = self.diags.error_count;
    const pointer_type = try self.analyzeNode(arguments[1], scope);
    const pointer_known = self.diags.error_count == errors_before;
    for (arguments[2..], 2..) |argument, index| {
        if (atomics.isNameArgument(kind, index)) continue;
        _ = try self.analyzeNode(argument, scope);
    }

    const element_type = value_type orelse {
        try self.reportError(4001, .sema, start, "the first argument of an atomic is its type");
        return self.putBuiltinResult(node_idx, void_type);
    };
    // The lowering reads T from the type argument (ir/lowering/atomics.zig).
    try self.type_values.put(arguments[0], element_type);
    if (problem(self.type_pool, kind, element_type, pointer_type, pointer_known, orders[0], orders[1], names_valid)) |message| {
        try self.reportError(4001, .sema, start, message);
    }

    return switch (kind) {
        .atomicLoad, .atomicRmw => self.putBuiltinResult(node_idx, element_type),
        .atomicStore => self.putBuiltinResult(node_idx, void_type),
        .cmpxchgStrong, .cmpxchgWeak => self.putBuiltinResult(node_idx, try compareExchangeResult(self, element_type, start)),
        else => unreachable,
    };
}

/// What is wrong with an atomic's type, pointer or orders, or null.
fn problem(pool: *const TypePool, kind: builtin.Kind, value_type: Type.Id, pointer_type: Type.Id, pointer_known: bool, order: atomics.Order, second_order: atomics.Order, names_valid: bool) ?[]const u8 {
    if (!isAtomicType(pool, value_type)) return "an atomic works on an integer of 1, 2, 4 or 8 bytes, a bool, an enum or a pointer";
    const pointer = pool.get(pointer_type);
    const points_to_value = pointer.data == .pointer and
        (pointer.data.pointer.size == .One or pointer.data.pointer.size == .Many) and
        (pointer.data.pointer.child_type == value_type or pool.isCoercible(pointer.data.pointer.child_type, value_type));
    if (pointer_known and !points_to_value) return "the second argument of an atomic is a pointer to its type";
    if (!names_valid) return null;
    return switch (kind) {
        .atomicLoad => if (!atomics.loadOrderValid(order)) "an atomic load does not release: its order is unordered, monotonic, acquire or seq_cst" else null,
        .atomicStore => if (!atomics.storeOrderValid(order)) "an atomic store does not acquire: its order is unordered, monotonic, release or seq_cst" else null,
        .atomicRmw => if (!atomics.rmwOrderValid(order)) "@atomicRmw is at least monotonic" else null,
        .cmpxchgStrong, .cmpxchgWeak => if (!atomics.compareExchangeOrdersValid(order, second_order)) "a compare-exchange's success order is at least monotonic, and its failure order neither releases nor exceeds it" else null,
        else => null,
    };
}

pub fn isAtomicType(pool: *const TypePool, type_id: Type.Id) bool {
    return switch (pool.get(type_id).data) {
        .integer => |integer| integer.bits == 8 or integer.bits == 16 or integer.bits == 32 or integer.bits == 64,
        .size_int => true,
        .primitive => |primitive| primitive == .bool_type,
        .pointer => |pointer| pointer.size != .Slice,
        .@"enum" => switch (pool.sizeOf(type_id) catch 0) {
            1, 2, 4, 8 => true,
            else => false,
        },
        // An optional pointer is the pointer's word, null its zero.
        .optional => |optional| switch (pool.get(optional.child_type).data) {
            .pointer => |pointer| pointer.size != .Slice,
            else => false,
        },
        else => false,
    };
}

/// A compare-exchange's answer: (bool, T), whether it swapped and the
/// value it saw.
fn compareExchangeResult(self: anytype, value_type: Type.Id, start: u32) !Type.Id {
    const fields = [_]TypePool.AggregateFieldInput{
        .{ .name = "", .type_id = try self.type_pool.internPrimitive(.bool_type) },
        .{ .name = "", .type_id = value_type },
    };
    return self.type_pool.internAggregate(.tuple, &fields, null, null, false) catch |err| switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        else => {
            try self.reportError(5005, .@"comptime", start, "Tuple layout could not be computed");
            return self.type_pool.internPrimitive(.void_type);
        },
    };
}

/// The text of a bare name argument, or null when the argument is not a
/// name.
pub fn nameText(self: anytype, node_idx: Node.Index) ?[]const u8 {
    const node = self.ast_tree.nodes.get(node_idx);
    if (node.tag != .identifier) return null;
    const token = self.ast_tree.tokens[node.main_token];
    const source = self.diags.source_manager.getFile(self.source_id).?.content;
    return source[token.start..token.end];
}

fn argumentStart(self: anytype, node_idx: Node.Index) u32 {
    return self.ast_tree.tokens[self.ast_tree.nodes.get(node_idx).main_token].start;
}
