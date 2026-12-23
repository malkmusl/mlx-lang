const std = @import("std");
const Node = @import("../../syntax/ast.zig").Node;
const Type = @import("../../semantic/type.zig").Type;
const Inst = @import("../lir.zig").Inst;
const function_lowering = @import("functions.zig");

pub fn lower(builder: anytype, node_idx: Node.Index) std.mem.Allocator.Error!?Inst.Index {
    const node = builder.sema.ast_tree.nodes.get(node_idx);
    const target = node.data.lhs;
    const extra_start = node.data.rhs;
    const num_args = builder.sema.ast_tree.extra_data[extra_start];

    if (isSyscallTarget(builder, target)) {
        var syscall_arguments = std.ArrayList(Inst.Index).empty;
        defer syscall_arguments.deinit(builder.allocator);
        var syscall_arg: u32 = 0;
        while (syscall_arg < num_args) : (syscall_arg += 1) {
            const argument_node = builder.sema.ast_tree.extra_data[extra_start + 1 + syscall_arg];
            const argument = try builder.lowerNode(argument_node) orelse return null;
            try syscall_arguments.append(builder.allocator, argument);
        }
        const syscall_start: u32 = @intCast(builder.lir.extra_data.items.len);
        try builder.lir.extra_data.append(builder.allocator, @intCast(syscall_arguments.items.len));
        try builder.lir.extra_data.appendSlice(builder.allocator, syscall_arguments.items);
        const syscall = try builder.emitInst(.{
            .opcode = .syscall,
            .type_id = builder.sema.node_types.get(node_idx) orelse 0,
            .data = .{ .syscall = syscall_start },
        });
        return syscall;
    }

    const generic_instance = builder.sema.generic_calls.get(node_idx);
    const target_inst = if (generic_instance) |generic_call|
        try builder.emitInst(.{
            .opcode = .func_sym,
            .type_id = builder.sema.node_types.get(target) orelse 0,
            .data = .{ .func_sym = try function_lowering.internGenericSymbolName(
                builder,
                generic_call.module_id,
                genericTargetName(builder, target),
                generic_call.instance_id,
            ) },
        })
    else
        try builder.lowerNode(target);

    var arguments = std.ArrayList(Inst.Index).empty;
    defer arguments.deinit(builder.allocator);
    if (implicitMethodReceiver(builder, target)) |receiver_node| {
        const receiver = try builder.lowerNode(receiver_node) orelse return null;
        try arguments.append(builder.allocator, receiver);
    }
    var i: u32 = 0;
    var runtime_args: u32 = @intCast(arguments.items.len);
    while (i < num_args) : (i += 1) {
        if (generic_instance != null and argumentIsComptime(builder, target, i)) continue;
        const argument_node = builder.sema.ast_tree.extra_data[extra_start + 1 + i];
        const errors_before = builder.sema.diags.error_count;
        const parameter_type = if (generic_instance) |generic_call|
            genericFloatParameter(builder, target, generic_call.instance_id, i)
        else
            parameterType(builder, target, i);
        const lowered_argument = if (parameter_type) |parameter|
            try builder.lowerTyped(argument_node, parameter)
        else
            try builder.lowerNode(argument_node);
        var argument = lowered_argument orelse {
            // An argument the lowering cannot translate is an error at its
            // place, not a crash of the compiler.
            if (builder.sema.diags.error_count == errors_before) try builder.refuse(argument_node, "Stage 0 cannot lower this argument");
            return null;
        };
        // A tagged optional's payload goes in an integer register (as the
        // parameter takes it), an f64's too: it is passed as the optional.
        if (parameter_type != null and builder.sema.type_pool.taggedOptionalChild(parameter_type.?) != null and
            builder.lir.insts.items[argument].type_id != parameter_type.?)
        {
            const payload = argument;
            argument = try builder.emitInst(.{ .opcode = .bitcast, .type_id = parameter_type.?, .data = .{ .bitcast = payload } });
            if (builder.slice_lengths.get(payload)) |presence| try builder.slice_lengths.put(argument, presence);
        }
        // An optional slice parameter takes two words whatever is passed
        // (null too), an optional struct's its storage.
        const argument_type = if (parameter_type != null and (isSlice(builder, parameter_type.?) or
            builder.sema.type_pool.optionalAggregateChild(parameter_type.?) != null))
            parameter_type.?
        else
            builder.sema.node_types.get(argument_node) orelse 0;
        const abi_argument = if (isAggregate(builder, argument_type))
            try builder.emitInst(.{
                .opcode = .aggregate_copy,
                .type_id = argument_type,
                .data = .{ .aggregate_copy = argument },
            })
        else
            argument;
        try arguments.append(builder.allocator, abi_argument);
        runtime_args += 1;
        if (isSlice(builder, argument_type)) {
            const length = builder.slice_lengths.get(argument) orelse {
                // A slice whose length the lowering lost is an error, not
                // a call left out of the program.
                try builder.refuse(argument_node, "Stage 0 cannot lower this slice value: its length is not known here");
                return null;
            };
            try arguments.append(builder.allocator, length);
            runtime_args += 1;
        }
    }

    const args_start = builder.lir.extra_data.items.len;
    try builder.lir.extra_data.appendSlice(builder.allocator, arguments.items);
    const type_id = builder.sema.node_types.get(node_idx) orelse 0;
    const call = try builder.emitInst(.{
        .opcode = .call,
        .type_id = type_id,
        .data = .{ .call = .{ .func = target_inst orelse 0, .args_start = @intCast(args_start), .args_count = runtime_args } },
    });
    if (isSlice(builder, type_id) or isSliceErrorUnion(builder, type_id)) {
        const length_type = try builder.sema.type_pool.internSizeInt(false);
        const length = try builder.emitInst(.{
            .opcode = .error_payload_part,
            .type_id = length_type,
            .data = .{ .error_payload_part = .{ .source = call, .part = 1 } },
        });
        try builder.slice_lengths.put(call, length);
    }
    return call;
}

fn implicitMethodReceiver(builder: anytype, target_node_index: Node.Index) ?Node.Index {
    var is_method = false;
    if (builder.sema.resolved_decls.get(target_node_index)) |declaration| {
        is_method = builder.sema.methodForDeclaration(declaration) != null;
    } else if (builder.sema.external_decls.get(target_node_index)) |external| {
        if (external.analysis_address != 0) {
            const SemaType = @TypeOf(builder.sema.*);
            const target_sema: *SemaType = @ptrFromInt(external.analysis_address);
            is_method = target_sema.methodForDeclaration(external.declaration) != null;
        }
    }
    if (!is_method) return null;
    const target = builder.sema.ast_tree.nodes.get(target_node_index);
    if (target.tag != .field_access) return null;
    if (builder.sema.type_values.get(target.data.lhs) != null) return null;
    return target.data.lhs;
}

fn isSyscallTarget(builder: anytype, target_node: Node.Index) bool {
    if (builder.sema.external_decls.get(target_node)) |external| return external.is_syscall;
    const declaration_index = builder.sema.resolved_decls.get(target_node) orelse return false;
    const declaration = builder.sema.ast_tree.nodes.get(declaration_index);
    if (declaration.tag != .fn_decl or !declaration.decl_flags.extern_decl) return false;
    if (declaration.extern_name_token == std.math.maxInt(u32)) return false;
    const token = builder.sema.ast_tree.tokens[declaration.extern_name_token];
    const source = builder.sema.diags.source_manager.getFile(builder.sema.source_id).?.content;
    const raw = source[token.start..token.end];
    return raw.len >= 2 and std.mem.eql(u8, raw[1 .. raw.len - 1], "syscall");
}

fn genericTargetName(builder: anytype, target_node: Node.Index) []const u8 {
    if (builder.sema.external_decls.get(target_node)) |external| return external.name;
    const declaration_index = builder.sema.resolved_decls.get(target_node) orelse return "generic";
    const declaration = builder.sema.ast_tree.nodes.get(declaration_index);
    const prototype = builder.sema.ast_tree.nodes.get(declaration.data.lhs);
    const token = builder.sema.ast_tree.tokens[prototype.main_token];
    const source = builder.sema.diags.source_manager.getFile(builder.sema.source_id).?.content;
    return source[token.start..token.end];
}

fn isSlice(builder: anytype, type_id: Type.Id) bool {
    return builder.sema.type_pool.isTwoWordValue(type_id);
}

fn isAggregate(builder: anytype, type_id: Type.Id) bool {
    return builder.sema.type_pool.isAggregateValue(type_id);
}

fn argumentIsComptime(builder: anytype, target_node: Node.Index, argument_offset: u32) bool {
    if (builder.sema.external_decls.get(target_node)) |external| {
        if (external.analysis_address == 0) return false;
        const SemaType = @TypeOf(builder.sema.*);
        const target_sema: *SemaType = @ptrFromInt(external.analysis_address);
        const declaration = target_sema.ast_tree.nodes.get(external.declaration);
        if (declaration.tag != .fn_decl) return false;
        const prototype = target_sema.ast_tree.nodes.get(declaration.data.lhs);
        if (argument_offset + 1 >= prototype.data.rhs) return false;
        const parameter_index = target_sema.ast_tree.extra_data[prototype.data.lhs + 1 + argument_offset];
        return target_sema.ast_tree.nodes.get(parameter_index).decl_flags.comptime_param;
    }
    const declaration_index = builder.sema.resolved_decls.get(target_node) orelse return false;
    const declaration = builder.sema.ast_tree.nodes.get(declaration_index);
    if (declaration.tag != .fn_decl) return false;
    const prototype = builder.sema.ast_tree.nodes.get(declaration.data.lhs);
    if (argument_offset + 1 >= prototype.data.rhs) return false;
    const parameter_index = builder.sema.ast_tree.extra_data[prototype.data.lhs + 1 + argument_offset];
    return builder.sema.ast_tree.nodes.get(parameter_index).decl_flags.comptime_param;
}

fn isSliceErrorUnion(builder: anytype, type_id: Type.Id) bool {
    const ty = builder.sema.type_pool.get(type_id);
    if (ty.data != .error_union) return false;
    const payload = builder.sema.type_pool.get(ty.data.error_union.payload);
    return payload.data == .pointer and payload.data.pointer.size == .Slice;
}

/// The type of parameter `index` of the function `target` names (not
/// counting a receiver passed implicitly), when it is a float (a float
/// literal passed to it has that type's bits) or an optional slice, tagged
/// or aggregate (null passed to it has a length or a presence): the
/// argument is lowered as one (lowerTyped).
fn parameterType(builder: anytype, target: Node.Index, index: u32) ?u32 {
    const function_type = builder.sema.node_types.get(target) orelse return null;
    const value = builder.sema.type_pool.get(function_type);
    if (value.data != .function) return null;
    const function = value.data.function;
    const offset: u32 = @intFromBool(implicitMethodReceiver(builder, target) != null);
    if (index + offset >= function.params_len) return null;
    const parameter = builder.sema.type_pool.extra_type_ids.items[function.params_start + index + offset];
    // null passed for an optional slice is the pair (0, 0), for a `?u32`
    // or a `?Point` an optional with presence 0 (lowerTyped).
    if (builder.sema.type_pool.get(parameter).data == .optional and
        (isSlice(builder, parameter) or builder.sema.type_pool.optionalAggregateChild(parameter) != null)) return parameter;
    const parameter_value = builder.sema.type_pool.get(parameter);
    if (parameter_value.data != .primitive) return null;
    return switch (parameter_value.data.primitive) {
        .f32_type, .f64_type => parameter,
        else => null,
    };
}

/// The type of argument `index` of a generic function's instance, when it
/// is a float: a literal given to a `T` of f32 is an f32, as to parameterType's.
fn genericFloatParameter(builder: anytype, target: Node.Index, instance_id: u32, index: u32) ?u32 {
    const SemaType = @TypeOf(builder.sema.*);
    const owner: *const SemaType = if (builder.sema.external_decls.get(target)) |external| blk: {
        if (external.analysis_address == 0) return null;
        break :blk @ptrFromInt(external.analysis_address);
    } else builder.sema;
    if (instance_id >= owner.generic_instances.items.len) return null;
    const function = builder.sema.type_pool.get(owner.generic_instances.items[instance_id].function_type).data.function;
    const offset: u32 = @intFromBool(implicitMethodReceiver(builder, target) != null);
    if (index + offset >= function.params_len) return null;
    const parameter = builder.sema.type_pool.extra_type_ids.items[function.params_start + index + offset];
    return if (builder.sema.type_pool.get(parameter).isFloat()) parameter else null;
}
