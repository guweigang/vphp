module vphp

import vphp.zend

type GetClassEntryFn = fn (string) voidptr

__global (
	vphp_get_class_entry_fn GetClassEntryFn
)

fn init() {
	// SAFETY: C interop block with valid pointer arguments
	unsafe {
		vphp_get_class_entry_fn = nil
	}
}

pub fn register_class_entry_lookup(f GetClassEntryFn) {
	// SAFETY: C interop block with valid pointer arguments
	unsafe {
		vphp_get_class_entry_fn = f
	}
}

fn cached_class_entry(name string) voidptr {
	lookup := vphp_get_class_entry_fn
	if lookup == unsafe { nil } {
		return unsafe { nil }
	}
	return lookup(name)
}

// enum_case_to_v resolves a case of the exported enum by name, independent of its PHP backing value.
pub fn (obj ZendObject) enum_case_to_v[T]() !T {
	$if T is $enum {
		type_name := php_enum_class_name(unsafe { T(0) })
		ce := C.vphp_find_loaded_class_entry(&char(type_name.str), type_name.len)
		if !obj.is_valid() || ce == unsafe { nil }
			|| !zend.object_is_instance_of(obj.raw_ptr(), ce) {
			return error('expected a PHP enum case of ${type_name}')
		}
		name := obj.prop_borrowed('name').to_string()
		$for item in T.values {
			case_ := unsafe { T(item.value) }
			if name == php_enum_case_name(case_, item.name) {
				return case_
			}
		}
		return error('unknown PHP enum case ${type_name}::${name}')
	} $else {
		$compile_error('enum_case_to_v needs a V enum')
	}
}

// ======== Zend Value -> V 转换 API ========

// 便捷转换：array => map<string,string>（无效/null/undef 返回空 map）
pub fn (v ZVal) to_string_map() map[string]string {
	if !v.is_valid() || v.is_null() || v.is_undef() || !v.is_array() {
		return map[string]string{}
	}
	return v.foreach_with_ctx[map[string]string](map[string]string{}, fn (key ZVal, val ZVal, mut acc map[string]string) {
		acc[key.to_string()] = val.to_string()
	})
}

// 便捷转换：array => []string（无效/null/undef 返回空数组）
pub fn (v ZVal) to_string_list() []string {
	if !v.is_valid() || v.is_null() || v.is_undef() || !v.is_array() {
		return []string{}
	}
	return v.foreach_with_ctx[[]string]([]string{}, fn (_ ZVal, val ZVal, mut acc []string) {
		acc << val.to_string()
	})
}

// 将 Zend Value 转换为明确的 V 类型（严格校验类型）
pub fn (v ZVal) to_v[T]() !T {
	$if T is PhpInterfaceValue {
		mut value := T{}
		value.bind_php_interface_zval(v)!
		return value
	}
	$if T is $enum {
		if v.is_numeric() {
			return unsafe { T(v.to_int()) }
		}
		if v.is_object() {
			if case_value := ZendObject.from_zval(v).enum_case_to_v[T]() {
				return case_value
			}
			obj := PhpObject.from_zval(v) or {
				return error('expected enum object, failed to cast')
			}
			val_prop := obj.prop('value')
			if val_prop.is_numeric() {
				return unsafe { T(val_prop.to_int()) }
			}
			return error('expected BackedEnum with integer value, got non-numeric value')
		}
		return error('type mismatch: expected enum (int or BackedEnum), got ${v.type_name()}')
	}
	$if T is $struct {
		if v.is_object() {
			mut v_name := typeof[T]().name.trim_left('&')
			if v_name.contains('.') {
				v_name = v_name.all_after_last('.')
			}
			ce := cached_class_entry(v_name)
			if ce != unsafe { nil } // SAFETY: nil literal in unsafe context

			{
				zend_obj := ZendObject.from_zval(v)
				if zend.object_is_instance_of(zend_obj.raw_ptr(), ce) {
					ptr := zend_obj.bound_v_ptr()
					if ptr != unsafe { nil } // SAFETY: nil literal in unsafe context

					{
						$if T is $pointer {
							return unsafe { T(ptr) }
						} $else {
							return unsafe { *(&T(ptr)) }
						}
					}
				}
			}
		}
		return error('type mismatch: expected object bound to struct ${typeof[T]().name}')
	}
	$if T is ZVal {
		return v
	}
	$if T is RequestBorrowedZBox {
		return RequestBorrowedZBox.of(v)
	}
	$if T is RequestOwnedZBox {
		return RequestOwnedZBox.of(v)
	}
	$if T is PersistentOwnedZBox {
		return PersistentOwnedZBox.of(v)
	}
	$if T is bool {
		if !v.is_bool() {
			return error('type mismatch: expected bool, got ${v.type_name()}')
		}
		return v.to_bool()
	}
	$if T is int {
		if !v.is_numeric() {
			return error('type mismatch: expected int, got ${v.type_name()}')
		}
		return v.to_int()
	}
	$if T is i64 {
		if !v.is_numeric() {
			return error('type mismatch: expected i64, got ${v.type_name()}')
		}
		return v.to_i64()
	}
	$if T is f64 || T is f32 {
		if !v.is_numeric() {
			return error('type mismatch: expected ${typeof[T]().name}, got ${v.type_name()}')
		}
		wide := v.to_f64()
		return T(wide)
	}
	$if T is string {
		if !v.is_string() {
			return error('type mismatch: expected string, got ${v.type_name()}')
		}
		return v.get_string()
	}
	$if T is []string {
		if !v.is_array() {
			return error('type mismatch: expected array<string>, got ${v.type_name()}')
		}
		return v.to_string_list()
	}
	$if T is []int {
		if !v.is_array() {
			return error('type mismatch: expected array<int>, got ${v.type_name()}')
		}
		mut out := []int{}
		out = v.foreach_with_ctx[[]int](out, fn (_ ZVal, val ZVal, mut acc []int) {
			acc << val.to_int()
		})
		return out
	}
	$if T is []i64 {
		if !v.is_array() {
			return error('type mismatch: expected array<i64>, got ${v.type_name()}')
		}
		mut out := []i64{}
		out = v.foreach_with_ctx[[]i64](out, fn (_ ZVal, val ZVal, mut acc []i64) {
			acc << val.to_i64()
		})
		return out
	}
	$if T is []f64 {
		if !v.is_array() {
			return error('type mismatch: expected array<f64>, got ${v.type_name()}')
		}
		mut out := []f64{}
		out = v.foreach_with_ctx[[]f64](out, fn (_ ZVal, val ZVal, mut acc []f64) {
			acc << val.to_f64()
		})
		return out
	}
	$if T is []bool {
		if !v.is_array() {
			return error('type mismatch: expected array<bool>, got ${v.type_name()}')
		}
		mut out := []bool{}
		out = v.foreach_with_ctx[[]bool](out, fn (_ ZVal, val ZVal, mut acc []bool) {
			acc << val.to_bool()
		})
		return out
	}
	$if T is []ZVal {
		if !v.is_array() {
			return error('type mismatch: expected array<ZVal>, got ${v.type_name()}')
		}
		mut out := []ZVal{}
		out = v.foreach_with_ctx[[]ZVal](out, fn (_ ZVal, val ZVal, mut acc []ZVal) {
			acc << val
		})
		return out
	}
	$if T is map[string]string {
		if !v.is_array() {
			return error('type mismatch: expected map<string,string>, got ${v.type_name()}')
		}
		return v.to_string_map()
	}
	$if T is map[string]int {
		if !v.is_array() {
			return error('type mismatch: expected map<string,int>, got ${v.type_name()}')
		}
		mut out := map[string]int{}
		out = v.foreach_with_ctx[map[string]int](out, fn (key ZVal, val ZVal, mut m map[string]int) {
			m[key.to_string()] = val.to_int()
		})
		return out
	}
	$if T is map[string]f64 {
		if !v.is_array() {
			return error('type mismatch: expected map<string,f64>, got ${v.type_name()}')
		}
		mut out := map[string]f64{}
		out = v.foreach_with_ctx[map[string]f64](out, fn (key ZVal, val ZVal, mut m map[string]f64) {
			m[key.to_string()] = val.to_f64()
		})
		return out
	}
	$if T is map[string]ZVal {
		if !v.is_array() {
			return error('type mismatch: expected map<string,ZVal>, got ${v.type_name()}')
		}
		mut out := map[string]ZVal{}
		out = v.foreach_with_ctx[map[string]ZVal](out, fn (key ZVal, val ZVal, mut m map[string]ZVal) {
			m[key.to_string()] = val
		})
		return out
	}
	$if T is $sumtype {
		$for variant in T.variants {
			$if variant.typ is bool {
				if v.is_bool() {
					return T(v.to_bool())
				}
			}
			$if variant.typ is int {
				if v.is_numeric() {
					return T(v.to_int())
				}
			}
			$if variant.typ is i64 {
				if v.is_numeric() {
					return T(v.to_i64())
				}
			}
			$if variant.typ is f64 {
				if v.is_numeric() {
					return T(v.to_f64())
				}
			}
			$if variant.typ is string {
				if v.is_string() {
					return T(v.to_string())
				}
			}
			$if variant.typ is []string {
				if v.is_array() {
					if list := v.to_v[[]string]() {
						return T(list)
					}
				}
			}
			$if variant.typ is []int {
				if v.is_array() {
					if list := v.to_v[[]int]() {
						return T(list)
					}
				}
			}
			$if variant.typ is []i64 {
				if v.is_array() {
					if list := v.to_v[[]i64]() {
						return T(list)
					}
				}
			}
			$if variant.typ is []f64 {
				if v.is_array() {
					if list := v.to_v[[]f64]() {
						return T(list)
					}
				}
			}
			$if variant.typ is []bool {
				if v.is_array() {
					if list := v.to_v[[]bool]() {
						return T(list)
					}
				}
			}
			$if variant.typ is PhpValue {
				return T(PhpValue.from_zval(v))
			}
			$if variant.typ is PhpObject {
				if obj := PhpObject.from_zval(v) {
					return T(obj)
				}
			}
			$if variant.typ is PhpArray {
				if arr := PhpArray.from_zval(v) {
					return T(arr)
				}
			}
			$if variant.typ is $struct {
				if v.is_object() {
					mut v_name := typeof(variant.typ).name
					if v_name.contains('.') {
						v_name = v_name.all_after_last('.')
					}
					ce := cached_class_entry(v_name)
					if ce != unsafe { nil } // SAFETY: nil literal in unsafe context

					{
						zend_obj := ZendObject.from_zval(v)
						eq := zend.object_is_instance_of(zend_obj.raw_ptr(), ce)
						if eq {
							ptr := zend_obj.bound_v_ptr()
							if ptr != unsafe { nil } // SAFETY: nil literal in unsafe context

							{
								mut value := $zero(variant.typ)
								unsafe {
									C.memcpy(&value, ptr, sizeof(value))
								}
								return T(value)
							}
						}
					}
				}
			}
			$if variant.typ is $enum {
				enum_type := $zero(variant.typ)
				if item := read_sumtype_enum(v, enum_type) {
					return T(item)
				}
			}
		}
		return error('no matching variant found in sumtype ${typeof[T]().name} for zval of type ${v.type_name()}')
	}
	return error('unsupported to_v conversion for requested type')
}

fn read_sumtype_enum[E](v ZVal, _ E) ?E {
	ce := cached_class_entry(typeof[E]().name.all_after_last('.'))
	if ce != unsafe { nil }
		&& (!v.is_object() || !zend.object_is_instance_of(ZendObject.from_zval(v).raw_ptr(), ce)) {
		return none
	}
	value := v.to_v[E]() or { return none }
	$for enum_case in E.values {
		if value == enum_case.value {
			return value
		}
	}
	return none
}
