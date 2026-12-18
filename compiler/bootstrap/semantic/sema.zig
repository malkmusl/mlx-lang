const std = @import("std");
const ast = @import("../syntax/ast.zig");
const Node = ast.Node;
const Type = @import("type.zig").Type;
const TypePool = @import("type.zig").TypePool;
const Scope = @import("scope.zig").Scope;
const DiagnosticEngine = @import("../source/diagnostics.zig").DiagnosticEngine;
const Phase = @import("../source/diagnostics.zig").Phase;
const Token = @import("../syntax/token.zig").Token;
const builtin = @import("builtin.zig");
const postfix = @import("expressions/postfix.zig");
const prefix = @import("expressions/prefix.zig");
const operator_semantics = @import("expressions/operators.zig");
const module_namespace = @import("../modules/namespace.zig");
const ModuleId = @import("../modules/resolver.zig").ModuleId;
const cleanup_semantics = @import("control_flow/cleanup.zig");
const match_semantics = @import("control_flow/match.zig");
const aggregate_semantics = @import("expressions/aggregate.zig");
const aggregate_type_semantics = @import("types/aggregate.zig");
const error_set_semantics = @import("types/error_set.zig");
const optional_semantics = @import("expressions/optional.zig");
const generic_model = @import("generics/model.zig");
const conditional_semantics = @import("control_flow/conditional.zig");
const integer_semantics = @import("numbers/integer.zig");
const flow_semantics = @import("control_flow/analyze.zig");
const type_resolution = @import("types/resolve.zig");
const builtin_analysis = @import("builtins/analyze.zig");
const declaration_semantics = @import("declarations.zig");
const name_semantics = @import("expressions/names.zig");
const call_semantics = @import("expressions/call.zig");
const return_semantics = @import("control_flow/return.zig");

pub const LocalState = enum {
    uninitialized,
    initialized,
    moved,
    partially_moved,
};

const LoopContext = struct {
    label_token: u32,
    break_type: ?Type.Id = null,
};

pub const Sema = struct {
    const trace_enabled = false;
    pub const ExternalDecl = struct {
        module_id: ModuleId,
        name: []const u8,
        is_function: bool,
        is_syscall: bool,
        declaration: Node.Index,
        analysis_address: usize,
    };
    pub const DynamicField = generic_model.DynamicField;
    pub const AggregateMethod = struct {
        owner_type: Type.Id,
        name: []const u8,
        qualified_name: []const u8,
        declaration: Node.Index,
        module_id: ModuleId,
        analysis_address: usize,
    };
    pub const AggregateConstant = struct {
        owner_type: Type.Id,
        name: []const u8,
        declaration: Node.Index,
        analysis_address: usize,
    };

    allocator: std.mem.Allocator,
    ast_tree: ast.Ast,
    source_id: u32,
    diags: *DiagnosticEngine,
    type_pool: *TypePool,
    root_scope: *Scope,

    // Map from declaration Node.Index to its current local state
    local_states: std.AutoHashMap(Node.Index, LocalState),
    // Map from expression Node.Index to its resolved Type.Id
    node_types: std.AutoHashMap(Node.Index, Type.Id),
    // Comptime values materialized by builtin evaluation.
    const_values: std.AutoHashMap(Node.Index, u64),
    // Comptime evaluated type values
    type_values: std.AutoHashMap(Node.Index, Type.Id),

    resolved_decls: std.AutoHashMap(Node.Index, Node.Index),
    module_values: std.AutoHashMap(Node.Index, ModuleId),
    external_decls: std.AutoHashMap(Node.Index, ExternalDecl),
    dynamic_fields: std.AutoHashMap(Node.Index, DynamicField),
    reflected_strings: std.AutoHashMap(Node.Index, []const u8),
    generic_instances: std.ArrayList(generic_model.Instance),
    generic_calls: std.AutoHashMap(Node.Index, generic_model.Call),
    aggregate_methods: std.ArrayList(AggregateMethod),
    aggregate_constants: std.ArrayList(AggregateConstant),
    root_bindings: std.AutoHashMap(Node.Index, bool),
    module_id: ?ModuleId = null,
    import_ids: ?*const std.AutoHashMap(Node.Index, ModuleId) = null,
    module_registry: ?*const module_namespace.Registry = null,

    // The name a `const Name = struct { ... }` binds, for the aggregate
    // being analyzed as its initializer: its members name it by it.
    aggregate_binding: ?struct { init_node: Node.Index, name: []const u8 } = null,

    unsafe_depth: u32 = 0,
    eval_branch_quota: u64,
    current_return_type: ?Type.Id,
    loop_stack: std.ArrayList(LoopContext),

    pub fn init(
        allocator: std.mem.Allocator,
        ast_tree: ast.Ast,
        source_id: u32,
        diags: *DiagnosticEngine,
        type_pool: *TypePool,
        root_scope: *Scope,
    ) Sema {
        return .{
            .allocator = allocator,
            .ast_tree = ast_tree,
            .source_id = source_id,
            .diags = diags,
            .type_pool = type_pool,
            .root_scope = root_scope,
            .local_states = std.AutoHashMap(Node.Index, LocalState).init(allocator),
            .node_types = std.AutoHashMap(Node.Index, Type.Id).init(allocator),
            .const_values = std.AutoHashMap(Node.Index, u64).init(allocator),
            .type_values = std.AutoHashMap(Node.Index, Type.Id).init(allocator),
            .resolved_decls = std.AutoHashMap(Node.Index, Node.Index).init(allocator),
            .module_values = std.AutoHashMap(Node.Index, ModuleId).init(allocator),
            .external_decls = std.AutoHashMap(Node.Index, ExternalDecl).init(allocator),
            .dynamic_fields = std.AutoHashMap(Node.Index, DynamicField).init(allocator),
            .reflected_strings = std.AutoHashMap(Node.Index, []const u8).init(allocator),
            .generic_instances = std.ArrayList(generic_model.Instance).empty,
            .generic_calls = std.AutoHashMap(Node.Index, generic_model.Call).init(allocator),
            .aggregate_methods = std.ArrayList(AggregateMethod).empty,
            .aggregate_constants = std.ArrayList(AggregateConstant).empty,
            .root_bindings = std.AutoHashMap(Node.Index, bool).init(allocator),
            .unsafe_depth = 0,
            .eval_branch_quota = 1_000_000,
            .current_return_type = null,
            .loop_stack = std.ArrayList(LoopContext).empty,
        };
    }

    pub fn deinit(self: *Sema) void {
        self.local_states.deinit();
        self.node_types.deinit();
        self.const_values.deinit();
        self.type_values.deinit();
        self.resolved_decls.deinit();
        self.module_values.deinit();
        self.external_decls.deinit();
        self.dynamic_fields.deinit();
        self.reflected_strings.deinit();
        for (self.generic_instances.items) |*instance| instance.deinit(self.allocator);
        self.generic_instances.deinit(self.allocator);
        self.generic_calls.deinit();
        for (self.aggregate_methods.items) |method| self.allocator.free(method.qualified_name);
        self.aggregate_methods.deinit(self.allocator);
        self.aggregate_constants.deinit(self.allocator);
        self.root_bindings.deinit();
        self.loop_stack.deinit(self.allocator);
    }

    pub fn registerAggregateMethod(self: *Sema, owner_type: Type.Id, name: []const u8, declaration: Node.Index) !void {
        for (self.aggregate_methods.items) |method| {
            if (method.owner_type == owner_type and std.mem.eql(u8, method.name, name)) return;
        }
        const qualified = try std.fmt.allocPrint(self.allocator, "__mlx_t{d}_{s}", .{ owner_type, name });
        errdefer self.allocator.free(qualified);
        try self.aggregate_methods.append(self.allocator, .{
            .owner_type = owner_type,
            .name = name,
            .qualified_name = qualified,
            .declaration = declaration,
            .module_id = self.module_id orelse 0,
            .analysis_address = @intFromPtr(self),
        });
    }

    pub fn registerExternalAggregateMethod(self: *Sema, method: AggregateMethod) !void {
        for (self.aggregate_methods.items) |existing| {
            if (existing.owner_type == method.owner_type and std.mem.eql(u8, existing.name, method.name)) return;
        }
        const qualified = try self.allocator.dupe(u8, method.qualified_name);
        errdefer self.allocator.free(qualified);
        try self.aggregate_methods.append(self.allocator, .{
            .owner_type = method.owner_type,
            .name = method.name,
            .qualified_name = qualified,
            .declaration = method.declaration,
            .module_id = method.module_id,
            .analysis_address = method.analysis_address,
        });
    }

    pub fn aggregateMethod(self: *Sema, owner_type: Type.Id, name: []const u8) ?AggregateMethod {
        for (self.aggregate_methods.items) |method| {
            if (method.owner_type == owner_type and std.mem.eql(u8, method.name, name)) return method;
        }
        // @noncopy/@nocopy changes only ownership metadata. Methods belong to
        // the wrapped aggregate representation and remain visible through the
        // ownership-qualified type identity.
        const owner = self.type_pool.get(owner_type);
        for (self.aggregate_methods.items) |method| {
            if (!std.mem.eql(u8, method.name, name)) continue;
            const candidate = self.type_pool.get(method.owner_type);
            if (std.meta.eql(owner.data, candidate.data)) return method;
        }
        return null;
    }

    /// A method of `owner_type`, wherever the aggregate was declared: a
    /// module that meets a value of an imported aggregate (a field's, a
    /// call's result) calls its methods without naming its module.
    pub fn findAggregateMethod(self: *Sema, owner_type: Type.Id, name: []const u8) std.mem.Allocator.Error!?AggregateMethod {
        if (self.aggregateMethod(owner_type, name)) |method| return method;
        const info = self.type_pool.aggregateInfo(owner_type) orelse return null;
        if (info.owner == 0 or info.owner == @intFromPtr(self)) return null;
        const owner: *Sema = @ptrFromInt(info.owner);
        const method = owner.aggregateMethod(owner_type, name) orelse return null;
        try self.registerExternalAggregateMethod(method);
        return self.aggregateMethod(owner_type, name);
    }

    /// A constant of `owner_type`, wherever the aggregate was declared.
    pub fn findAggregateConstant(self: *Sema, owner_type: Type.Id, name: []const u8) std.mem.Allocator.Error!?AggregateConstant {
        if (self.aggregateConstant(owner_type, name)) |constant| return constant;
        const info = self.type_pool.aggregateInfo(owner_type) orelse return null;
        if (info.owner == 0 or info.owner == @intFromPtr(self)) return null;
        const owner: *Sema = @ptrFromInt(info.owner);
        const constant = owner.aggregateConstant(owner_type, name) orelse return null;
        try self.registerAggregateConstant(constant);
        return constant;
    }

    pub fn registerAggregateConstant(self: *Sema, constant: AggregateConstant) !void {
        for (self.aggregate_constants.items) |existing| {
            if (existing.owner_type == constant.owner_type and std.mem.eql(u8, existing.name, constant.name)) return;
        }
        try self.aggregate_constants.append(self.allocator, constant);
    }

    pub fn aggregateConstant(self: *Sema, owner_type: Type.Id, name: []const u8) ?AggregateConstant {
        for (self.aggregate_constants.items) |constant| {
            if (constant.owner_type == owner_type and std.mem.eql(u8, constant.name, name)) return constant;
        }
        return null;
    }

    pub fn methodForDeclaration(self: *Sema, declaration: Node.Index) ?AggregateMethod {
        for (self.aggregate_methods.items) |method| {
            // AST node indices are local to a module. Imported methods can
            // therefore share an index with an unrelated local declaration.
            if (method.analysis_address == @intFromPtr(self) and method.declaration == declaration) return method;
        }
        return null;
    }

    pub fn setAggregateBindingName(self: *Sema, init_node: Node.Index, name: []const u8) void {
        const tag = self.ast_tree.nodes.get(init_node).tag;
        if (tag != .struct_decl and tag != .enum_decl and tag != .union_decl) return;
        self.aggregate_binding = .{ .init_node = init_node, .name = name };
    }

    pub fn takeAggregateBindingName(self: *Sema, node_index: Node.Index) ?[]const u8 {
        const binding = self.aggregate_binding orelse return null;
        if (binding.init_node != node_index) return null;
        self.aggregate_binding = null;
        return binding.name;
    }

    pub fn configureModules(
        self: *Sema,
        module_id: ModuleId,
        import_ids: *const std.AutoHashMap(Node.Index, ModuleId),
        registry: *const module_namespace.Registry,
    ) void {
        self.module_id = module_id;
        self.import_ids = import_ids;
        self.module_registry = registry;
    }

    pub fn analyze(self: *Sema) !void {
        if (trace_enabled) std.debug.print("-> ENTER: Sema.analyze\n", .{});
        defer if (trace_enabled) std.debug.print("<- EXIT: Sema.analyze\n", .{});
        // Traverse the AST starting from the root
        const root_node = self.ast_tree.nodes.get(self.ast_tree.nodes.len - 1);
        if (root_node.tag != .root) return error.InvalidAst;

        const extra_start = root_node.data.lhs;
        const extra_end = root_node.data.rhs;

        var i: u32 = extra_start;
        while (i < extra_end) : (i += 1) {
            const child_idx = self.ast_tree.extra_data[i];
            if (trace_enabled) std.debug.print("   SEMA: Analyzing root child node {d}\n", .{child_idx});
            const tag = self.ast_tree.nodes.get(child_idx).tag;
            if (tag == .const_decl or tag == .var_decl) {
                if (self.root_bindings.contains(child_idx)) continue;
                try self.root_bindings.put(child_idx, false);
                _ = try self.analyzeNode(child_idx, self.root_scope);
                try self.root_bindings.put(child_idx, true);
                continue;
            }
            _ = try self.analyzeNode(child_idx, self.root_scope);
        }
    }

    pub fn declareRootBinding(self: *Sema, name: []const u8) std.mem.Allocator.Error!?Scope.Symbol {
        const root = self.ast_tree.nodes.get(self.ast_tree.nodes.len - 1);
        if (root.tag != .root) return null;
        const source = self.diags.source_manager.getFile(self.source_id).?.content;
        var index = root.data.lhs;
        while (index < root.data.rhs) : (index += 1) {
            const declaration_index = self.ast_tree.extra_data[index];
            const declaration = self.ast_tree.nodes.get(declaration_index);
            if (declaration.tag != .const_decl and declaration.tag != .var_decl) continue;
            const token = self.ast_tree.tokens[declaration.data.lhs];
            if (!std.mem.eql(u8, source[token.start..token.end], name)) continue;
            if (self.root_bindings.get(declaration_index)) |done| {
                // A binding still being analyzed: an aggregate it binds is
                // named in its own fields and methods (and in those of an
                // aggregate it points to), so its reserved type answers.
                if (done) return null;
                const init_node = self.ast_tree.extra_data[declaration.data.rhs + 1];
                const type_value = self.type_values.get(init_node) orelse return null;
                _ = type_value;
                return .{
                    .name = name,
                    .decl_node = init_node,
                    .type_id = try self.type_pool.internPrimitive(.type_type),
                    .is_const = true,
                };
            }
            try self.root_bindings.put(declaration_index, false);
            const previous_unsafe_depth = self.unsafe_depth;
            const previous_return_type = self.current_return_type;
            self.unsafe_depth = 0;
            self.current_return_type = null;
            defer {
                self.unsafe_depth = previous_unsafe_depth;
                self.current_return_type = previous_return_type;
            }
            _ = try self.analyzeNode(declaration_index, self.root_scope);
            try self.root_bindings.put(declaration_index, true);
            return self.root_scope.get(name);
        }
        return null;
    }

    pub fn analyzeNode(self: *Sema, node_idx: Node.Index, scope: *Scope) std.mem.Allocator.Error!Type.Id {
        const node = self.ast_tree.nodes.get(node_idx);
        if (trace_enabled) std.debug.print("-> ENTER: Sema.analyzeNode | Tag: {s}\n", .{@tagName(node.tag)});
        defer if (trace_enabled) std.debug.print("<- EXIT: Sema.analyzeNode | Tag: {s}\n", .{@tagName(node.tag)});

        switch (node.tag) {
            .integer_literal => {
                const ty = try self.type_pool.intern(.{ .primitive = .comptime_int_type }, .copyable);
                try self.node_types.put(node_idx, ty);
                const tok = self.ast_tree.tokens[node.main_token];
                const src = self.diags.source_manager.getFile(self.source_id).?.content;
                if (std.fmt.parseInt(u64, src[tok.start..tok.end], 0)) |value| {
                    try self.const_values.put(node_idx, value);
                } else |_| {}
                return ty;
            },
            .float_literal => {
                const ty = try self.type_pool.internPrimitive(.comptime_float_type);
                try self.node_types.put(node_idx, ty);
                return ty;
            },
            .bool_literal => {
                const ty = try self.type_pool.internPrimitive(.bool_type);
                const tok = self.ast_tree.tokens[node.main_token];
                const src = self.diags.source_manager.getFile(self.source_id).?.content;
                try self.const_values.put(node_idx, if (std.mem.eql(u8, src[tok.start..tok.end], "true")) 1 else 0);
                try self.node_types.put(node_idx, ty);
                return ty;
            },
            .null_literal, .undefined_literal => return optional_semantics.analyzeLiteral(self, node_idx),
            .string_literal => {
                const u8_type = try self.type_pool.internInt(false, 8);
                const ty = try self.type_pool.internSlice(u8_type, true);
                try self.node_types.put(node_idx, ty);
                return ty;
            },
            .pointer_type, .slice_type, .array_type, .optional_type, .error_union_type, .tuple_type => {
                const ty = try self.resolveTypeExpr(node_idx);
                try self.node_types.put(node_idx, ty);
                return ty;
            },
            .fn_type => {
                const value_type = try self.resolveTypeExpr(node_idx);
                const type_type = try self.type_pool.internPrimitive(.type_type);
                try self.type_values.put(node_idx, value_type);
                try self.node_types.put(node_idx, type_type);
                return type_type;
            },
            .struct_decl, .enum_decl, .union_decl => return aggregate_type_semantics.analyze(self, node_idx, scope),
            .error_set_decl => return error_set_semantics.analyze(self, node_idx, scope),
            .identifier, .field_access => return name_semantics.analyze(self, node_idx, scope),
            .const_decl, .var_decl, .fn_proto, .fn_decl => return declaration_semantics.analyze(self, node_idx, scope),
            .builtin_call => return self.analyzeBuiltin(node_idx, scope),
            .binary_op => return operator_semantics.analyze(self, node_idx, scope),
            .unary_op => {
                if (try postfix.analyzeUnarySuffix(self, node_idx, scope)) |type_id| return type_id;
                if (try prefix.analyze(self, node_idx, scope)) |type_id| return type_id;
                unreachable;
            },
            .array_access, .slice => return postfix.analyze(self, node_idx, scope),
            .aggregate_literal => return aggregate_semantics.analyze(self, node_idx, scope),
            .defer_stmt, .errdefer_stmt => return cleanup_semantics.analyze(self, node_idx, scope),
            .match_stmt => return match_semantics.analyze(self, node_idx, scope),
            .tuple_literal => {
                const extra_start = node.data.lhs;
                const count = self.ast_tree.extra_data[extra_start];
                var fields = std.ArrayList(TypePool.AggregateFieldInput).empty;
                defer fields.deinit(self.allocator);
                var i: u32 = 0;
                while (i < count) : (i += 1) {
                    const element_node = self.ast_tree.extra_data[extra_start + 1 + i];
                    var element_type = try self.analyzeNode(element_node, scope);
                    const element = self.type_pool.get(element_type);
                    if (element.data == .primitive and element.data.primitive == .comptime_int_type) {
                        element_type = try self.type_pool.internSizeInt(true);
                        try self.node_types.put(element_node, element_type);
                    }
                    try fields.append(self.allocator, .{ .name = "", .type_id = element_type });
                }
                const ty = self.type_pool.internAggregate(.tuple, fields.items, null, null, false) catch {
                    try self.reportError(5005, .@"comptime", self.ast_tree.tokens[node.main_token].start, "Tuple layout could not be computed");
                    return self.type_pool.internPrimitive(.void_type);
                };
                try self.node_types.put(node_idx, ty);
                return ty;
            },
            .array_literal => {
                const extra_start = node.data.lhs;
                const length_node = self.ast_tree.extra_data[extra_start];
                const element_type_node = self.ast_tree.extra_data[extra_start + 1];
                const count = self.ast_tree.extra_data[extra_start + 2];
                const element_type = try self.resolveTypeExpr(element_type_node);
                const declared_length = if (length_node == std.math.maxInt(u32))
                    @as(u64, count)
                else
                    type_resolution.comptimeInteger(self, length_node) orelse 0;
                if (declared_length != count) {
                    try self.reportError(4001, .sema, self.ast_tree.tokens[node.main_token].start, "Array literal element count does not match its declared length");
                }
                var index: u32 = 0;
                while (index < count) : (index += 1) {
                    const element_node = self.ast_tree.extra_data[extra_start + 3 + index];
                    const actual_type = try self.analyzeNode(element_node, scope);
                    if (!self.type_pool.isCoercible(actual_type, element_type)) {
                        try self.reportError(4001, .sema, self.ast_tree.tokens[self.ast_tree.nodes.get(element_node).main_token].start, "Array element does not match the declared element type");
                    }
                }
                const array_type = try self.type_pool.internArray(element_type, declared_length);
                try self.node_types.put(node_idx, array_type);
                return array_type;
            },
            .unsafe_block, .block, .while_stmt, .for_stmt, .break_stmt, .continue_stmt => return flow_semantics.analyze(self, node_idx, scope),
            .if_stmt => return conditional_semantics.analyze(self, node_idx, scope),
            .call => return call_semantics.analyze(self, node_idx, scope),
            .return_stmt => return return_semantics.analyze(self, node_idx, scope),
            else => {
                // Return a dummy type
                return 0;
            },
        }
    }

    fn analyzeBuiltin(self: *Sema, node_idx: Node.Index, scope: *Scope) std.mem.Allocator.Error!Type.Id {
        return builtin_analysis.analyze(self, node_idx, scope);
    }
    pub fn analyzeCastBuiltin(
        self: *Sema,
        kind: builtin.Kind,
        node_idx: Node.Index,
        args: []const u32,
        scope: *Scope,
        start_byte: u32,
    ) std.mem.Allocator.Error!Type.Id {
        const target_type = try self.resolveBuiltinTypeArg(args[0], scope) orelse {
            try self.reportError(4003, .sema, start_byte, "Cast target must be a type");
            return self.putBuiltinResult(node_idx, try self.type_pool.internPrimitive(.void_type));
        };
        const source_type = try self.analyzeNode(args[1], scope);
        const target = self.type_pool.get(target_type);
        const source = self.type_pool.get(source_type);

        const valid = switch (kind) {
            .intCast => target.isInteger() and source.isInteger(),
            .floatCast => target.isFloat() and source.isFloat(),
            .floatFromInt => target.isFloat() and source.isInteger(),
            .intFromFloat => target.isInteger() and source.isFloat(),
            .ptrCast, .alignCast => self.isAddressType(target_type) and self.isAddressType(source_type),
            .bitCast => blk: {
                const target_bits = self.type_pool.bitSizeOf(target_type) catch break :blk false;
                const source_bits = self.type_pool.bitSizeOf(source_type) catch break :blk false;
                break :blk target_bits == source_bits;
            },
            // An address becomes a pointer, an optional pointer or a
            // function (the function at that address).
            .ptrFromInt => self.isAddressType(target_type) and source.isInteger(),
            .enumFromInt => target.data == .@"enum" and source.isInteger(),
            else => false,
        };
        if (!valid) try self.reportError(4003, .sema, start_byte, "Invalid cast operands");
        if (valid and kind == .intCast) {
            if (self.const_values.get(args[1])) |value| {
                if (!integerValueFits(target, value)) {
                    try self.reportError(4002, .sema, start_byte, "Integer value is out of range for cast target");
                } else {
                    try self.const_values.put(node_idx, value);
                }
            }
        } else if (valid and kind == .bitCast and target.isInteger() and source.isInteger()) {
            // The same bits read at the target's signedness:
            // `@bitCast(u8, @intCast(i8, -8))` is 248.
            if (self.const_values.get(args[1])) |value| try self.const_values.put(node_idx, integer_semantics.wrapped(target, value));
        } else if (valid and (kind == .bitCast or kind == .ptrFromInt or kind == .enumFromInt)) {
            if (self.const_values.get(args[1])) |value| try self.const_values.put(node_idx, value);
        }
        if ((kind == .ptrFromInt or kind == .ptrCast) and self.unsafe_depth == 0) {
            try self.reportError(7004, .sema, start_byte, "Pointer provenance cast requires unsafe block");
        }
        return self.putBuiltinResult(node_idx, target_type);
    }

    /// A type whose value is an address: a pointer (a slice gives its
    /// pointer), a function, or an optional of either (null its zero).
    fn isAddressType(self: *Sema, type_id: Type.Id) bool {
        const value = self.type_pool.get(type_id);
        return switch (value.data) {
            .pointer, .function => true,
            .optional => |optional| switch (self.type_pool.get(optional.child_type).data) {
                .pointer, .function => true,
                else => false,
            },
            else => false,
        };
    }

    fn integerValueFits(target: Type, value: u64) bool {
        return integer_semantics.valueFits(target, value);
    }

    pub fn resolveBuiltinTypeArg(self: *Sema, node_idx: Node.Index, scope: *Scope) std.mem.Allocator.Error!?Type.Id {
        const node = self.ast_tree.nodes.get(node_idx);
        switch (node.tag) {
            .identifier => {
                const token = self.ast_tree.tokens[node.main_token];
                const src = self.diags.source_manager.getFile(self.source_id).?.content;
                if (scope.get(src[token.start..token.end]) orelse try self.declareRootBinding(src[token.start..token.end])) |symbol| {
                    if (self.type_values.get(symbol.decl_node)) |type_value| return type_value;
                }
                return try self.resolveTypeExpr(node_idx);
            },
            .pointer_type, .slice_type, .array_type, .optional_type, .error_union_type, .tuple_type, .fn_type => {
                return try type_resolution.resolveInScope(self, node_idx, scope);
            },
            .struct_decl, .enum_decl, .union_decl => {
                _ = try aggregate_type_semantics.analyze(self, node_idx, scope);
                return self.type_values.get(node_idx);
            },
            .error_set_decl => {
                _ = try error_set_semantics.analyze(self, node_idx, scope);
                return self.type_values.get(node_idx);
            },
            .builtin_call => {
                _ = try self.analyzeNode(node_idx, scope);
                return self.type_values.get(node_idx);
            },
            .field_access => {
                _ = try self.analyzeNode(node_idx, scope);
                return self.type_values.get(node_idx);
            },

            else => return null,
        }
    }

    pub fn putBuiltinResult(self: *Sema, node_idx: Node.Index, type_id: Type.Id) std.mem.Allocator.Error!Type.Id {
        try self.node_types.put(node_idx, type_id);
        return type_id;
    }

    pub fn putBoolBuiltinResult(self: *Sema, node_idx: Node.Index, value: bool) std.mem.Allocator.Error!Type.Id {
        try self.const_values.put(node_idx, @intFromBool(value));
        return self.putBuiltinResult(node_idx, try self.type_pool.internPrimitive(.bool_type));
    }

    pub fn stringLiteralContent(self: *Sema, node_idx: Node.Index) ?[]const u8 {
        const node = self.ast_tree.nodes.get(node_idx);
        if (node.tag != .string_literal) return null;
        const token = self.ast_tree.tokens[node.main_token];
        const src = self.diags.source_manager.getFile(self.source_id).?.content;
        const raw = src[token.start..token.end];
        if (raw.len < 2) return null;
        return raw[1 .. raw.len - 1];
    }

    pub fn reportError(self: *Sema, code: u32, phase: Phase, start_byte: u32, msg: []const u8) !void {
        try self.diags.report(.{
            .code = code,
            .phase = phase,
            .severity = .@"error",
            .primary_span = .{
                .file_id = self.source_id,
                .start_byte = start_byte,
                .end_byte = start_byte + 1,
            },
            .message = msg,
        });
    }

    pub fn reportWarningPublic(self: *Sema, code: u32, phase: Phase, start_byte: u32, msg: []const u8) !void {
        try self.diags.report(.{
            .code = code,
            .phase = phase,
            .severity = .warning,
            .primary_span = .{
                .file_id = self.source_id,
                .start_byte = start_byte,
                .end_byte = start_byte + 1,
            },
            .message = msg,
        });
    }

    pub fn resolveTypeExpr(self: *Sema, node_idx: Node.Index) !Type.Id {
        return type_resolution.resolve(self, node_idx);
    }
};

fn isPrimitive(ty: Type, primitive: Type.Primitive) bool {
    return ty.data == .primitive and ty.data.primitive == primitive;
}

fn testErrorCount(source: [:0]const u8) !u32 {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var sm = @import("../source/source_manager.zig").SourceManager.init(allocator);
    _ = try sm.addFile("<test>", source);
    var diags = DiagnosticEngine.init(allocator, &sm);
    var lexer = @import("../syntax/lexer.zig").Lexer.init(source);
    var tokens = std.ArrayList(Token).empty;
    while (true) {
        const token = lexer.next();
        try tokens.append(allocator, token);
        if (token.tag == .eof) break;
    }
    var parser = @import("../syntax/parser.zig").Parser.init(allocator, tokens.items, &diags, 0);
    const tree = try parser.parse();
    var pool = TypePool.init(allocator);
    var root_scope = Scope.init(allocator, null);
    var sema = Sema.init(allocator, tree, 0, &diags, &pool, &root_scope);
    try sema.analyze();
    return diags.error_count;
}

test "sema: addresses of fields and arrays preserve mutability" {
    try std.testing.expectEqual(@as(u32, 0), try testErrorCount(
        \\const Events = struct { count: usize, records: [8]u8, }
        \\fn first(events: *Events, shared: *const Events) -> usize {
        \\    var record: [8]u8 = [8]u8{ 0, 0, 0, 0, 0, 0, 0, 0 }
        \\    const bytes: [*]u8 = &record
        \\    const records: [*]u8 = &events.*.records
        \\    const count: *usize = &events.*.count
        \\    const element: *u8 = &record[1]
        \\    const target: *Events = &events.*
        \\    const seen: [*]const u8 = &shared.*.records
        \\    if bytes == records || element == bytes || target == events || seen == records { return 1 }
        \\    return count.*
        \\}
    ));
    try std.testing.expect(try testErrorCount(
        \\const Events = struct { count: usize, }
        \\fn count(shared: *const Events) -> *usize { return &shared.*.count }
    ) != 0);
    try std.testing.expect(try testErrorCount(
        \\fn one() -> usize { return 1 }
        \\fn address() -> *usize { return &one() }
    ) != 0);
}

test "sema: aggregate constants belong to their namespace" {
    try std.testing.expectEqual(@as(u32, 0), try testErrorCount(
        \\const Status = struct {
        \\    pub const OK: isize = 0
        \\    pub const LIMIT: usize = 8
        \\    pub const DOUBLE: usize = LIMIT * 2
        \\    code: isize
        \\    fn limit() -> usize { return LIMIT + Self.DOUBLE }
        \\}
        \\fn total() -> usize {
        \\    const status = Status.{ .code = Status.OK }
        \\    if status.code != 0 { return 0 }
        \\    return Status.LIMIT + Status.limit()
        \\}
    ));
    try std.testing.expect(try testErrorCount(
        \\const Status = struct { pub const LIMIT: usize = 8 }
        \\fn total() -> usize { return LIMIT }
    ) != 0);
    try std.testing.expect(try testErrorCount(
        \\const Status = struct { pub const LIMIT: usize = 8 }
        \\fn total() -> usize { return Status.OTHER }
    ) != 0);
    try std.testing.expect(try testErrorCount(
        \\const Status = struct { pub const value: usize = 8, value: usize }
    ) != 0);
    try std.testing.expect(try testErrorCount(
        \\const Names = struct { pub const first: []const u8 = "one" }
    ) != 0);
}

test "sema: module bindings can be used before their declarations" {
    try std.testing.expectEqual(@as(u32, 0), try testErrorCount(
        \\fn total(tables: *Tables) -> usize {
        \\    var local: Tables = undefined
        \\    local.count = LIMIT
        \\    return tables.*.count + local.count + DOUBLE
        \\}
        \\const DOUBLE: usize = LIMIT * 2
        \\const Tables = struct { count: usize, first: Entry }
        \\const Entry = struct { value: [LIMIT]u8 }
        \\const LIMIT: usize = 4
    ));
    try std.testing.expect(try testErrorCount(
        \\const FIRST: usize = SECOND + 1
        \\const SECOND: usize = FIRST + 1
    ) != 0);
    try std.testing.expect(try testErrorCount(
        \\fn early() -> usize {
        \\    const first = second
        \\    const second: usize = 1
        \\    return first
        \\}
    ) != 0);
}

test "sema: discards and array lengths" {
    try std.testing.expectEqual(@as(u32, 0), try testErrorCount(
        \\const WORDS: usize = 4
        \\fn count() -> usize { return WORDS }
        \\fn run() -> void {
        \\    var values: [WORDS]u8 = [4]u8{ 1, 2, 3, 4 }
        \\    var bytes: [0x10]u8 = undefined
        \\    _ = count()
        \\    _ = values
        \\    _ = bytes
        \\}
    ));
    try std.testing.expect(try testErrorCount(
        \\fn run() -> usize { return _ }
    ) != 0);
    try std.testing.expect(try testErrorCount(
        \\fn run(count: usize) -> void { var values: [count]u8 = undefined }
    ) != 0);
}

test "sema: a declaration at the end of a block has no value" {
    try std.testing.expectEqual(@as(u32, 0), try testErrorCount(
        \\fn consume(value: usize) -> void { _ = value }
        \\fn run(flag: bool) -> void {
        \\    if flag { consume(1) } else { const ignored = 2 }
        \\}
    ));
}

test "sema: only many pointers may step by an integer" {
    try std.testing.expectEqual(@as(u32, 0), try testErrorCount(
        \\fn run(p: [*]u32, n: isize) -> [*]u32 {
        \\    var q = p + n
        \\    q -= 1
        \\    q += 2
        \\    return q - n
        \\}
    ));
    try std.testing.expect((try testErrorCount(
        \\fn run(p: *u32) -> *u32 { return p + 1 }
    )) > 0);
    try std.testing.expect((try testErrorCount(
        \\fn run(p: [*]u32) -> [*]u32 { return 1 + p }
    )) > 0);
    try std.testing.expect((try testErrorCount(
        \\fn run(p: [*]u32) -> [*]u32 { return p * 2 }
    )) > 0);
}
