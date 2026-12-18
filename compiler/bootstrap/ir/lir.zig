const std = @import("std");
const Type = @import("../semantic/type.zig").Type;
const atomics = @import("../semantic/builtins/atomics.zig");

pub const AtomicOrder = atomics.Order;
pub const AtomicOp = atomics.Op;

pub const Opcode = enum {
    const_i,
    const_f,
    copy,
    cast,
    bitcast,
    aggregate_copy,
    memory_copy,

    // Arithmetic
    add,
    sub,
    mul,
    div,
    rem,
    bit_and,
    bit_or,
    bit_xor,
    shl,
    shr,
    icmp,
    fcmp,

    // Memory
    load,
    store,
    addr,
    alloca,
    gep,
    func_sym,
    global_addr,
    label,

    // Control Flow
    br,
    condbr,
    call,
    syscall,
    ret,
    ret_slice,
    ret_error,
    ret_error_union,
    ret_error_slice,
    ret_error_union_slice,
    unreachable_inst,
    param,

    // Error unions
    error_test,
    error_payload,
    error_payload_part,

    // Builtins and Literals
    builtin_sym,
    string_literal,
    tuple_literal,

    // The atomics (spec atomics-tls.xml; the orders and operations are
    // semantic/builtins/atomics.zig's). `width` is T's size in bytes (1, 2,
    // 4 or 8); a narrow answer is extended like a load of T (`signed`).
    // atomic_load answers T; atomic_store answers nothing; atomic_rmw
    // answers the old value; cmpxchg answers the address of a (bool, T)
    // tuple (its type_id): whether it swapped, then the value it saw (the
    // expected one when it swapped). fence orders; frame_address is the
    // current function's frame pointer (x86_64 rbp): the saved caller frame
    // pointer's slot, the return address above it.
    atomic_load,
    atomic_store,
    atomic_rmw,
    cmpxchg,
    fence,
    frame_address,
};

pub const CmpPredicate = enum {
    eq,
    ne,
    lt,
    le,
    gt,
    ge,
    ult,
    ule,
    ugt,
    uge,
};

pub const Inst = struct {
    pub const Index = u32;

    pub const Data = union(Opcode) {
        const_i: u64,
        const_f: f64,
        copy: Index,
        cast: struct { value: Index, source_type: Type.Id },
        bitcast: Index,
        aggregate_copy: Index,
        memory_copy: struct { destination: Index, source: Index, size: u32 },

        add: struct { lhs: Index, rhs: Index },
        sub: struct { lhs: Index, rhs: Index },
        mul: struct { lhs: Index, rhs: Index },
        div: struct { lhs: Index, rhs: Index },
        rem: struct { lhs: Index, rhs: Index },
        bit_and: struct { lhs: Index, rhs: Index },
        bit_or: struct { lhs: Index, rhs: Index },
        bit_xor: struct { lhs: Index, rhs: Index },
        shl: struct { lhs: Index, rhs: Index },
        shr: struct { lhs: Index, rhs: Index },
        icmp: struct { predicate: CmpPredicate, lhs: Index, rhs: Index },
        fcmp: struct { predicate: CmpPredicate, lhs: Index, rhs: Index },

        load: struct { ptr: Index },
        store: struct { ptr: Index, val: Index },
        addr: u32, // ID of local variable/symbol
        alloca: struct { id: u32, size: u32, alignment: u32 },
        gep: struct { base: Index, index: Index, stride: i32 },
        func_sym: u32, // ID of function identifier node
        global_addr: u32, // index into Lir.globals
        label: u32, // ID of function identifier node

        br: struct { dest: BasicBlock.Index },
        condbr: struct { cond: Index, true_dest: BasicBlock.Index, false_dest: BasicBlock.Index },
        call: struct { func: Index, args_start: u32, args_count: u32 },
        syscall: u32, // extra_start, first elem is arg_count
        ret: ?Index,
        ret_slice: struct { ptr: Index, len: Index },
        ret_error: Index,
        ret_error_union: Index,
        ret_error_slice: struct { ptr: Index, len: Index },
        ret_error_union_slice: struct { source: Index, len: Index },
        unreachable_inst: void,
        param: u32, // Parameter index

        error_test: Index,
        error_payload: Index,
        error_payload_part: struct { source: Index, part: u8 },

        builtin_sym: u32,
        string_literal: u32, // index into Lir.string_literals
        tuple_literal: u32, // AST node index

        atomic_load: struct { ptr: Index, width: u8, signed: bool, order: AtomicOrder },
        atomic_store: struct { ptr: Index, val: Index, width: u8, order: AtomicOrder },
        atomic_rmw: struct { ptr: Index, val: Index, width: u8, op: AtomicOp, order: AtomicOrder, signed: bool },
        cmpxchg: Cmpxchg,
        fence: AtomicOrder,
        frame_address: void,
    };

    pub const Cmpxchg = struct {
        ptr: Index,
        expected: Index,
        new: Index,
        width: u8,
        flags: packed struct(u8) { signed: bool, weak: bool, _: u6 = 0 },
        success: AtomicOrder,
        failure: AtomicOrder,
    };

    opcode: Opcode,
    type_id: Type.Id,
    data: Data,
};

pub const BasicBlock = struct {
    pub const Index = u32;

    insts: std.ArrayList(Inst.Index),

    pub fn init() BasicBlock {
        return .{
            .insts = std.ArrayList(Inst.Index).empty,
        };
    }

    pub fn deinit(self: *BasicBlock, allocator: std.mem.Allocator) void {
        self.insts.deinit(allocator);
    }
};

/// Storage of a module-level variable or constant, zeroed at load (the
/// program's .bss); its module's initializer writes its value before main.
pub const Global = struct {
    size: u32,
    alignment: u32,
};

pub const Lir = struct {
    allocator: std.mem.Allocator,
    globals: std.ArrayList(Global) = .empty,
    /// The functions that initialize the modules' storage, in the order they
    /// run: every imported module before the root's.
    init_symbols: std.ArrayList(u32) = .empty,
    root_init: ?u32 = null,
    insts: std.ArrayList(Inst),
    blocks: std.ArrayList(BasicBlock),
    extra_data: std.ArrayList(u32), // Stores argument lists, etc.
    symbols: std.ArrayList([]const u8),
    symbol_ids: std.StringHashMap(u32),
    string_literals: std.ArrayList([]const u8),

    pub fn init(allocator: std.mem.Allocator) Lir {
        return .{
            .allocator = allocator,
            .insts = std.ArrayList(Inst).empty,
            .blocks = std.ArrayList(BasicBlock).empty,
            .extra_data = std.ArrayList(u32).empty,
            .symbols = .empty,
            .symbol_ids = std.StringHashMap(u32).init(allocator),
            .string_literals = .empty,
        };
    }

    pub fn addStringLiteral(self: *Lir, raw: []const u8) !u32 {
        const content = if (raw.len >= 2 and raw[0] == '"') raw[1 .. raw.len - 1] else raw;
        var decoded = std.ArrayList(u8).empty;
        defer decoded.deinit(self.allocator);
        var index: usize = 0;
        while (index < content.len) : (index += 1) {
            if (content[index] == '\\' and index + 2 < content.len and content[index + 1] == 'x') {
                // \xHH: the byte.
                const high = std.fmt.charToDigit(content[index + 2], 16) catch 0;
                const low = if (index + 3 < content.len) std.fmt.charToDigit(content[index + 3], 16) catch 0 else 0;
                try decoded.append(self.allocator, high * 16 + low);
                index += 3;
            } else if (content[index] == '\\' and index + 2 < content.len and content[index + 1] == 'u' and content[index + 2] == '{') {
                // \u{H...H}: the scalar as UTF-8 (the lexer checked the
                // digits and the closing brace).
                var scalar: u21 = 0;
                var at = index + 3;
                while (at < content.len and content[at] != '}') : (at += 1) {
                    scalar = scalar *% 16 +% (std.fmt.charToDigit(content[at], 16) catch 0);
                }
                var encoded: [4]u8 = undefined;
                const count = std.unicode.utf8Encode(scalar, &encoded) catch 0;
                try decoded.appendSlice(self.allocator, encoded[0..count]);
                index = at;
            } else if (content[index] == '\\' and index + 1 < content.len) {
                index += 1;
                const value: u8 = switch (content[index]) {
                    'n' => '\n',
                    'r' => '\r',
                    't' => '\t',
                    '0' => 0,
                    '\\' => '\\',
                    '"' => '"',
                    else => content[index],
                };
                try decoded.append(self.allocator, value);
            } else {
                try decoded.append(self.allocator, content[index]);
            }
        }
        const owned = try decoded.toOwnedSlice(self.allocator);
        errdefer self.allocator.free(owned);
        const literal_id: u32 = @intCast(self.string_literals.items.len);
        try self.string_literals.append(self.allocator, owned);
        return literal_id;
    }

    pub fn internModuleSymbol(self: *Lir, module_id: u32, name: []const u8) !u32 {
        const qualified = if (module_id == 0)
            try self.allocator.dupe(u8, name)
        else
            try std.fmt.allocPrint(self.allocator, "__mlx_m{d}_{s}", .{ module_id, name });
        errdefer self.allocator.free(qualified);
        if (self.symbol_ids.get(qualified)) |id| {
            self.allocator.free(qualified);
            return id;
        }
        const id: u32 = @intCast(self.symbols.items.len);
        try self.symbols.append(self.allocator, qualified);
        errdefer _ = self.symbols.pop();
        try self.symbol_ids.put(qualified, id);
        return id;
    }

    pub fn addGlobal(self: *Lir, size: u32, alignment: u32) !u32 {
        const index: u32 = @intCast(self.globals.items.len);
        try self.globals.append(self.allocator, .{ .size = @max(size, 1), .alignment = @max(alignment, 1) });
        return index;
    }

    pub fn deinit(self: *Lir) void {
        self.globals.deinit(self.allocator);
        self.init_symbols.deinit(self.allocator);
        for (self.blocks.items) |*blk| {
            blk.deinit(self.allocator);
        }
        self.blocks.deinit(self.allocator);
        self.insts.deinit(self.allocator);
        self.extra_data.deinit(self.allocator);
        for (self.symbols.items) |symbol| self.allocator.free(symbol);
        self.symbols.deinit(self.allocator);
        self.symbol_ids.deinit();
        for (self.string_literals.items) |literal| self.allocator.free(literal);
        self.string_literals.deinit(self.allocator);
    }
};
