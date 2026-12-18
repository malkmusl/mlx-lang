//! The atomics, the fence and the frame address on x86_64, as the
//! self-hosted compiler emits them (backend/x86_64/codegen/memory.mlx). An
//! aligned load or store of x86_64 is atomic and ordered on its own: a load
//! needs nothing more, a seq_cst store is an xchg (locked by the processor);
//! the read-modify-writes are xchg and lock xadd where there is one, else a
//! lock cmpxchg loop; a compare-exchange is lock cmpxchg (weak and strong
//! are the same instruction); a seq_cst fence is mfence, the other orders
//! constrain the compiler alone, which keeps every LIR instruction in place.
//! A narrow answer is extended like a load of its type.
const std = @import("std");
const lir = @import("../../../ir/lir.zig");
const Encoder = @import("../encoder.zig").Encoder;
const Reg = @import("../target.zig").Register;

/// Slot namespace of a compare-exchange's (bool, T) answer, by its LIR
/// instruction. The frame's slots share one map: 0x9..0xe are other
/// namespaces' (0xd000_0000 | node is a while's value), the locals' tokens
/// lie below and the synthetic locals count down from 0xffff_ffff.
const CMPXCHG_BLOCK: u32 = 0x8000_0000;

// ── binary ──────────────────────────────────────────────────────────────────

pub fn emitBinary(gen: anytype, enc: *Encoder, instruction_index: lir.Inst.Index) !void {
    const instruction = gen.lir.insts.items[instruction_index];
    switch (instruction.opcode) {
        .atomic_load => {
            const load = instruction.data.atomic_load;
            try loadOperand(gen, enc, load.ptr, .rcx);
            try emitLoadWidth(enc, .rax, .rcx, load.width, load.signed);
            try storeResult(gen, enc, instruction_index, .rax);
        },
        .atomic_store => {
            const store = instruction.data.atomic_store;
            try loadOperand(gen, enc, store.ptr, .rcx);
            try loadOperand(gen, enc, store.val, .rax);
            if (store.order == .seq_cst) {
                try emitMemoryOperation(enc, false, store.width, if (store.width == 1) &.{0x86} else &.{0x87}, .rax, .rcx);
            } else {
                try emitMemoryOperation(enc, false, store.width, if (store.width == 1) &.{0x88} else &.{0x89}, .rax, .rcx);
            }
        },
        .atomic_rmw => {
            const rmw = instruction.data.atomic_rmw;
            try loadOperand(gen, enc, rmw.ptr, .rcx);
            try loadOperand(gen, enc, rmw.val, .rdx);
            switch (rmw.op) {
                .xchg, .add, .sub => {
                    try enc.emitMovRegReg(.rax, .rdx);
                    if (rmw.op == .sub) try emitUnary(enc, .rax, 3); // neg
                    if (rmw.op == .xchg) {
                        try emitMemoryOperation(enc, false, rmw.width, if (rmw.width == 1) &.{0x86} else &.{0x87}, .rax, .rcx);
                    } else {
                        try emitMemoryOperation(enc, true, rmw.width, if (rmw.width == 1) &.{ 0x0f, 0xc0 } else &.{ 0x0f, 0xc1 }, .rax, .rcx);
                    }
                },
                else => {
                    // rax = the value seen; rsi = op(rax, rdx); until the
                    // memory still holds rax when rsi goes in. A failed
                    // cmpxchg leaves the width alone in rax: extended again
                    // at the loop's start, as max and min compare all of it.
                    try emitExtend(enc, .rdx, rmw.width, rmw.signed);
                    try emitLoadWidth(enc, .rax, .rcx, rmw.width, rmw.signed);
                    const loop = enc.pos();
                    try emitExtend(enc, .rax, rmw.width, rmw.signed);
                    try enc.emitMovRegReg(.rsi, .rax);
                    switch (rmw.op) {
                        .@"and" => try enc.emitAnd(.rsi, .rdx),
                        .nand => {
                            try enc.emitAnd(.rsi, .rdx);
                            try emitUnary(enc, .rsi, 2); // not
                        },
                        .@"or" => try enc.emitOr(.rsi, .rdx),
                        .xor => try enc.emitXor(.rsi, .rdx),
                        .max, .min => {
                            try enc.emitCmp(.rsi, .rdx);
                            // max: take rdx when rsi is below it; min: when above.
                            const condition: u8 = if (rmw.op == .max)
                                (if (rmw.signed) 0xc else 0x2)
                            else
                                (if (rmw.signed) 0xf else 0x7);
                            try emitCmov(enc, condition, .rsi, .rdx);
                        },
                        else => unreachable,
                    }
                    try emitMemoryOperation(enc, true, rmw.width, if (rmw.width == 1) &.{ 0x0f, 0xb0 } else &.{ 0x0f, 0xb1 }, .rsi, .rcx);
                    try emitJneBack(enc, loop);
                },
            }
            try emitExtend(enc, .rax, rmw.width, rmw.signed);
            try storeResult(gen, enc, instruction_index, .rax);
        },
        .cmpxchg => {
            const exchange = instruction.data.cmpxchg;
            try loadOperand(gen, enc, exchange.ptr, .rcx);
            try loadOperand(gen, enc, exchange.new, .rdx);
            try loadOperand(gen, enc, exchange.expected, .rax);
            try emitMemoryOperation(enc, true, exchange.width, if (exchange.width == 1) &.{ 0x0f, 0xb0 } else &.{ 0x0f, 0xb1 }, .rdx, .rcx);
            try enc.emitSetcc(.rcx, .equal);
            try emitExtend(enc, .rax, exchange.width, exchange.flags.signed);
            const answer = answerLayout(gen, instruction);
            const slot = try gen.getOrAllocBlock(CMPXCHG_BLOCK | instruction_index, answer.size, answer.alignment);
            try enc.emitLeaRegMem(.rdi, slot - answer.swapped_offset);
            try emitMemoryOperation(enc, false, 1, &.{0x88}, .rcx, .rdi);
            try enc.emitLeaRegMem(.rdi, slot - answer.seen_offset);
            try emitMemoryOperation(enc, false, exchange.width, if (exchange.width == 1) &.{0x88} else &.{0x89}, .rax, .rdi);
            try enc.emitLeaRegMem(.rax, slot);
            try storeResult(gen, enc, instruction_index, .rax);
        },
        .fence => if (instruction.data.fence == .seq_cst) try emitBytes(enc, &.{ 0x0f, 0xae, 0xf0 }), // mfence
        .frame_address => {
            try enc.emitMovRegReg(.rax, .rbp);
            try storeResult(gen, enc, instruction_index, .rax);
        },
        else => unreachable,
    }
}

const AnswerLayout = struct { size: u32, alignment: u32, swapped_offset: i32, seen_offset: i32 };

/// Where a compare-exchange's (bool, T) answer keeps its two parts.
fn answerLayout(gen: anytype, instruction: lir.Inst) AnswerLayout {
    const width: u32 = instruction.data.cmpxchg.width;
    const fields = gen.type_pool.aggregateFields(instruction.type_id);
    if (fields) |parts| {
        if (parts.len == 2) return .{
            .size = @intCast(@max(gen.type_pool.sizeOf(instruction.type_id) catch 16, 1)),
            .alignment = @intCast(gen.type_pool.alignOf(instruction.type_id) catch 8),
            .swapped_offset = @intCast(parts[0].offset),
            .seen_offset = @intCast(parts[1].offset),
        };
    }
    return .{ .size = 2 * width, .alignment = width, .swapped_offset = 0, .seen_offset = @intCast(width) };
}

fn loadOperand(gen: anytype, enc: *Encoder, value: lir.Inst.Index, register: Reg) !void {
    switch (try gen.allocateOp(value)) {
        .reg => |name| try enc.emitMovRegReg(register, nameToReg(name)),
        .mem => |slot| try enc.emitMovRegMem(register, slot),
    }
}

fn storeResult(gen: anytype, enc: *Encoder, instruction_index: lir.Inst.Index, source: Reg) !void {
    switch (try gen.allocateOp(instruction_index)) {
        .reg => |name| try enc.emitMovRegReg(nameToReg(name), source),
        .mem => |slot| try enc.emitMovMemReg(slot, source),
    }
}

fn emitBytes(enc: *Encoder, bytes: []const u8) !void {
    try enc.buf.appendSlice(enc.allocator, bytes);
}

/// [lock] [66] [REX] opcode ModRM(reg, [pointer]): an instruction on
/// `width` bytes at the address in `pointer`. A byte operation always has a
/// REX prefix, so sil and dil are the low bytes of rsi and rdi.
fn emitMemoryOperation(enc: *Encoder, lock: bool, width: u8, opcode: []const u8, register: Reg, pointer: Reg) !void {
    const reg_index: u8 = @intFromEnum(register);
    const pointer_index: u8 = @intFromEnum(pointer);
    if (lock) try emitBytes(enc, &.{0xf0});
    if (width == 2) try emitBytes(enc, &.{0x66});
    var rex: u8 = 0x40;
    if (width == 8) rex |= 0x08;
    if (reg_index >= 8) rex |= 0x04;
    if (pointer_index >= 8) rex |= 0x01;
    if (rex != 0x40 or width == 1) try emitBytes(enc, &.{rex});
    try emitBytes(enc, opcode);
    const pointer_low = pointer_index & 7;
    const mod: u8 = if (pointer_low == 5) 0b01 else 0b00;
    try emitBytes(enc, &.{mod << 6 | (reg_index & 7) << 3 | pointer_low});
    if (pointer_low == 4) try emitBytes(enc, &.{0x24}); // [rsp]/[r12] SIB
    if (pointer_low == 5) try emitBytes(enc, &.{0x00}); // [rbp]/[r13] + disp8 0
}

/// A load of `width` bytes, zero- or sign-extended to 64 bits.
fn emitLoadWidth(enc: *Encoder, destination: Reg, pointer: Reg, width: u8, signed: bool) !void {
    const memory = @import("../codegen/memory.zig");
    switch (width) {
        1 => if (signed) try memory.emitLoadSignedByteViaPtr(enc, destination, pointer) else try memory.emitLoadByteViaPtr(enc, destination, pointer),
        2 => if (signed) try memory.emitLoadSignedWordViaPtr(enc, destination, pointer) else try memory.emitLoadWordViaPtr(enc, destination, pointer),
        4 => if (signed) try memory.emitLoadSignedDwordViaPtr(enc, destination, pointer) else try memory.emitLoadDwordViaPtr(enc, destination, pointer),
        else => try memory.emitLoadViaPtr(enc, destination, pointer),
    }
}

/// Extends the low `width` bytes of `register` to 64 bits in place:
/// movzx/movsx for a byte or a word, mov r32/movsxd for a dword.
fn emitExtend(enc: *Encoder, register: Reg, width: u8, signed: bool) !void {
    const index: u8 = @intFromEnum(register);
    const extended: u8 = if (index >= 8) 0x05 else 0x00; // REX.R and REX.B
    const self_modrm: u8 = 0xc0 | (index & 7) << 3 | (index & 7);
    switch (width) {
        1 => try emitBytes(enc, &.{ 0x48 | extended, 0x0f, if (signed) 0xbe else 0xb6, self_modrm }),
        2 => try emitBytes(enc, &.{ 0x48 | extended, 0x0f, if (signed) 0xbf else 0xb7, self_modrm }),
        4 => if (signed) {
            try emitBytes(enc, &.{ 0x48 | extended, 0x63, self_modrm });
        } else {
            if (extended != 0) try emitBytes(enc, &.{0x40 | extended});
            try emitBytes(enc, &.{ 0x89, self_modrm });
        },
        else => {},
    }
}

/// REX.W F7 /extension: not (2) or neg (3).
fn emitUnary(enc: *Encoder, register: Reg, extension: u3) !void {
    const index: u8 = @intFromEnum(register);
    try emitBytes(enc, &.{ 0x48 | (if (index >= 8) @as(u8, 0x01) else 0), 0xf7, 0xc0 | @as(u8, extension) << 3 | (index & 7) });
}

/// CMOVcc destination, source (REX.W 0F 40+cc /r).
fn emitCmov(enc: *Encoder, condition: u8, destination: Reg, source: Reg) !void {
    const d: u8 = @intFromEnum(destination);
    const s: u8 = @intFromEnum(source);
    try emitBytes(enc, &.{
        0x48 | (if (d >= 8) @as(u8, 0x04) else 0) | (if (s >= 8) @as(u8, 0x01) else 0),
        0x0f,
        0x40 + condition,
        0xc0 | (d & 7) << 3 | (s & 7),
    });
}

/// JNE back to `target`, a short jump (the loops here are a few bytes).
fn emitJneBack(enc: *Encoder, target: u32) !void {
    const after: i64 = @as(i64, enc.pos()) + 2;
    const displacement = @as(i64, target) - after;
    if (displacement >= -128) {
        try emitBytes(enc, &.{ 0x75, @bitCast(@as(i8, @intCast(displacement))) });
    } else {
        const near: i32 = @intCast(@as(i64, target) - (@as(i64, enc.pos()) + 6));
        const bits: u32 = @bitCast(near);
        try emitBytes(enc, &.{ 0x0f, 0x85, @truncate(bits), @truncate(bits >> 8), @truncate(bits >> 16), @truncate(bits >> 24) });
    }
}

fn nameToReg(name: []const u8) Reg {
    inline for (@typeInfo(Reg).@"enum".fields) |field| {
        if (std.mem.eql(u8, name, field.name)) return @enumFromInt(field.value);
    }
    return .rax;
}

// ── text (NASM) ─────────────────────────────────────────────────────────────

pub fn emitText(gen: anytype, writer: anytype, instruction_index: lir.Inst.Index) !void {
    const instruction = gen.lir.insts.items[instruction_index];
    switch (instruction.opcode) {
        .atomic_load => {
            const load = instruction.data.atomic_load;
            try loadOperandText(gen, writer, load.ptr, "rcx");
            try writeLoadWidth(writer, load.width, load.signed);
            try storeResultText(gen, writer, instruction_index);
        },
        .atomic_store => {
            const store = instruction.data.atomic_store;
            try loadOperandText(gen, writer, store.ptr, "rcx");
            try loadOperandText(gen, writer, store.val, "rax");
            try writer.print("  {s} {s} [rcx], {s}\n", .{ if (store.order == .seq_cst) "xchg" else "mov", sizeName(store.width), registerName(.rax, store.width) });
        },
        .atomic_rmw => {
            const rmw = instruction.data.atomic_rmw;
            try loadOperandText(gen, writer, rmw.ptr, "rcx");
            try loadOperandText(gen, writer, rmw.val, "rdx");
            switch (rmw.op) {
                .xchg, .add, .sub => {
                    try writer.print("  mov rax, rdx\n", .{});
                    if (rmw.op == .sub) try writer.print("  neg rax\n", .{});
                    try writer.print("  {s} {s} [rcx], {s}\n", .{ if (rmw.op == .xchg) "xchg" else "lock xadd", sizeName(rmw.width), registerName(.rax, rmw.width) });
                },
                else => {
                    try writeExtend(writer, "rdx", rmw.width, rmw.signed);
                    try writeLoadWidth(writer, rmw.width, rmw.signed);
                    try writer.print(".atomic_{d}:\n", .{instruction_index});
                    try writeExtend(writer, "rax", rmw.width, rmw.signed);
                    try writer.print("  mov rsi, rax\n", .{});
                    switch (rmw.op) {
                        .@"and" => try writer.print("  and rsi, rdx\n", .{}),
                        .nand => try writer.print("  and rsi, rdx\n  not rsi\n", .{}),
                        .@"or" => try writer.print("  or rsi, rdx\n", .{}),
                        .xor => try writer.print("  xor rsi, rdx\n", .{}),
                        .max, .min => try writer.print("  cmp rsi, rdx\n  cmov{s} rsi, rdx\n", .{if (rmw.op == .max)
                            (if (rmw.signed) "l" else "b")
                        else
                            (if (rmw.signed) "g" else "a")}),
                        else => unreachable,
                    }
                    try writer.print("  lock cmpxchg {s} [rcx], {s}\n  jne .atomic_{d}\n", .{ sizeName(rmw.width), registerName(.rsi, rmw.width), instruction_index });
                },
            }
            try writeExtend(writer, "rax", rmw.width, rmw.signed);
            try storeResultText(gen, writer, instruction_index);
        },
        .cmpxchg => {
            const exchange = instruction.data.cmpxchg;
            try loadOperandText(gen, writer, exchange.ptr, "rcx");
            try loadOperandText(gen, writer, exchange.new, "rdx");
            try loadOperandText(gen, writer, exchange.expected, "rax");
            try writer.print("  lock cmpxchg {s} [rcx], {s}\n  mov rcx, 0\n  sete cl\n", .{ sizeName(exchange.width), registerName(.rdx, exchange.width) });
            try writeExtend(writer, "rax", exchange.width, exchange.flags.signed);
            const answer = answerLayout(gen, instruction);
            const slot = try gen.getOrAllocBlock(CMPXCHG_BLOCK | instruction_index, answer.size, answer.alignment);
            try writer.print("  lea rdi, [rbp - {d}]\n  mov byte [rdi], cl\n", .{slot - answer.swapped_offset});
            try writer.print("  lea rdi, [rbp - {d}]\n  mov {s} [rdi], {s}\n", .{ slot - answer.seen_offset, sizeName(exchange.width), registerName(.rax, exchange.width) });
            try writer.print("  lea rax, [rbp - {d}]\n", .{slot});
            try storeResultText(gen, writer, instruction_index);
        },
        .fence => if (instruction.data.fence == .seq_cst) try writer.print("  mfence\n", .{}),
        .frame_address => {
            try writer.print("  mov rax, rbp\n", .{});
            try storeResultText(gen, writer, instruction_index);
        },
        else => unreachable,
    }
}

fn loadOperandText(gen: anytype, writer: anytype, value: lir.Inst.Index, register: []const u8) !void {
    switch (try gen.allocateOp(value)) {
        .reg => |name| if (!std.mem.eql(u8, name, register)) try writer.print("  mov {s}, {s}\n", .{ register, name }),
        .mem => |slot| try writer.print("  mov {s}, qword [rbp - {d}]\n", .{ register, slot }),
    }
}

fn storeResultText(gen: anytype, writer: anytype, instruction_index: lir.Inst.Index) !void {
    switch (try gen.allocateOp(instruction_index)) {
        .reg => |name| if (!std.mem.eql(u8, name, "rax")) try writer.print("  mov {s}, rax\n", .{name}),
        .mem => |slot| try writer.print("  mov qword [rbp - {d}], rax\n", .{slot}),
    }
}

fn writeLoadWidth(writer: anytype, width: u8, signed: bool) !void {
    switch (width) {
        1 => try writer.print("  {s} rax, byte [rcx]\n", .{if (signed) "movsx" else "movzx"}),
        2 => try writer.print("  {s} rax, word [rcx]\n", .{if (signed) "movsx" else "movzx"}),
        4 => if (signed) try writer.print("  movsxd rax, dword [rcx]\n", .{}) else try writer.print("  mov eax, dword [rcx]\n", .{}),
        else => try writer.print("  mov rax, qword [rcx]\n", .{}),
    }
}

fn writeExtend(writer: anytype, register: []const u8, width: u8, signed: bool) !void {
    const reg: Reg = nameToReg(register);
    switch (width) {
        1 => try writer.print("  {s} {s}, {s}\n", .{ if (signed) "movsx" else "movzx", register, registerName(reg, 1) }),
        2 => try writer.print("  {s} {s}, {s}\n", .{ if (signed) "movsx" else "movzx", register, registerName(reg, 2) }),
        4 => if (signed)
            try writer.print("  movsxd {s}, {s}\n", .{ register, registerName(reg, 4) })
        else
            try writer.print("  mov {s}, {s}\n", .{ registerName(reg, 4), registerName(reg, 4) }),
        else => {},
    }
}

fn sizeName(width: u8) []const u8 {
    return switch (width) {
        1 => "byte",
        2 => "word",
        4 => "dword",
        else => "qword",
    };
}

fn registerName(register: Reg, width: u8) []const u8 {
    const names = switch (register) {
        .rax => [4][]const u8{ "al", "ax", "eax", "rax" },
        .rcx => [4][]const u8{ "cl", "cx", "ecx", "rcx" },
        .rdx => [4][]const u8{ "dl", "dx", "edx", "rdx" },
        .rsi => [4][]const u8{ "sil", "si", "esi", "rsi" },
        else => [4][]const u8{ "dil", "di", "edi", "rdi" },
    };
    return switch (width) {
        1 => names[0],
        2 => names[1],
        4 => names[2],
        else => names[3],
    };
}

test "atomic encodings" {
    var enc = Encoder.init(std.testing.allocator, false);
    defer enc.deinit();
    // lock cmpxchg dword [rcx], edx
    try emitMemoryOperation(&enc, true, 4, &.{ 0x0f, 0xb1 }, .rdx, .rcx);
    try std.testing.expectEqualSlices(u8, &.{ 0xf0, 0x0f, 0xb1, 0x11 }, enc.buf.items);
    enc.buf.clearRetainingCapacity();
    // lock xadd qword [rcx], rax
    try emitMemoryOperation(&enc, true, 8, &.{ 0x0f, 0xc1 }, .rax, .rcx);
    try std.testing.expectEqualSlices(u8, &.{ 0xf0, 0x48, 0x0f, 0xc1, 0x01 }, enc.buf.items);
    enc.buf.clearRetainingCapacity();
    // xchg word [rcx], ax
    try emitMemoryOperation(&enc, false, 2, &.{0x87}, .rax, .rcx);
    try std.testing.expectEqualSlices(u8, &.{ 0x66, 0x87, 0x01 }, enc.buf.items);
    enc.buf.clearRetainingCapacity();
    // lock cmpxchg byte [rcx], sil
    try emitMemoryOperation(&enc, true, 1, &.{ 0x0f, 0xb0 }, .rsi, .rcx);
    try std.testing.expectEqualSlices(u8, &.{ 0xf0, 0x40, 0x0f, 0xb0, 0x31 }, enc.buf.items);
    enc.buf.clearRetainingCapacity();
    // movsx rax, al; mov eax, eax; movsxd rdx, edx
    try emitExtend(&enc, .rax, 1, true);
    try emitExtend(&enc, .rax, 4, false);
    try emitExtend(&enc, .rdx, 4, true);
    try std.testing.expectEqualSlices(u8, &.{ 0x48, 0x0f, 0xbe, 0xc0, 0x89, 0xc0, 0x48, 0x63, 0xd2 }, enc.buf.items);
    enc.buf.clearRetainingCapacity();
    // cmovl rsi, rdx; neg rax; not rsi
    try emitCmov(&enc, 0xc, .rsi, .rdx);
    try emitUnary(&enc, .rax, 3);
    try emitUnary(&enc, .rsi, 2);
    try std.testing.expectEqualSlices(u8, &.{ 0x48, 0x0f, 0x4c, 0xf2, 0x48, 0xf7, 0xd8, 0x48, 0xf7, 0xd6 }, enc.buf.items);
}
