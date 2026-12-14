//! A slice is two words: a pointer and a length.
//!
//! As a value in the LIR it is the pointer instruction, with the instruction
//! that computes its length beside it in `slice_lengths`. In storage (a
//! variable, a parameter, a field, an element, what a pointer points to, the
//! result of an `if`, a `match` or a loop) it is 16 bytes: the pointer at 0,
//! the length at 8. Every store writes both words and every load reads both,
//! so a slice variable assigned in a branch or a loop has the length of the
//! value it holds at run time.

const Node = @import("../../syntax/ast.zig").Node;
const Type = @import("../../semantic/type.zig").Type;
const Inst = @import("../lir.zig").Inst;

pub const storage_size: u32 = 16;
pub const length_offset: u64 = 8;

pub fn isSlice(builder: anytype, type_id: Type.Id) bool {
    const value_type = builder.sema.type_pool.get(type_id);
    return value_type.data == .pointer and value_type.data.pointer.size == .Slice;
}

/// The address of local storage `id` for one value of `type_id`: a word, or
/// the two words of a slice.
pub fn local(builder: anytype, id: u32, type_id: Type.Id) !Inst.Index {
    if (isSlice(builder, type_id)) {
        return builder.emitInst(.{
            .opcode = .alloca,
            .type_id = type_id,
            .data = .{ .alloca = .{ .id = id, .size = storage_size, .alignment = 8 } },
        });
    }
    return builder.emitInst(.{ .opcode = .addr, .type_id = type_id, .data = .{ .addr = id } });
}

/// Stores `value` at `address`; for a slice, the pointer and the length.
/// `node_index` is where an error is reported if the value has no length.
pub fn storeValue(builder: anytype, address: Inst.Index, value: Inst.Index, type_id: Type.Id, node_index: Node.Index) !void {
    _ = try builder.emitInst(.{ .opcode = .store, .type_id = type_id, .data = .{ .store = .{ .ptr = address, .val = value } } });
    if (!isSlice(builder, type_id)) return;
    const length = builder.slice_lengths.get(value) orelse {
        try builder.refuse(node_index, "Stage 0 cannot lower this slice value: its length is not known here");
        return;
    };
    const length_type = try builder.sema.type_pool.internSizeInt(false);
    _ = try builder.emitInst(.{
        .opcode = .store,
        .type_id = length_type,
        .data = .{ .store = .{ .ptr = try lengthAddress(builder, address), .val = length } },
    });
}

/// Loads the value at `address`; for a slice, the pointer and the length.
pub fn loadValue(builder: anytype, address: Inst.Index, type_id: Type.Id) !Inst.Index {
    const result = try builder.emitInst(.{ .opcode = .load, .type_id = type_id, .data = .{ .load = .{ .ptr = address } } });
    if (isSlice(builder, type_id)) {
        const length_type = try builder.sema.type_pool.internSizeInt(false);
        const length = try builder.emitInst(.{
            .opcode = .load,
            .type_id = length_type,
            .data = .{ .load = .{ .ptr = try lengthAddress(builder, address) } },
        });
        try builder.slice_lengths.put(result, length);
    }
    return result;
}

fn lengthAddress(builder: anytype, address: Inst.Index) !Inst.Index {
    const length_type = try builder.sema.type_pool.internSizeInt(false);
    const offset = try builder.emitInst(.{ .opcode = .const_i, .type_id = length_type, .data = .{ .const_i = length_offset } });
    return builder.emitInst(.{
        .opcode = .gep,
        .type_id = try builder.sema.type_pool.internPtr(length_type, false),
        .data = .{ .gep = .{ .base = address, .index = offset, .stride = 1 } },
    });
}
