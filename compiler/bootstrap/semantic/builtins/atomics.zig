//! The atomic builtins' names and rules (spec/00-language/atomics-tls.xml),
//! as the self-hosted compiler has them (compiler/selfhost/sema/builtins/
//! atomics.mlx): the memory orders and the read-modify-write operations are
//! written as bare names (`seq_cst`, `add`), not as values, so semantic
//! analysis and the lowering read them from the source and share the codes
//! here.
//!
//!   @atomicLoad(T, pointer, order) -> T
//!   @atomicStore(T, pointer, value, order) -> void
//!   @atomicRmw(T, pointer, op, value, order) -> T          (the old value)
//!   @cmpxchgStrong(T, pointer, expected, new, success, failure) -> (bool, T)
//!   @cmpxchgWeak(T, pointer, expected, new, success, failure) -> (bool, T)
//!   @fence(order) -> void
//!
//! T is an integer of 1, 2, 4 or 8 bytes, a bool, an enum, a pointer or an
//! optional pointer; `pointer` points to a T. A compare-exchange answers
//! whether it swapped and the value it saw (the expected one when it did).
const std = @import("std");
const builtin = @import("../builtin.zig");

/// The orders, weakest first.
pub const Order = enum(u8) {
    unordered,
    monotonic,
    acquire,
    release,
    acq_rel,
    seq_cst,
};

/// The read-modify-write operations; max and min follow T's signedness.
pub const Op = enum(u8) {
    xchg,
    add,
    sub,
    @"and",
    nand,
    @"or",
    xor,
    max,
    min,
};

pub fn isAtomic(kind: builtin.Kind) bool {
    return switch (kind) {
        .atomicLoad, .atomicStore, .atomicRmw, .cmpxchgStrong, .cmpxchgWeak, .fence => true,
        else => false,
    };
}

pub fn isCompareExchange(kind: builtin.Kind) bool {
    return kind == .cmpxchgStrong or kind == .cmpxchgWeak;
}

/// How many arguments each takes.
pub fn arity(kind: builtin.Kind) u8 {
    return switch (kind) {
        .atomicLoad => 3,
        .atomicStore => 4,
        .atomicRmw => 5,
        .cmpxchgStrong, .cmpxchgWeak => 6,
        else => 1,
    };
}

/// Whether argument `index` is a name (an order, or @atomicRmw's operation)
/// rather than a value.
pub fn isNameArgument(kind: builtin.Kind, index: usize) bool {
    return switch (kind) {
        .atomicLoad => index == 2,
        .atomicStore => index == 3,
        .atomicRmw => index == 2 or index == 4,
        .cmpxchgStrong, .cmpxchgWeak => index == 4 or index == 5,
        .fence => index == 0,
        else => false,
    };
}

/// Whether argument `index` names @atomicRmw's operation.
pub fn isOperationArgument(kind: builtin.Kind, index: usize) bool {
    return kind == .atomicRmw and index == 2;
}

pub fn orderOf(name: []const u8) ?Order {
    return std.meta.stringToEnum(Order, name);
}

pub fn opOf(name: []const u8) ?Op {
    return std.meta.stringToEnum(Op, name);
}

/// A load does not release, a store does not acquire, a fence orders
/// something, a read-modify-write is at least monotonic, and a
/// compare-exchange's failure order neither releases nor exceeds its
/// success order (the C11 rules).
pub fn loadOrderValid(order: Order) bool {
    return order != .release and order != .acq_rel;
}

pub fn storeOrderValid(order: Order) bool {
    return order != .acquire and order != .acq_rel;
}

pub fn rmwOrderValid(order: Order) bool {
    return order != .unordered;
}

pub fn fenceOrderValid(order: Order) bool {
    return @intFromEnum(order) >= @intFromEnum(Order.acquire);
}

pub fn compareExchangeOrdersValid(success: Order, failure: Order) bool {
    if (success == .unordered) return false;
    if (failure == .unordered or failure == .release or failure == .acq_rel) return false;
    return @intFromEnum(failure) <= @intFromEnum(success);
}

test "atomic names" {
    try std.testing.expectEqual(Order.seq_cst, orderOf("seq_cst").?);
    try std.testing.expectEqual(Op.@"or", opOf("or").?);
    try std.testing.expect(orderOf("add") == null);
    try std.testing.expect(opOf("acquire") == null);
    try std.testing.expect(compareExchangeOrdersValid(.acquire, .acquire));
    try std.testing.expect(!compareExchangeOrdersValid(.acquire, .seq_cst));
    try std.testing.expect(!compareExchangeOrdersValid(.acq_rel, .release));
    try std.testing.expect(!fenceOrderValid(.monotonic));
    try std.testing.expect(isNameArgument(.atomicRmw, 2) and isNameArgument(.atomicRmw, 4));
}
