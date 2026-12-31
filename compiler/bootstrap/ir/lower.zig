const std = @import("std");
const ast = @import("../syntax/ast.zig");
const Node = ast.Node;
const Type = @import("../semantic/type.zig").Type;
const TypePool = @import("../semantic/type.zig").TypePool;
const Sema = @import("../semantic/sema.zig").Sema;
const Lir = @import("lir.zig").Lir;
const Inst = @import("lir.zig").Inst;
const postfix = @import("lowering/postfix.zig");
const prefix = @import("lowering/prefix.zig");
const operator_lowering = @import("lowering/operators.zig");
const cleanup_lowering = @import("lowering/cleanup.zig");
const match_lowering = @import("lowering/match.zig");
const aggregate_lowering = @import("lowering/aggregate.zig");
const generic_definition = @import("../semantic/generics/definition.zig");
const conditional_lowering = @import("lowering/conditional.zig");
const loop_lowering = @import("lowering/loops.zig");
const function_lowering = @import("lowering/functions.zig");
const call_lowering = @import("lowering/calls.zig");
const return_lowering = @import("lowering/returns.zig");
const binding_lowering = @import("lowering/bindings.zig");
const builtin_lowering = @import("lowering/builtins.zig");
const slices = @import("lowering/slices.zig");
const optional_lowering = @import("lowering/optionals.zig");
const globals = @import("lowering/globals.zig");

const LoopTargets = struct {
    label_token: u32,
    break_dest: u32,
    continue_dest: u32,
    result_addr: ?Inst.Index = null,
    result_type: Type.Id = 0,
    cleanup_depth: usize = 0,
};

const Cleanup = union(enum) {
    explicit: struct {
        node_index: Node.Index,
        error_only: bool,
    },
    auto_drop: struct {
        address: Inst.Index,
        initialized: Inst.Index,
        type_id: Type.Id,
        declaration: Node.Index,
    },
};

pub const LirBuilder = struct {
    allocator: std.mem.Allocator,
    sema: *Sema,
    lir: Lir,
    current_block: ?u32,
    var_addresses: std.StringHashMap(u32),
    /// The modules' variables' storage, by declaration (lowering/globals.zig).
    global_slots: std.AutoHashMap(globals.Key, globals.Slot),
    drop_flags: std.StringHashMap(Inst.Index),
    slice_lengths: std.AutoHashMap(Inst.Index, Inst.Index),
    synthetic_local_counter: u32,
    param_counter: u32 = 0,
    current_return_type: ?Type.Id,
    loop_stack: std.ArrayList(LoopTargets),
    cleanup_stack: std.ArrayList(Cleanup),
    current_generic_instance: ?u32 = null,
    verbose: bool,
    runtime_safety: bool,

    pub fn init(allocator: std.mem.Allocator, sema: *Sema, verbose: bool, runtime_safety: bool) LirBuilder {
        return .{
            .allocator = allocator,
            .sema = sema,
            .lir = Lir.init(allocator),
            .current_block = null,
            .var_addresses = std.StringHashMap(u32).init(allocator),
            .global_slots = std.AutoHashMap(globals.Key, globals.Slot).init(allocator),
            .drop_flags = std.StringHashMap(Inst.Index).init(allocator),
            .slice_lengths = std.AutoHashMap(Inst.Index, Inst.Index).init(allocator),
            .synthetic_local_counter = std.math.maxInt(u32),
            .current_return_type = null,
            .loop_stack = std.ArrayList(LoopTargets).empty,
            .cleanup_stack = std.ArrayList(Cleanup).empty,
            .verbose = verbose,
            .runtime_safety = runtime_safety,
        };
    }

    pub fn deinit(self: *LirBuilder) void {
        self.var_addresses.deinit();
        self.global_slots.deinit();
        self.drop_flags.deinit();
        self.slice_lengths.deinit();
        self.loop_stack.deinit(self.allocator);
        self.cleanup_stack.deinit(self.allocator);
        self.lir.deinit();
    }

    pub fn generate(self: *LirBuilder) !void {
        if (self.verbose) std.debug.print("-> ENTER: LirBuilder.generate\n", .{});
        defer {
            if (self.verbose) std.debug.print("<- EXIT: LirBuilder.generate\n", .{});
        }

        // Ensure at least one block exists
        try self.lir.blocks.append(self.allocator, @import("lir.zig").BasicBlock.init());
        self.current_block = 0;

        try self.generateCurrentModule(true);
    }

    pub fn generateModule(self: *LirBuilder, module_sema: *Sema) !void {
        const previous = self.sema;
        self.sema = module_sema;
        defer self.sema = previous;
        try self.generateCurrentModule(false);
    }

    fn generateCurrentModule(self: *LirBuilder, is_root: bool) !void {
        const root_node = self.sema.ast_tree.nodes.get(self.sema.ast_tree.nodes.len - 1);
        if (root_node.tag != .root) return error.InvalidAst;

        const extra_start = root_node.data.lhs;
        const extra_end = root_node.data.rhs;

        // The module's variables have storage before any function names them.
        var has_globals = false;
        var i: u32 = extra_start;
        while (i < extra_end) : (i += 1) {
            if (try globals.slot(self, self.sema, self.sema.ast_tree.extra_data[i]) != null) has_globals = true;
        }

        i = extra_start;
        while (i < extra_end) : (i += 1) {
            const child_idx = self.sema.ast_tree.extra_data[i];
            if (generic_definition.isGeneric(&self.sema.ast_tree, child_idx)) continue;
            if (globals.storageType(self.sema, child_idx) == null) _ = try self.lowerNode(child_idx);
            try self.lowerAggregateMethods(child_idx);
        }
        var instance_id: u32 = 0;
        while (instance_id < self.sema.generic_instances.items.len) : (instance_id += 1) {
            try self.lowerGenericInstance(instance_id);
        }
        if (has_globals) try self.lowerInitializer(is_root, extra_start, extra_end);
    }

    /// The function that writes the module's variables, in the order they
    /// are declared (lowering/globals.zig); _start calls it before main.
    fn lowerInitializer(self: *LirBuilder, is_root: bool, extra_start: u32, extra_end: u32) !void {
        const block = try self.newBlock();
        self.current_block = block;
        self.param_counter = 0;
        self.var_addresses.clearRetainingCapacity();
        self.drop_flags.clearRetainingCapacity();
        self.slice_lengths.clearRetainingCapacity();
        self.loop_stack.clearRetainingCapacity();
        self.cleanup_stack.clearRetainingCapacity();
        const void_type = try self.sema.type_pool.internPrimitive(.void_type);
        const symbol = try self.lir.internModuleSymbol(self.sema.module_id orelse 0, "__mlx0_initialize");
        _ = try self.emitInst(.{ .opcode = .label, .type_id = void_type, .data = .{ .label = symbol } });
        self.current_return_type = void_type;
        var i = extra_start;
        while (i < extra_end) : (i += 1) {
            const child_idx = self.sema.ast_tree.extra_data[i];
            if (globals.storageType(self.sema, child_idx) == null) continue;
            try globals.initialize(self, child_idx);
        }
        if (!self.currentBlockTerminated()) {
            _ = try self.emitInst(.{ .opcode = .ret, .type_id = void_type, .data = .{ .ret = null } });
        }
        self.current_return_type = null;
        self.current_block = null;
        if (is_root) self.lir.root_init = symbol else try self.lir.init_symbols.append(self.allocator, symbol);
    }

    fn lowerAggregateMethods(self: *LirBuilder, declaration_index: Node.Index) !void {
        const declaration = self.sema.ast_tree.nodes.get(declaration_index);
        if (declaration.tag != .const_decl and declaration.tag != .var_decl) return;
        var aggregate_index = self.sema.ast_tree.extra_data[declaration.data.rhs + 1];
        var aggregate = self.sema.ast_tree.nodes.get(aggregate_index);
        if (aggregate.tag == .builtin_call) {
            const token = self.sema.ast_tree.tokens[aggregate.data.lhs];
            const source = self.sema.diags.source_manager.getFile(self.sema.source_id).?.content;
            const name = source[token.start..token.end];
            const is_noncopy = std.mem.eql(u8, name, "noncopy") or std.mem.eql(u8, name, "nocopy");
            const argument_count = self.sema.ast_tree.extra_data[aggregate.data.rhs];
            if (!is_noncopy or argument_count != 1) return;
            aggregate_index = self.sema.ast_tree.extra_data[aggregate.data.rhs + 1];
            aggregate = self.sema.ast_tree.nodes.get(aggregate_index);
        }
        if (aggregate.tag != .struct_decl and aggregate.tag != .enum_decl and aggregate.tag != .union_decl) return;
        var extra_index = aggregate.data.lhs + 1;
        while (extra_index < aggregate.data.rhs) : (extra_index += 1) {
            const member = self.sema.ast_tree.extra_data[extra_index];
            if (self.sema.ast_tree.nodes.get(member).tag != .fn_decl) continue;
            if (generic_definition.isGeneric(&self.sema.ast_tree, member)) continue;
            _ = try self.lowerNode(member);
        }
    }

    fn lowerGenericInstance(self: *LirBuilder, instance_id: u32) !void {
        const function = self.sema.type_pool.get(self.sema.generic_instances.items[instance_id].function_type).data.function;
        const return_type = self.sema.type_pool.get(function.ret_type);
        if (return_type.data == .primitive and return_type.data.primitive == .type_type) return;
        const TypeMap = std.AutoHashMap(Node.Index, Type.Id);
        const ValueMap = std.AutoHashMap(Node.Index, u64);
        const StringMap = std.AutoHashMap(Node.Index, []const u8);
        const DynamicFieldMap = std.AutoHashMap(Node.Index, Sema.DynamicField);
        const GenericCallMap = @TypeOf(self.sema.generic_calls);
        std.mem.swap(TypeMap, &self.sema.node_types, &self.sema.generic_instances.items[instance_id].node_types);
        std.mem.swap(ValueMap, &self.sema.const_values, &self.sema.generic_instances.items[instance_id].const_values);
        std.mem.swap(TypeMap, &self.sema.type_values, &self.sema.generic_instances.items[instance_id].type_values);
        std.mem.swap(DynamicFieldMap, &self.sema.dynamic_fields, &self.sema.generic_instances.items[instance_id].dynamic_fields);
        std.mem.swap(StringMap, &self.sema.reflected_strings, &self.sema.generic_instances.items[instance_id].reflected_strings);
        std.mem.swap(GenericCallMap, &self.sema.generic_calls, &self.sema.generic_instances.items[instance_id].generic_calls);
        defer std.mem.swap(TypeMap, &self.sema.node_types, &self.sema.generic_instances.items[instance_id].node_types);
        defer std.mem.swap(ValueMap, &self.sema.const_values, &self.sema.generic_instances.items[instance_id].const_values);
        defer std.mem.swap(TypeMap, &self.sema.type_values, &self.sema.generic_instances.items[instance_id].type_values);
        defer std.mem.swap(DynamicFieldMap, &self.sema.dynamic_fields, &self.sema.generic_instances.items[instance_id].dynamic_fields);
        defer std.mem.swap(StringMap, &self.sema.reflected_strings, &self.sema.generic_instances.items[instance_id].reflected_strings);
        defer std.mem.swap(GenericCallMap, &self.sema.generic_calls, &self.sema.generic_instances.items[instance_id].generic_calls);
        const previous = self.current_generic_instance;
        self.current_generic_instance = instance_id;
        defer self.current_generic_instance = previous;
        _ = try self.lowerNode(self.sema.generic_instances.items[instance_id].declaration);
    }

    /// What the lowering cannot translate is an error at the place it stands,
    /// never an omission in the program.
    pub fn refuse(self: *LirBuilder, node_index: Node.Index, message: []const u8) std.mem.Allocator.Error!void {
        const node = self.sema.ast_tree.nodes.get(node_index);
        self.sema.reportError(9001, .lowering, self.sema.ast_tree.tokens[node.main_token].start, message) catch return error.OutOfMemory;
    }

    pub fn emitInst(self: *LirBuilder, inst: Inst) !Inst.Index {
        const idx = @as(Inst.Index, @intCast(self.lir.insts.items.len));
        try self.lir.insts.append(self.allocator, inst);

        if (self.current_block) |blk_idx| {
            try self.lir.blocks.items[blk_idx].insts.append(self.allocator, idx);
        }

        return idx;
    }

    pub fn lowerNode(self: *LirBuilder, node_idx: Node.Index) std.mem.Allocator.Error!?Inst.Index {
        const node = self.sema.ast_tree.nodes.get(node_idx);
        if (self.verbose) std.debug.print("-> ENTER: LirBuilder.lowerNode | Tag: {s}\n", .{@tagName(node.tag)});

        var result: ?Inst.Index = null;
        defer {
            if (self.verbose) {
                std.debug.print("<- EXIT: LirBuilder.lowerNode | Tag: {s} | Result: ", .{@tagName(node.tag)});
                if (result) |r| std.debug.print("{d}\n", .{r}) else std.debug.print("null\n", .{});
            }
        }

        // A value is a word here: an integer wider than 64 bits (u128,
        // i96, ...) has no lowering, and is refused, not cut to a word.
        if (self.sema.node_types.get(node_idx)) |value_type| {
            const value = self.sema.type_pool.get(value_type);
            if (value.data == .integer and value.data.integer.bits > 64) {
                try self.refuse(node_idx, "Stage 0 cannot lower integers wider than 64 bits");
                return null;
            }
        }

        switch (node.tag) {
            .integer_literal => {
                const type_id = self.sema.node_types.get(node_idx) orelse return null;
                const src = self.sema.diags.source_manager.getFile(self.sema.source_id).?.content;
                const tok = self.sema.ast_tree.tokens[node.main_token];
                const text = src[tok.start..tok.end];
                const val = std.fmt.parseInt(u64, text, 0) catch {
                    try self.refuse(node_idx, "Stage 0 cannot lower an integer literal wider than 64 bits");
                    return null;
                };

                result = try self.emitInst(.{
                    .opcode = .const_i,
                    .type_id = type_id,
                    .data = .{ .const_i = val },
                });
                return result;
            },
            .float_literal => {
                const type_id = self.sema.node_types.get(node_idx) orelse return null;
                const source = self.sema.diags.source_manager.getFile(self.sema.source_id).?.content;
                const token = self.sema.ast_tree.tokens[node.main_token];
                const value = std.fmt.parseFloat(f64, source[token.start..token.end]) catch 0;
                result = try self.emitInst(.{
                    .opcode = .const_f,
                    .type_id = type_id,
                    .data = .{ .const_f = value },
                });
                return result;
            },
            .bool_literal => {
                const type_id = self.sema.node_types.get(node_idx) orelse return null;
                const value = self.sema.const_values.get(node_idx) orelse 0;
                result = try self.emitInst(.{
                    .opcode = .const_i,
                    .type_id = type_id,
                    .data = .{ .const_i = value },
                });
                return result;
            },
            .null_literal => {
                const type_id = self.sema.node_types.get(node_idx) orelse return null;
                return try self.emitInst(.{ .opcode = .const_i, .type_id = type_id, .data = .{ .const_i = 0 } });
            },
            .undefined_literal => return self.lowerUndefined(node_idx, self.sema.node_types.get(node_idx) orelse return null),
            .enum_literal => {
                const type_id = self.sema.node_types.get(node_idx) orelse return null;
                const value = self.sema.const_values.get(node_idx) orelse 0;
                return try self.emitInst(.{ .opcode = .const_i, .type_id = type_id, .data = .{ .const_i = value } });
            },
            .binary_op => return operator_lowering.lower(self, node_idx),
            .const_decl, .var_decl, .identifier => return binding_lowering.lower(self, node_idx),
            .block => {
                const extra_start = node.data.lhs;
                const extra_end = node.data.rhs;
                const cleanup_marker = self.cleanup_stack.items.len;
                defer self.cleanup_stack.shrinkRetainingCapacity(cleanup_marker);

                var i: u32 = extra_start;
                var last_inst: ?Inst.Index = null;
                while (i < extra_end) : (i += 1) {
                    const child_idx = self.sema.ast_tree.extra_data[i];
                    last_inst = try self.lowerNode(child_idx);
                    if (self.currentBlockTerminated()) break;
                }

                if (!self.currentBlockTerminated()) try self.emitCleanups(cleanup_marker, false);

                return last_inst;
            },
            .if_stmt => return conditional_lowering.lower(self, node_idx),
            .while_stmt, .for_stmt, .break_stmt, .continue_stmt => return loop_lowering.lower(self, node_idx),
            .fn_decl, .fn_proto, .param_decl => return function_lowering.lower(self, node_idx),
            .builtin_call => return builtin_lowering.lower(self, node_idx),
            .unary_op => {
                const operator = self.sema.ast_tree.tokens[node.main_token].tag;
                if (operator == .dot_asterisk or operator == .dot_question) return postfix.lowerUnarySuffix(self, node_idx);
                return prefix.lower(self, node_idx);
            },
            .array_access, .slice => return postfix.lower(self, node_idx),
            .defer_stmt, .errdefer_stmt => return cleanup_lowering.lower(self, node_idx),
            .match_stmt => return match_lowering.lower(self, node_idx),
            .unsafe_block => {
                result = try self.lowerNode(node.data.lhs);
                return result;
            },
            .tuple_literal => {
                result = try aggregate_lowering.lowerTupleLiteral(self, node_idx);
                return result;
            },
            .array_literal => {
                const extra_start = node.data.lhs;
                const count = self.sema.ast_tree.extra_data[extra_start + 2];
                const array_type = self.sema.type_pool.get(self.sema.node_types.get(node_idx) orelse return null).data.array;
                const element_size: u32 = @intCast(@max(self.sema.type_pool.sizeOf(array_type.child_type) catch 8, 1));
                const element_alignment: u32 = @intCast(self.sema.type_pool.alignOf(array_type.child_type) catch 8);
                const allocation_size = std.math.mul(u32, @max(count, 1), element_size) catch return null;
                const allocation_id = self.synthetic_local_counter;
                self.synthetic_local_counter -= 1;
                const base_address = try self.emitInst(.{
                    .opcode = .alloca,
                    .type_id = self.sema.node_types.get(node_idx).?,
                    .data = .{ .alloca = .{ .id = allocation_id, .size = allocation_size, .alignment = element_alignment } },
                });
                var index: u32 = 0;
                const index_type = try self.sema.type_pool.internSizeInt(false);
                const pointer_type = try self.sema.type_pool.internPtr(array_type.child_type, false);
                while (index < count) : (index += 1) {
                    const element_index = try self.emitInst(.{ .opcode = .const_i, .type_id = index_type, .data = .{ .const_i = index } });
                    const address = try self.emitInst(.{
                        .opcode = .gep,
                        .type_id = pointer_type,
                        .data = .{ .gep = .{ .base = base_address, .index = element_index, .stride = @intCast(element_size) } },
                    });
                    const element_node = self.sema.ast_tree.extra_data[extra_start + 3 + index];
                    // As an element (null in a [N]?[]T has a length).
                    const value = try self.lowerTyped(element_node, array_type.child_type) orelse return null;
                    if (globals.isMemoryAggregate(self.sema, array_type.child_type)) {
                        // An aggregate element is its bytes, not the address
                        // of the value's storage.
                        _ = try self.emitInst(.{
                            .opcode = .memory_copy,
                            .type_id = array_type.child_type,
                            .data = .{ .memory_copy = .{ .destination = address, .source = value, .size = element_size } },
                        });
                    } else try slices.storeValue(self, address, value, array_type.child_type, element_node);
                }
                const length_type = try self.sema.type_pool.internSizeInt(false);
                const length = try self.emitInst(.{ .opcode = .const_i, .type_id = length_type, .data = .{ .const_i = count } });
                try self.slice_lengths.put(base_address, length);
                return base_address;
            },
            .aggregate_literal => return aggregate_lowering.lowerLiteral(self, node_idx),
            .string_literal => {
                const token = self.sema.ast_tree.tokens[node.main_token];
                const source = self.sema.diags.source_manager.getFile(self.sema.source_id).?.content;
                const literal_id = try self.lir.addStringLiteral(source[token.start..token.end]);
                result = try self.emitInst(.{
                    .opcode = .string_literal,
                    .type_id = self.sema.node_types.get(node_idx) orelse 0,
                    .data = .{ .string_literal = literal_id },
                });
                const length_type = try self.sema.type_pool.internSizeInt(false);
                const length = try self.emitInst(.{
                    .opcode = .const_i,
                    .type_id = length_type,
                    .data = .{ .const_i = self.lir.string_literals.items[literal_id].len },
                });
                try self.slice_lengths.put(result.?, length);
                return result;
            },
            .field_access => {
                if (self.sema.resolved_decls.get(node_idx)) |declaration| {
                    if (self.sema.methodForDeclaration(declaration)) |method| {
                        const symbol = try self.lir.internModuleSymbol(self.sema.module_id orelse 0, method.qualified_name);
                        return try self.emitInst(.{
                            .opcode = .func_sym,
                            .type_id = self.sema.node_types.get(node_idx) orelse 0,
                            .data = .{ .func_sym = symbol },
                        });
                    }
                }
                if (self.sema.external_decls.get(node_idx)) |external| {
                    if (external.is_function) {
                        const symbol = try self.lir.internModuleSymbol(external.module_id, external.name);
                        return try self.emitInst(.{
                            .opcode = .func_sym,
                            .type_id = self.sema.node_types.get(node_idx) orelse 0,
                            .data = .{ .func_sym = symbol },
                        });
                    }
                }
                if (self.sema.const_values.get(node_idx)) |value| {
                    return try self.emitInst(.{
                        .opcode = .const_i,
                        .type_id = self.sema.node_types.get(node_idx) orelse 0,
                        .data = .{ .const_i = value },
                    });
                }
                if (try globals.named(self, node_idx)) |global| {
                    // Another module's variable.
                    const type_id = self.sema.node_types.get(node_idx) orelse return null;
                    return try slices.loadValue(self, try globals.address(self, global.word, type_id), type_id);
                }
                if (self.sema.node_types.get(node.data.lhs)) |base_type| {
                    if (slices.isSlice(self, base_type) and self.sema.type_pool.aggregateField(base_type, self.tokenText(node.main_token)) == null) {
                        const base = try self.lowerNode(node.data.lhs) orelse return null;
                        if (std.mem.eql(u8, self.tokenText(node.main_token), "pointer")) return base;
                        return self.slice_lengths.get(base) orelse {
                            try self.refuse(node_idx, "Stage 0 cannot lower this slice value: its length is not known here");
                            return null;
                        };
                    }
                }
                return aggregate_lowering.lowerField(self, node_idx);
            },
            .call => return call_lowering.lower(self, node_idx),
            .return_stmt => return return_lowering.lower(self, node_idx),
            else => return null, // Unimplemented for now
        }
    }

    /// Lowers `node_idx` as a value of `expected_type`. `undefined` has no type
    /// of its own; it takes the type of the place it initializes.
    pub fn lowerTyped(self: *LirBuilder, node_idx: Node.Index, expected_type: Type.Id) std.mem.Allocator.Error!?Inst.Index {
        if (self.sema.ast_tree.nodes.get(node_idx).tag == .undefined_literal) return self.lowerUndefined(node_idx, expected_type);
        // Where an optional aggregate is wanted (`?Point`): its storage
        // (optionals.lowerAggregate). Where a tagged optional is wanted
        // (`?u32`, `?f64`): null is
        // payload 0 with presence 0, a value of the payload's type is that
        // value (as one: a float literal has the payload's bits) with
        // presence 1, an optional is itself.
        if (self.sema.type_pool.optionalAggregateChild(expected_type)) |child| {
            return optional_lowering.lowerAggregate(self, node_idx, expected_type, child);
        }
        if (self.sema.type_pool.taggedOptionalChild(expected_type)) |child| {
            const byte = try self.sema.type_pool.internInt(false, 8);
            if (self.sema.ast_tree.nodes.get(node_idx).tag == .null_literal) {
                const payload = try self.emitInst(.{ .opcode = .const_i, .type_id = child, .data = .{ .const_i = 0 } });
                try self.slice_lengths.put(payload, try self.emitInst(.{ .opcode = .const_i, .type_id = byte, .data = .{ .const_i = 0 } }));
                return payload;
            }
            const node_type = self.sema.node_types.get(node_idx) orelse return null;
            if (self.sema.type_pool.get(node_type).data == .optional) return self.lowerNode(node_idx);
            const payload = try self.lowerTyped(node_idx, child) orelse return null;
            try self.slice_lengths.put(payload, try self.emitInst(.{ .opcode = .const_i, .type_id = byte, .data = .{ .const_i = 1 } }));
            return payload;
        }
        if (self.untypedIntegerForFloat(node_idx, expected_type)) return self.lowerIntegerAsFloat(node_idx, expected_type);
        const value = try self.lowerNode(node_idx) orelse return null;
        // null where an optional slice is wanted is the pair (0, 0): the
        // length word is written too (TypePool.isTwoWordValue).
        if (self.sema.type_pool.get(expected_type).data == .optional and slices.isSlice(self, expected_type) and
            !self.slice_lengths.contains(value) and self.lir.insts.items[value].opcode == .const_i)
        {
            const length_type = try self.sema.type_pool.internSizeInt(false);
            const zero = try self.emitInst(.{ .opcode = .const_i, .type_id = length_type, .data = .{ .const_i = 0 } });
            try self.slice_lengths.put(value, zero);
            return value;
        }
        // A float literal (comptime_float) stored as an f32 or an f64 has
        // the bits of that type.
        const expected = self.sema.type_pool.get(expected_type);
        if (self.lir.insts.items[value].opcode == .const_f and expected.data == .primitive and
            (expected.data.primitive == .f32_type or expected.data.primitive == .f64_type))
        {
            self.lir.insts.items[value].type_id = expected_type;
            return value;
        }
        // A float computed from literals alone (comptime_float, an f64 in
        // its register: `1.0 / 2.0`) read as an f32 is converted to it,
        // not cut to its low 32 bits.
        const value_type = self.lir.insts.items[value].type_id;
        if (expected.data == .primitive and expected.data.primitive == .f32_type and
            self.sema.type_pool.get(value_type).data == .primitive and
            self.sema.type_pool.get(value_type).data.primitive == .comptime_float_type)
        {
            return try self.emitInst(.{
                .opcode = .cast,
                .type_id = expected_type,
                .data = .{ .cast = .{ .value = value, .source_type = value_type } },
            });
        }
        return value;
    }

    fn untypedIntegerForFloat(self: *LirBuilder, node_idx: Node.Index, expected_type: Type.Id) bool {
        const expected = self.sema.type_pool.get(expected_type);
        if (expected.data != .primitive or (expected.data.primitive != .f32_type and expected.data.primitive != .f64_type)) return false;
        const given = self.sema.type_pool.get(self.sema.node_types.get(node_idx) orelse return false);
        return given.data == .primitive and given.data.primitive == .comptime_int_type;
    }

    /// An integer literal, or a value worked out of literals, where an f32
    /// or f64 is wanted: that float, exactly (spec types.xml, Conversions);
    /// an integer the type cannot hold, and one worked out at run time, are
    /// refused, not cut or rounded. An `if` or a `match` of literals has the
    /// float's type, and each branch is converted.
    fn lowerIntegerAsFloat(self: *LirBuilder, node_idx: Node.Index, expected_type: Type.Id) std.mem.Allocator.Error!?Inst.Index {
        const node = self.sema.ast_tree.nodes.get(node_idx);
        const tag = node.tag;
        const value = self.sema.const_values.get(node_idx) orelse {
            // (A branch's block of the literal alone.)
            if (tag == .block and node.data.rhs == node.data.lhs + 1) return self.lowerTyped(self.sema.ast_tree.extra_data[node.data.lhs], expected_type);
            if (tag == .if_stmt or tag == .match_stmt) {
                try self.sema.node_types.put(node_idx, expected_type);
                return self.lowerNode(node_idx);
            }
            try self.refuse(node_idx, "Stage 0 cannot lower an integer without a type as a float: its value is not known here");
            return null;
        };
        // (A literal is never negative; another value's bits are signed.)
        const signed: i64 = @bitCast(value);
        const integer: i128 = if (tag == .integer_literal) value else signed;
        const digits: i128 = @as(i128, 1) << @as(u7, if (self.sema.type_pool.get(expected_type).data.primitive == .f32_type) 24 else 53);
        var odd = integer;
        while (odd != 0 and @rem(odd, 2) == 0) odd = @divExact(odd, 2);
        if (odd > digits or odd < -digits) {
            try self.refuse(node_idx, "Integer literal is no value of the float type exactly");
            return null;
        }
        return try self.emitInst(.{ .opcode = .const_f, .type_id = expected_type, .data = .{ .const_f = @floatFromInt(integer) } });
    }

    /// An undefined value of `type_id`. An aggregate value is the address of
    /// its storage, so an undefined one has storage with nothing written; a
    /// slice has both words (length 0); a scalar is 0.
    fn lowerUndefined(self: *LirBuilder, node_idx: Node.Index, type_id: Type.Id) std.mem.Allocator.Error!?Inst.Index {
        switch (@as(enum { aggregate, other }, if (self.sema.type_pool.isAggregateValue(type_id)) .aggregate else .other)) {
            .aggregate => {
                const size = self.sema.type_pool.sizeOf(type_id) catch {
                    try self.refuse(node_idx, "Stage 0 cannot lower an undefined value of a type without a layout");
                    return null;
                };
                return try self.emitInst(.{
                    .opcode = .alloca,
                    .type_id = type_id,
                    .data = .{ .alloca = .{
                        .id = self.nextSyntheticLocal(),
                        .size = std.math.cast(u32, @max(size, 1)) orelse {
                            try self.refuse(node_idx, "Stage 0 cannot lower an undefined value this large");
                            return null;
                        },
                        .alignment = @intCast(self.sema.type_pool.alignOf(type_id) catch 8),
                    } },
                });
            },
            else => {},
        }
        const result = try self.emitInst(.{ .opcode = .const_i, .type_id = type_id, .data = .{ .const_i = 0 } });
        if (slices.isSlice(self, type_id)) {
            const length_type = try self.sema.type_pool.internSizeInt(false);
            const length = try self.emitInst(.{ .opcode = .const_i, .type_id = length_type, .data = .{ .const_i = 0 } });
            try self.slice_lengths.put(result, length);
        }
        return result;
    }

    pub fn tokenText(self: *const LirBuilder, token_index: u32) []const u8 {
        const token = self.sema.ast_tree.tokens[token_index];
        const source = self.sema.diags.source_manager.getFile(self.sema.source_id).?.content;
        return source[token.start..token.end];
    }

    pub fn newBlock(self: *LirBuilder) !u32 {
        const blk_idx = @as(u32, @intCast(self.lir.blocks.items.len));
        try self.lir.blocks.append(self.allocator, @import("lir.zig").BasicBlock.init());
        return blk_idx;
    }

    pub fn pushCleanup(self: *LirBuilder, node_index: Node.Index, error_only: bool) !void {
        try self.cleanup_stack.append(self.allocator, .{ .explicit = .{ .node_index = node_index, .error_only = error_only } });
    }

    pub fn pushAutoDrop(self: *LirBuilder, address: Inst.Index, type_id: Type.Id, declaration: Node.Index) !void {
        if (self.sema.type_pool.get(type_id).copyability == .copyable) return;
        if (self.sema.aggregateMethod(type_id, "deinit") == null) return;
        const bool_type = try self.sema.type_pool.internPrimitive(.bool_type);
        const initialized = try self.emitInst(.{
            .opcode = .addr,
            .type_id = bool_type,
            .data = .{ .addr = self.nextSyntheticLocal() },
        });
        const one = try self.emitInst(.{ .opcode = .const_i, .type_id = bool_type, .data = .{ .const_i = 1 } });
        _ = try self.emitInst(.{
            .opcode = .store,
            .type_id = bool_type,
            .data = .{ .store = .{ .ptr = initialized, .val = one } },
        });
        const node = self.sema.ast_tree.nodes.get(declaration);
        const token = self.sema.ast_tree.tokens[node.data.lhs];
        const source = self.sema.diags.source_manager.getFile(self.sema.source_id).?.content;
        try self.drop_flags.put(source[token.start..token.end], initialized);
        try self.cleanup_stack.append(self.allocator, .{ .auto_drop = .{
            .address = address,
            .initialized = initialized,
            .type_id = type_id,
            .declaration = declaration,
        } });
    }

    pub fn markMoved(self: *LirBuilder, node_index: Node.Index) !void {
        try self.setDropFlag(node_index, 0);
    }

    pub fn markInitialized(self: *LirBuilder, node_index: Node.Index) !void {
        try self.setDropFlag(node_index, 1);
    }

    fn setDropFlag(self: *LirBuilder, node_index: Node.Index, value: u64) !void {
        const node = self.sema.ast_tree.nodes.get(node_index);
        if (node.tag != .identifier) return;
        const token = self.sema.ast_tree.tokens[node.main_token];
        const source = self.sema.diags.source_manager.getFile(self.sema.source_id).?.content;
        const address = self.drop_flags.get(source[token.start..token.end]) orelse return;
        const bool_type = try self.sema.type_pool.internPrimitive(.bool_type);
        const flag = try self.emitInst(.{ .opcode = .const_i, .type_id = bool_type, .data = .{ .const_i = value } });
        _ = try self.emitInst(.{
            .opcode = .store,
            .type_id = bool_type,
            .data = .{ .store = .{ .ptr = address, .val = flag } },
        });
    }

    pub fn nextSyntheticLocal(self: *LirBuilder) u32 {
        const result = self.synthetic_local_counter;
        self.synthetic_local_counter -= 1;
        return result;
    }

    pub fn emitCleanups(self: *LirBuilder, first: usize, is_error: bool) !void {
        var index = self.cleanup_stack.items.len;
        while (index > first) {
            index -= 1;
            const cleanup = self.cleanup_stack.items[index];
            switch (cleanup) {
                .explicit => |entry| {
                    if (entry.error_only and !is_error) continue;
                    _ = try self.lowerNode(entry.node_index);
                },
                .auto_drop => |entry| {
                    try self.emitAutoDrop(entry.address, entry.initialized, entry.type_id);
                },
            }
        }
    }

    /// The cleanups of `return result` where the result is an error union:
    /// its tag says when the program runs whether the errdefers run.
    pub fn emitReturnedUnionCleanups(self: *LirBuilder, result: Inst.Index) !void {
        var index = self.cleanup_stack.items.len;
        while (index > 0) {
            index -= 1;
            switch (self.cleanup_stack.items[index]) {
                .explicit => |entry| {
                    if (!entry.error_only) {
                        _ = try self.lowerNode(entry.node_index);
                        continue;
                    }
                    const failed = try self.emitInst(.{
                        .opcode = .error_test,
                        .type_id = try self.sema.type_pool.internPrimitive(.bool_type),
                        .data = .{ .error_test = result },
                    });
                    const run_block = try self.newBlock();
                    const after_block = try self.newBlock();
                    _ = try self.emitInst(.{
                        .opcode = .condbr,
                        .type_id = 0,
                        .data = .{ .condbr = .{ .cond = failed, .true_dest = run_block, .false_dest = after_block } },
                    });
                    self.current_block = run_block;
                    _ = try self.lowerNode(entry.node_index);
                    _ = try self.emitInst(.{ .opcode = .br, .type_id = 0, .data = .{ .br = .{ .dest = after_block } } });
                    self.current_block = after_block;
                },
                .auto_drop => |entry| try self.emitAutoDrop(entry.address, entry.initialized, entry.type_id),
            }
        }
    }

    fn emitAutoDrop(self: *LirBuilder, address: Inst.Index, initialized: Inst.Index, type_id: Type.Id) !void {
        const method = self.sema.aggregateMethod(type_id, "deinit") orelse return;
        const bool_type = try self.sema.type_pool.internPrimitive(.bool_type);
        const condition = try self.emitInst(.{
            .opcode = .load,
            .type_id = bool_type,
            .data = .{ .load = .{ .ptr = initialized } },
        });
        const drop_block = try self.newBlock();
        const end_block = try self.newBlock();
        _ = try self.emitInst(.{
            .opcode = .condbr,
            .type_id = 0,
            .data = .{ .condbr = .{ .cond = condition, .true_dest = drop_block, .false_dest = end_block } },
        });
        self.current_block = drop_block;
        const value = try self.emitInst(.{
            .opcode = .load,
            .type_id = type_id,
            .data = .{ .load = .{ .ptr = address } },
        });
        const function_type = blk: {
            const SemaType = @TypeOf(self.sema.*);
            const method_sema: *SemaType = @ptrFromInt(method.analysis_address);
            const declaration = method_sema.ast_tree.nodes.get(method.declaration);
            break :blk method_sema.node_types.get(method.declaration) orelse method_sema.node_types.get(declaration.data.lhs) orelse return;
        };
        const function_symbol = try self.emitInst(.{
            .opcode = .func_sym,
            .type_id = function_type,
            .data = .{ .func_sym = try self.lir.internModuleSymbol(method.module_id, method.qualified_name) },
        });
        const arguments_start: u32 = @intCast(self.lir.extra_data.items.len);
        try self.lir.extra_data.append(self.allocator, value);
        const void_type = try self.sema.type_pool.internPrimitive(.void_type);
        _ = try self.emitInst(.{
            .opcode = .call,
            .type_id = void_type,
            .data = .{ .call = .{ .func = function_symbol, .args_start = arguments_start, .args_count = 1 } },
        });
        _ = try self.emitInst(.{ .opcode = .br, .type_id = 0, .data = .{ .br = .{ .dest = end_block } } });
        self.current_block = end_block;
    }

    fn currentBlockTerminated(self: *const LirBuilder) bool {
        const block_index = self.current_block orelse return false;
        const instructions = self.lir.blocks.items[block_index].insts.items;
        if (instructions.len == 0) return false;
        return switch (self.lir.insts.items[instructions[instructions.len - 1]].opcode) {
            .br, .condbr, .ret, .ret_slice, .ret_error, .ret_error_union, .ret_error_slice, .ret_error_union_slice, .unreachable_inst => true,
            else => false,
        };
    }

    pub fn currentBlockTerminatedPublic(self: *const LirBuilder) bool {
        return self.currentBlockTerminated();
    }

    fn hasRuntimeValue(self: *const LirBuilder, type_id: Type.Id) bool {
        const ty = self.sema.type_pool.get(type_id);
        return !(ty.data == .primitive and (ty.data.primitive == .void_type or ty.data.primitive == .noreturn_type));
    }

    pub fn hasRuntimeValuePublic(self: *const LirBuilder, type_id: Type.Id) bool {
        return self.hasRuntimeValue(type_id);
    }

    pub fn printLir(self: *LirBuilder) void {
        std.debug.print("=== LIR DUMP ===\n", .{});
        for (self.lir.blocks.items, 0..) |blk, blk_idx| {
            std.debug.print("Block {d}:\n", .{blk_idx});
            for (blk.insts.items) |inst_idx| {
                const inst = self.lir.insts.items[inst_idx];
                std.debug.print("  %{d} = {s} ", .{ inst_idx, @tagName(inst.opcode) });
                switch (inst.opcode) {
                    .const_i => std.debug.print("{d}", .{inst.data.const_i}),
                    .const_f => std.debug.print("{d}", .{inst.data.const_f}),
                    .aggregate_copy => std.debug.print("value: %{d}", .{inst.data.aggregate_copy}),
                    .memory_copy => std.debug.print("destination: %{d}, source: %{d}, size: {d}", .{
                        inst.data.memory_copy.destination,
                        inst.data.memory_copy.source,
                        inst.data.memory_copy.size,
                    }),
                    .add => std.debug.print("%{d}, %{d}", .{ inst.data.add.lhs, inst.data.add.rhs }),
                    .sub => std.debug.print("%{d}, %{d}", .{ inst.data.sub.lhs, inst.data.sub.rhs }),
                    .mul => std.debug.print("%{d}, %{d}", .{ inst.data.mul.lhs, inst.data.mul.rhs }),
                    .div => std.debug.print("%{d}, %{d}", .{ inst.data.div.lhs, inst.data.div.rhs }),
                    .rem => std.debug.print("%{d}, %{d}", .{ inst.data.rem.lhs, inst.data.rem.rhs }),
                    .bit_and => std.debug.print("%{d}, %{d}", .{ inst.data.bit_and.lhs, inst.data.bit_and.rhs }),
                    .bit_or => std.debug.print("%{d}, %{d}", .{ inst.data.bit_or.lhs, inst.data.bit_or.rhs }),
                    .bit_xor => std.debug.print("%{d}, %{d}", .{ inst.data.bit_xor.lhs, inst.data.bit_xor.rhs }),
                    .shl => std.debug.print("%{d}, %{d}", .{ inst.data.shl.lhs, inst.data.shl.rhs }),
                    .shr => std.debug.print("%{d}, %{d}", .{ inst.data.shr.lhs, inst.data.shr.rhs }),
                    .icmp => std.debug.print("{s} %{d}, %{d}", .{ @tagName(inst.data.icmp.predicate), inst.data.icmp.lhs, inst.data.icmp.rhs }),
                    .addr => std.debug.print("local_{d}", .{inst.data.addr}),
                    .alloca => std.debug.print("local_{d}, size: {d}, align: {d}", .{ inst.data.alloca.id, inst.data.alloca.size, inst.data.alloca.alignment }),
                    .load => std.debug.print("ptr: %{d}", .{inst.data.load.ptr}),
                    .store => std.debug.print("ptr: %{d}, val: %{d}", .{ inst.data.store.ptr, inst.data.store.val }),
                    .gep => std.debug.print("base: %{d}, index: %{d}, stride: {d}", .{ inst.data.gep.base, inst.data.gep.index, inst.data.gep.stride }),
                    .br => std.debug.print("dest: block_{d}", .{inst.data.br.dest}),
                    .condbr => std.debug.print("cond: %{d}, true_dest: block_{d}, false_dest: block_{d}", .{ inst.data.condbr.cond, inst.data.condbr.true_dest, inst.data.condbr.false_dest }),
                    .syscall => std.debug.print("args: extra[{d}]", .{inst.data.syscall}),
                    .ret => if (inst.data.ret) |r| std.debug.print("val: %{d}", .{r}) else std.debug.print("void", .{}),
                    .ret_slice => std.debug.print("ptr: %{d}, len: %{d}", .{ inst.data.ret_slice.ptr, inst.data.ret_slice.len }),
                    .ret_error => std.debug.print("tag: %{d}", .{inst.data.ret_error}),
                    .ret_error_union => std.debug.print("value: %{d}", .{inst.data.ret_error_union}),
                    .ret_error_slice => std.debug.print("ptr: %{d}, len: %{d}", .{ inst.data.ret_error_slice.ptr, inst.data.ret_error_slice.len }),
                    .ret_error_union_slice => std.debug.print("value: %{d}, len: %{d}", .{ inst.data.ret_error_union_slice.source, inst.data.ret_error_union_slice.len }),
                    .error_test => std.debug.print("value: %{d}", .{inst.data.error_test}),
                    .error_payload => std.debug.print("value: %{d}", .{inst.data.error_payload}),
                    .error_payload_part => std.debug.print("value: %{d}, part: {d}", .{ inst.data.error_payload_part.source, inst.data.error_payload_part.part }),
                    else => std.debug.print("...", .{}),
                }
                std.debug.print(" (type: {d})\n", .{inst.type_id});
            }
        }
        std.debug.print("================\n", .{});
    }
};

test "lowering: a slice in storage is two words, written and read together" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const source: [:0]const u8 =
        \\fn length(flag: bool) -> usize {
        \\    var text: []const u8 = ""
        \\    if flag { text = "hello" }
        \\    return text.length
        \\}
    ;

    var sm = @import("../source/source_manager.zig").SourceManager.init(allocator);
    _ = try sm.addFile("<test>", source);
    var diags = @import("../source/diagnostics.zig").DiagnosticEngine.init(allocator, &sm);
    var lexer = @import("../syntax/lexer.zig").Lexer.init(source);
    var tokens = std.ArrayList(@import("../syntax/token.zig").Token).empty;
    while (true) {
        const token = lexer.next();
        try tokens.append(allocator, token);
        if (token.tag == .eof) break;
    }
    var parser = @import("../syntax/parser.zig").Parser.init(allocator, tokens.items, &diags, 0);
    const tree = try parser.parse();
    var type_pool = TypePool.init(allocator);
    var root_scope = @import("../semantic/scope.zig").Scope.init(allocator, null);
    var sema = Sema.init(allocator, tree, 0, &diags, &type_pool, &root_scope);
    try sema.analyze();
    var builder = LirBuilder.init(allocator, &sema, false, true);
    try builder.generate();
    try std.testing.expectEqual(@as(u32, 0), diags.error_count);

    // One 16-byte block for `text`; each of the two writes stores the pointer
    // and the length; the read loads both.
    const length_type = try type_pool.internSizeInt(false);
    var blocks: u32 = 0;
    var slice_stores: u32 = 0;
    var length_stores: u32 = 0;
    var slice_loads: u32 = 0;
    var length_loads: u32 = 0;
    for (builder.lir.insts.items) |inst| {
        const is_slice = slices.isSlice(&builder, inst.type_id);
        switch (inst.opcode) {
            .alloca => {
                if (is_slice and inst.data.alloca.size == slices.storage_size) blocks += 1;
            },
            .store => {
                if (is_slice) slice_stores += 1;
                if (inst.type_id == length_type and builder.lir.insts.items[inst.data.store.ptr].opcode == .gep) length_stores += 1;
            },
            .load => {
                if (is_slice) slice_loads += 1;
                if (inst.type_id == length_type and builder.lir.insts.items[inst.data.load.ptr].opcode == .gep) length_loads += 1;
            },
            else => {},
        }
    }
    try std.testing.expectEqual(@as(u32, 1), blocks);
    try std.testing.expectEqual(@as(u32, 2), slice_stores);
    try std.testing.expectEqual(@as(u32, 2), length_stores);
    try std.testing.expectEqual(@as(u32, 1), slice_loads);
    try std.testing.expectEqual(@as(u32, 1), length_loads);
}

test "lowering: an undefined aggregate has storage" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const source: [:0]const u8 =
        \\const Tables = struct { count: usize, values: [4]u8, }
        \\fn count() -> usize {
        \\    var tables: Tables = undefined
        \\    tables.count = 3
        \\    return tables.count
        \\}
    ;

    var sm = @import("../source/source_manager.zig").SourceManager.init(allocator);
    _ = try sm.addFile("<test>", source);
    var diags = @import("../source/diagnostics.zig").DiagnosticEngine.init(allocator, &sm);
    var lexer = @import("../syntax/lexer.zig").Lexer.init(source);
    var tokens = std.ArrayList(@import("../syntax/token.zig").Token).empty;
    while (true) {
        const token = lexer.next();
        try tokens.append(allocator, token);
        if (token.tag == .eof) break;
    }
    var parser = @import("../syntax/parser.zig").Parser.init(allocator, tokens.items, &diags, 0);
    const tree = try parser.parse();
    var type_pool = TypePool.init(allocator);
    var root_scope = @import("../semantic/scope.zig").Scope.init(allocator, null);
    var sema = Sema.init(allocator, tree, 0, &diags, &type_pool, &root_scope);
    try sema.analyze();
    var builder = LirBuilder.init(allocator, &sema, false, true);
    try builder.generate();
    try std.testing.expectEqual(@as(u32, 0), diags.error_count);

    // The variable holds the address of a block of the struct's size, not 0.
    var blocks: u32 = 0;
    for (builder.lir.insts.items) |inst| {
        if (inst.opcode == .alloca and inst.data.alloca.size == 16 and inst.data.alloca.alignment == 8) blocks += 1;
    }
    try std.testing.expectEqual(@as(u32, 1), blocks);
}

test "lowering: a variable owns its aggregate; assigning copies the bytes" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const source: [:0]const u8 =
        \\const Point = struct { x: usize, y: usize, }
        \\fn move(start: Point) -> usize {
        \\    var first = Point.{ .x = 1, .y = 2 }
        \\    var second = first
        \\    var third = start
        \\    third = second
        \\    second.x = 10
        \\    return first.x + third.x
        \\}
    ;

    var sm = @import("../source/source_manager.zig").SourceManager.init(allocator);
    _ = try sm.addFile("<test>", source);
    var diags = @import("../source/diagnostics.zig").DiagnosticEngine.init(allocator, &sm);
    var lexer = @import("../syntax/lexer.zig").Lexer.init(source);
    var tokens = std.ArrayList(@import("../syntax/token.zig").Token).empty;
    while (true) {
        const token = lexer.next();
        try tokens.append(allocator, token);
        if (token.tag == .eof) break;
    }
    var parser = @import("../syntax/parser.zig").Parser.init(allocator, tokens.items, &diags, 0);
    const tree = try parser.parse();
    var type_pool = TypePool.init(allocator);
    var root_scope = @import("../semantic/scope.zig").Scope.init(allocator, null);
    var sema = Sema.init(allocator, tree, 0, &diags, &type_pool, &root_scope);
    try sema.analyze();
    var builder = LirBuilder.init(allocator, &sema, false, true);
    try builder.generate();
    try std.testing.expectEqual(@as(u32, 0), diags.error_count);

    // `second` and `third` are copies of the places they are initialized
    // from (the literal is `first`'s own storage); `third = second` copies
    // 16 bytes into `third`'s storage.
    var copies: u32 = 0;
    var byte_copies: u32 = 0;
    for (builder.lir.insts.items) |inst| {
        if (inst.opcode == .aggregate_copy) copies += 1;
        if (inst.opcode == .memory_copy and inst.data.memory_copy.size == 16) byte_copies += 1;
    }
    try std.testing.expectEqual(@as(u32, 2), copies);
    try std.testing.expectEqual(@as(u32, 1), byte_copies);
}
