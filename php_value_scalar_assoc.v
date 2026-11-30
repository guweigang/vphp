module vphp

// Returns false when the detached array cannot be inspected without PHP.
pub fn (v PhpValue) detached_contains_string_pairs(expected map[string]string) bool {
	if v.value.kind != .persistent_owned {
		return false
	}
	box := v.value.persistent_owned or { return false }
	if box.kind != .dyn_data || box.dyn_data.type != .array_ || box.dyn_data.array == unsafe { nil } {
		return false
	}
	array := box.dyn_data.array
	for key, value in expected {
		if key == '' || key.contains('\x00') {
			return false
		}
		if _ := dyn_array_normalize_str_key(key) {
			return false
		}
		idx := array.str_index[key] or { return false }
		bucket := array.buckets[idx]
		if bucket.key_kind != .str_key || bucket.val.type != .string_
			|| bucket.val.string_value() != value {
			return false
		}
	}
	return true
}

// try_detached_scalar_assoc avoids materializing a PHP array when both the
// existing detached array and the incoming value contain only scalar data.
// Complex values use the regular PHP array path to preserve reference semantics.
pub fn (v PhpValue) try_detached_scalar_assoc(key string, child PhpValue) ?PhpValue {
	if key == '' || key.contains('\x00') || v.value.kind != .persistent_owned || child.value.kind == .persistent_owned {
		return none
	}
	if _ := dyn_array_normalize_str_key(key) {
		return none
	}
	box := v.value.persistent_owned or { return none }
	if box.kind != .dyn_data || box.dyn_data.type != .array_ || box.dyn_data.array == unsafe { nil } {
		return none
	}
	for bucket in box.dyn_data.array.buckets {
		if bucket.key_kind != .deleted && bucket.val.type !in [.null_, .bool_, .int_, .float_,
			.string_] {
			return none
		}
	}
	z := child.to_zval()
	if !z.is_valid() || !(z.is_null() || z.is_bool() || z.is_long() || z.is_double() || z.is_string()) {
		return none
	}
	item := DynValue.from_zval(z) or { return none }
	mut array := box.dyn_data.array.clone_boxed()
	array.set_str(key, item)
	return PhpValue.from_persistent_owned_zbox(PersistentOwnedZBox.from_dyn(dyn_value_adopt_array(array)))
}

// Missing and complex values use the PHP array lookup.
pub fn (v PhpValue) try_detached_scalar_get(key string) ?PhpValue {
	if key == '' || key.contains('\x00') || v.value.kind != .persistent_owned {
		return none
	}
	if _ := dyn_array_normalize_str_key(key) {
		return none
	}
	box := v.value.persistent_owned or { return none }
	if box.kind != .dyn_data || box.dyn_data.type != .array_ || box.dyn_data.array == unsafe { nil } {
		return none
	}
	array := box.dyn_data.array
	idx := array.str_index[key] or { return none }
	bucket := array.buckets[idx]
	if bucket.key_kind != .str_key || bucket.val.type !in [.null_, .bool_, .int_, .float_, .string_] {
		return none
	}
	mut result := PhpValue.from_request_owned_zbox(bucket.val.request_owned())
	return result.move_to_request_scope()
}
