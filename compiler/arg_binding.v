module compiler

import compiler.syntax as ast
import compiler.php_types
import compiler.repr

struct PhpArgSetup {
	lines []string
	names []string
}

enum PhpArgBindingKind {
	single
	params_struct
}

struct PhpArgBinding {
	kind          PhpArgBindingKind
	var_name      string
	arg           repr.PhpArgRepr
	params_struct ParamsStructBinding
	php_index     int
}

struct PhpSingleArgBinding {
	arg              repr.PhpArgRepr
	var_name         string
	index            int
	allow_raw_object bool
}

fn is_context_arg_type(v_type string) bool {
	return v_type == 'Context' || v_type == 'vphp.Context'
}

fn needs_php_args(args []repr.PhpArgRepr) bool {
	for arg in args {
		if !is_context_arg_type(arg.v_type) {
			return true
		}
	}
	return false
}

fn gen_php_args_lines(args []repr.PhpArgRepr, returns_voidptr bool) []string {
	if !needs_php_args(args) {
		return []
	}
	mut lines := []string{}
	if args.any(it.is_variadic && !php_types.accepts_named_variadic(it.v_type, true)) {
		lines << '    if !ctx.reject_named_variadic_args() {'
		lines << '        ${arg_return_stmt(returns_voidptr)}'
		lines << '    }'
	}
	has_php_defaults := args.any(it.use_php_default)
	helper := if has_php_defaults { 'args_with_php_defaults' } else { 'args_with_meta' }
	lines << '    php_args := ctx.${helper}(['
	mut php_index := 0
	for arg in args {
		if is_context_arg_type(arg.v_type) {
			continue
		}
		use_default := if arg.use_php_default {
			', use_php_default: true'
		} else {
			''
		}
		attributes := if arg.attributes.len > 0 {
			', attributes: ${php_attributes_literal(arg.attributes)}'
		} else {
			''
		}
		lines << '        vphp.PhpArgMeta{ index: ${php_index}, name: ${v_single_quote(arg.name)}${attributes}${use_default} },'
		php_index++
	}
	if has_php_defaults {
		lines << '    ]) or {'
		lines << '        ${arg_return_stmt(returns_voidptr)}'
		lines << '    }'
	} else {
		lines << '    ])'
	}
	return lines
}

fn arg_return_stmt(returns_voidptr bool) string {
	return if returns_voidptr {
		'return unsafe { nil }'
	} else {
		'return'
	}
}

fn PhpSingleArgBinding.new(arg repr.PhpArgRepr, var_name string, index int, allow_raw_object bool) PhpSingleArgBinding {
	return PhpSingleArgBinding{
		arg:              arg
		var_name:         var_name
		index:            index
		allow_raw_object: allow_raw_object
	}
}

fn (binding PhpSingleArgBinding) read() PhpArgRead {
	return PhpArgRead.new(binding.arg, binding.index)
}

fn (binding PhpSingleArgBinding) render_semantic_lines(returns_voidptr bool) ?[]string {
	return binding.read().semantic_lines(binding.var_name, returns_voidptr)
}

fn build_php_arg_bindings(args []repr.PhpArgRepr) []PhpArgBinding {
	mut bindings := []PhpArgBinding{}
	mut i := 0
	mut php_index := 0
	for i < args.len {
		arg := args[i]
		if arg.source.kind == .params_field {
			params_var := 'arg_${i}_params'
			params_arg_name := arg.source.params_arg_name
			mut fields := []repr.PhpArgRepr{}
			for i < args.len && args[i].source.kind == .params_field
				&& args[i].source.params_arg_name == params_arg_name {
				fields << args[i]
				i++
				php_index++
			}
			bindings << PhpArgBinding{
				kind:          .params_struct
				var_name:      params_var
				arg:           arg
				params_struct: ParamsStructBinding.new(params_var, arg.source.params_type, fields,
					php_index - fields.len)
				php_index:     php_index - fields.len
			}
			continue
		}
		var_name := 'arg_${i}'
		bindings << PhpArgBinding{
			kind:      .single
			var_name:  var_name
			arg:       arg
			php_index: php_index
		}
		if !is_context_arg_type(arg.v_type) {
			php_index++
		}
		i++
	}
	return bindings
}

fn build_php_arg_setup(args []repr.PhpArgRepr, returns_voidptr bool, allow_raw_object bool, module_name string, table &ast.Table) PhpArgSetup {
	if args.len > 0 && args.all(it.source.kind == .direct && !it.is_variadic
		&& !it.use_php_default && it.attributes.len == 0 && (is_context_arg_type(it.v_type)
		|| it.v_type in ['PhpValue', 'vphp.PhpValue', '?PhpValue', '?vphp.PhpValue', 'int', 'string'])) {
		return build_fixed_value_arg_setup(args)
	}
	mut lines := gen_php_args_lines(args, returns_voidptr)
	mut names := []string{}
	for binding in build_php_arg_bindings(args) {
		lines << binding.render_lines(returns_voidptr, allow_raw_object, module_name, table)
		names << binding.call_name()
	}
	return PhpArgSetup{
		lines: lines
		names: names
	}
}

// Zend places fixed named arguments in their declared slots. Read them
// directly for types whose conversions do not need parameter metadata.
fn build_fixed_value_arg_setup(args []repr.PhpArgRepr) PhpArgSetup {
	mut lines := []string{}
	mut names := []string{cap: args.len}
	mut php_index := 0
	for i, arg in args {
		if is_context_arg_type(arg.v_type) {
			names << 'ctx'
			continue
		}
		name := 'arg_${i}'
		accessor := match arg.v_type {
			'int', 'string' { 'v_arg[${arg.v_type}]' }
			'?PhpValue', '?vphp.PhpValue' { 'arg_value_opt' }
			else { 'arg_value' }
		}
		lines << '    ${name} := ctx.ex.${accessor}(${php_index})'
		names << name
		php_index++
	}
	return PhpArgSetup{
		lines: lines
		names: names
	}
}

fn (binding PhpArgBinding) call_name() string {
	return match binding.kind {
		.single {
			if binding.arg.is_variadic {
				'...${binding.var_name}'
			} else {
				binding.var_name
			}
		}
		.params_struct {
			binding.params_struct.call_name()
		}
	}
}

fn (binding PhpArgBinding) render_lines(returns_voidptr bool, allow_raw_object bool, module_name string, table &ast.Table) []string {
	return match binding.kind {
		.single {
			PhpSingleArgBinding.new(binding.arg, binding.var_name, binding.php_index,
				allow_raw_object).render_lines(returns_voidptr, module_name, table)
		}
		.params_struct {
			binding.params_struct.render_lines(returns_voidptr, module_name, table)
		}
	}
}

fn (binding PhpSingleArgBinding) render_lines(returns_voidptr bool, module_name string, table &ast.Table) []string {
	arg := binding.arg
	if lines := binding.read().checked_object_lines(binding.var_name, none, returns_voidptr, module_name, table) {
		return lines
	}
	if arg.is_variadic {
		return binding.render_semantic_lines(returns_voidptr) or { binding.render_v_value_lines() }
	}
	if is_context_arg_type(arg.v_type) {
		return ['    ${binding.var_name} := ctx']
	}
	if lines := binding.render_direct_non_optional_lines() {
		return lines
	}
	if semantic_arg_lines := binding.render_semantic_lines(returns_voidptr) {
		return semantic_arg_lines
	}
	if lines := binding.render_direct_lines() {
		return lines
	}
	if arg.v_type.starts_with('?') {
		return binding.render_v_value_lines()
	}

	argument_type := arg.v_type.trim_left('?&')
	is_sumtype_or_enum := if table != unsafe { nil } // SAFETY: nil literal in unsafe context

	{
		if sym := table.find_sym(argument_type) {
			sym.kind == .sum_type || sym.kind == .enum
		} else {
			false
		}
	} else {
		false
	}

	if !is_sumtype_or_enum {
		if lines := binding.render_raw_object_lines() {
			return lines
		}
		if lines := binding.render_ref_object_lines(returns_voidptr) {
			return lines
		}
	}
	return binding.render_v_value_lines()
}

fn (binding PhpSingleArgBinding) render_direct_non_optional_lines() ?[]string {
	arg := binding.arg
	if arg.v_type.starts_with('?') {
		return none
	}
	read := binding.read()
	direct_read_expr := read.direct_expr() or { return none }
	return ['    ${binding.var_name} := ${direct_read_expr}']
}

fn (binding PhpSingleArgBinding) render_direct_lines() ?[]string {
	read := binding.read()
	direct_read_expr := read.direct_expr() or { return none }
	return ['    ${binding.var_name} := ${direct_read_expr}']
}

fn (binding PhpSingleArgBinding) render_raw_object_lines() ?[]string {
	arg := binding.arg
	if binding.allow_raw_object {
		tm := php_types.TypeMap.get_type(arg.v_type)
		if tm.c_type == 'void*' {
			clean := arg.v_type.trim_left('?&')
			if clean == 'voidptr' || clean.starts_with('C.') {
				v_type := if arg.v_type.starts_with('&') { arg.v_type } else { '&' + arg.v_type }
				read := binding.read()
				return [
					'    ${binding.var_name} := unsafe { ${v_type}(${read.arg_expr()}.raw_obj()) }',
				]
			}
		}
	}
	return none
}

fn (binding PhpSingleArgBinding) render_ref_object_lines(returns_voidptr bool) ?[]string {
	arg := binding.arg
	if arg.v_type.starts_with('&') {
		pointee_type := arg.v_type[1..]
		read := binding.read()
		return [
			'    ${binding.var_name}_ptr := ${read.arg_expr()}.to_v_ptr[${pointee_type}]() or {',
			"        vphp.throw_exception('argument ${binding.index} must be object bound to ${pointee_type}, got ' + ${read.arg_expr()}.zval().type_name(), 0)",
			'        ${arg_return_stmt(returns_voidptr)}',
			'    }',
			'    ${binding.var_name} := unsafe { &${pointee_type}(${binding.var_name}_ptr) }',
		]
	}
	return none
}

fn (binding PhpSingleArgBinding) render_v_value_lines() []string {
	read := binding.read()
	return ['    ${binding.var_name} := ${read.v_expr()}']
}
