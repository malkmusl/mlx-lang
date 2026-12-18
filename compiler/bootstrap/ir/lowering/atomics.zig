//! The atomic builtins' lowering (semantic/builtins/atomic_arguments.zig
//! checked the arguments): T is the first argument, the orders and the
//! operation are names in the source and become the codes the backend
//! reads, as in the self-hosted compiler's lowerAtomic (ir/lower.mlx).
const std = @import("std");
const Node = @import("../../syntax/ast.zig").Node;
const Inst = @import("../lir.zig").Inst;
const builtin = @import("../../semantic/builtin.zig");
const atomics = @import("../../semantic/builtins/atomics.zig");

pub fn lower(builder: anytype, node_idx: Node.Index, kind: builtin.Kind) std.mem.Allocator.Error!?Inst.Index {
    const node = builder.sema.ast_tree.nodes.get(node_idx);
    const extra_start = node.data.rhs;
    const count = builder.sema.ast_tree.extra_data[extra_start];
    if (count != atomics.arity(kind)) return null;
    const arguments = builder.sema.ast_tree.extra_data[extra_start + 1 .. extra_start + 1 + count];
    const result_type = builder.sema.node_types.get(node_idx) orelse return null;

    if (kind == .fence) {
        return try builder.emitInst(.{
            .opcode = .fence,
            .type_id = result_type,
            .data = .{ .fence = orderOf(builder, arguments[0]) },
        });
    }

    // T, which sema recorded on the type argument.
    const value_type = builder.sema.type_values.get(arguments[0]) orelse return null;
    const width = std.math.cast(u8, builder.sema.type_pool.sizeOf(value_type) catch return null) orelse return null;
    if (width != 1 and width != 2 and width != 4 and width != 8) return null;
    const signed = isSigned(builder, value_type);
    const address = try operand(builder, arguments[1]) orelse return null;

    switch (kind) {
        .atomicLoad => return try builder.emitInst(.{
            .opcode = .atomic_load,
            .type_id = value_type,
            .data = .{ .atomic_load = .{ .ptr = address, .width = width, .signed = signed, .order = orderOf(builder, arguments[2]) } },
        }),
        .atomicStore => {
            const value = try operand(builder, arguments[2]) orelse return null;
            return try builder.emitInst(.{
                .opcode = .atomic_store,
                .type_id = value_type,
                .data = .{ .atomic_store = .{ .ptr = address, .val = value, .width = width, .order = orderOf(builder, arguments[3]) } },
            });
        },
        .atomicRmw => {
            const value = try operand(builder, arguments[3]) orelse return null;
            const operation = atomics.opOf(nameText(builder, arguments[2])) orelse return null;
            return try builder.emitInst(.{
                .opcode = .atomic_rmw,
                .type_id = value_type,
                .data = .{ .atomic_rmw = .{
                    .ptr = address,
                    .val = value,
                    .width = width,
                    .op = operation,
                    .order = orderOf(builder, arguments[4]),
                    .signed = signed,
                } },
            });
        },
        .cmpxchgStrong, .cmpxchgWeak => {
            const expected = try operand(builder, arguments[2]) orelse return null;
            const replacement = try operand(builder, arguments[3]) orelse return null;
            return try builder.emitInst(.{
                .opcode = .cmpxchg,
                .type_id = result_type,
                .data = .{ .cmpxchg = .{
                    .ptr = address,
                    .expected = expected,
                    .new = replacement,
                    .width = width,
                    .flags = .{ .signed = signed, .weak = kind == .cmpxchgWeak },
                    .success = orderOf(builder, arguments[4]),
                    .failure = orderOf(builder, arguments[5]),
                } },
            });
        },
        else => return null,
    }
}

/// An operand's value; one the lowering cannot translate is an error at
/// its place (when nothing said so already), never an atomic dropped from
/// the program.
fn operand(builder: anytype, node_idx: Node.Index) std.mem.Allocator.Error!?Inst.Index {
    const errors_before = builder.sema.diags.error_count;
    if (try builder.lowerNode(node_idx)) |value| return value;
    if (builder.sema.diags.error_count == errors_before) try builder.refuse(node_idx, "Stage 0 cannot lower this operand of an atomic");
    return null;
}

fn isSigned(builder: anytype, type_id: u32) bool {
    return switch (builder.sema.type_pool.get(type_id).data) {
        .integer => |integer| integer.is_signed,
        .size_int => |integer| integer.is_signed,
        else => false,
    };
}

fn nameText(builder: anytype, node_idx: Node.Index) []const u8 {
    const node = builder.sema.ast_tree.nodes.get(node_idx);
    return builder.tokenText(node.main_token);
}

/// An order's code from its name (sema reported an unknown one).
fn orderOf(builder: anytype, node_idx: Node.Index) atomics.Order {
    return atomics.orderOf(nameText(builder, node_idx)) orelse .seq_cst;
}
