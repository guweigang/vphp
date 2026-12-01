module vphp

import vphp.zval

pub struct PhpArray {
mut:
	value PhpValueZBox
}

pub fn PhpArray.from_zval(z ZVal) ?PhpArray {
	if !z.is_array() {
		return none
	}
	return PhpArray{
		value: PhpValueZBox.from_zval(z)
	}
}

pub fn PhpArray.adopt_zval(z ZVal) ?PhpArray {
	if !z.is_array() {
		mut invalid := z
		invalid.release()
		return none
	}
	return PhpArray{
		value: PhpValueZBox.adopt_zval(z)
	}
}

pub fn PhpArray.must_from_zval(z ZVal) !PhpArray {
	arr := PhpArray.from_zval(z) or { return error('zval is not array') }
	return arr
}

pub fn PhpArray.new() PhpArray {
	value := RequestOwnedZBox.new_array()
	return PhpArray{
		value: PhpValueZBox.request_owned(value)
	}
}

pub fn PhpArray.new_persistent() PhpArray {
	value := PersistentOwnedZBox.new_array()
	return PhpArray{
		value: PhpValueZBox.persistent_owned(value)
	}
}

// persistent_strings builds detached data directly from V strings.
pub fn PhpArray.persistent_strings(values map[string]string) PhpArray {
	return PhpArray{
		value: PhpValueZBox.persistent_owned(persistent_string_array_box(values))
	}
}

// Reports whether every value is a detached string, without materializing it in Zend.
pub fn (a PhpArray) is_detached_string_array() bool {
	if a.value.kind != .persistent_owned {
		return false
	}
	box := a.value.persistent_owned or { return false }
	if box.kind != .dyn_data || box.dyn_data.type != .array_ || box.dyn_data.array == unsafe { nil } {
		return false
	}
	for bucket in box.dyn_data.array.buckets {
		if bucket.val.type != .string_ {
			return false
		}
	}
	return true
}

fn persistent_string_array_box(values map[string]string) PersistentOwnedZBox {
	mut array := DynArray.new_boxed()
	for key, value in values {
		// The array copies the string on insertion.
		array.set_str(key, DynValue{ type: .string_, str: value })
	}
	return PersistentOwnedZBox.from_dyn(dyn_value_adopt_array(array))
}

pub fn PhpArray.empty() PhpArray {
	return PhpArray.new()
}

pub fn PhpArray.from_request_owned_zbox(value RequestOwnedZBox) ?PhpArray {
	if !value.is_array() {
		return none
	}
	return PhpArray{
		value: PhpValueZBox.request_owned(value)
	}
}

pub fn PhpArray.from_persistent_owned_zbox(value PersistentOwnedZBox) ?PhpArray {
	if !value.is_array() {
		return none
	}
	return PhpArray{
		value: PhpValueZBox.persistent_owned(value)
	}
}

pub fn PhpArray.from_persistent_zval(z ZVal) ?PhpArray {
	return PhpArray.from_persistent_owned_zbox(PersistentOwnedZBox.from_persistent_zval(z))
}

pub fn (a PhpArray) to_zval() ZVal {
	return a.value.to_zval()
}

pub fn (a PhpArray) to_value() PhpValue {
	return PhpValue{
		value: a.value.clone()
	}
}

pub fn (a PhpArray) to_iterable() PhpIterable {
	return PhpIterable{
		value: a.value.clone()
	}
}

pub fn (mut a PhpArray) take_value() PhpValue {
	return PhpValue.adopt_zval(a.take_zval())
}

pub fn (a PhpArray) borrowed() PhpArray {
	return a.to_borrowed()
}

pub fn (a PhpArray) borrow() PhpArray {
	return a.to_borrowed()
}

pub fn (a PhpArray) to_borrowed() PhpArray {
	return PhpArray{
		value: a.value.borrowed()
	}
}

pub fn (a PhpArray) to_borrowed_zbox() RequestBorrowedZBox {
	return a.value.to_borrowed_zbox()
}

pub fn (a PhpArray) to_request_owned() PhpArray {
	return PhpArray.from_request_owned_zbox(a.value.to_request_owned_zbox()) or { PhpArray.empty() }
}

pub fn (a PhpArray) owned() PhpArray {
	return a.to_request_owned()
}

// snapshot copies the array and its PHP reference groups. Objects keep their identity.
pub fn (a PhpArray) snapshot() PhpArray {
	return a.with_array(fn (source PhpArray) PhpArray {
		if !source.is_valid() {
			return PhpArray.new()
		}
		owned := RequestOwnedZBox.new_null()
		zval.array_snapshot(source.to_zval().handle(), owned.to_zval().handle())
		return PhpArray.from_request_owned_zbox(owned) or { PhpArray.new() }
	})
}

pub fn (a PhpArray) to_request_owned_zbox() RequestOwnedZBox {
	return a.value.to_request_owned_zbox()
}

pub fn (mut a PhpArray) take_zval() ZVal {
	return a.value.take_zval()
}

pub fn (a PhpArray) to_persistent_owned() PhpArray {
	return PhpArray.from_persistent_owned_zbox(a.value.to_persistent_owned_zbox()) or {
		PhpArray.empty()
	}
}

pub fn (a PhpArray) retain() PhpArray {
	return a.to_persistent_owned()
}

pub fn (a PhpArray) retained() PhpArray {
	return a.to_persistent_owned()
}

pub fn (a PhpArray) to_persistent_owned_zbox() PersistentOwnedZBox {
	return a.value.to_persistent_owned_zbox()
}

pub fn (a PhpArray) is_borrowed() bool {
	return a.value.is_borrowed()
}

pub fn (a PhpArray) is_owned() bool {
	return a.value.is_request_owned()
}

pub fn (a PhpArray) is_retained() bool {
	return a.value.is_retained()
}

pub fn (a PhpArray) to_dyn_value() !DynValue {
	mut temp := a.clone_request_owned()
	defer {
		temp.release()
	}
	return DynValue.from_zval(temp.to_zval())
}

pub fn (a PhpArray) to_json() string {
	return PhpJson.encode(a.to_zval())
}

pub fn (a PhpArray) to_json_with_flags(flags int) string {
	return PhpJson.encode_with_flags(a.to_zval(), flags)
}

pub fn (a PhpArray) kind_name() string {
	return a.value.kind_name()
}

pub fn (a PhpArray) is_valid() bool {
	return a.value.is_valid()
}

pub fn (a PhpArray) clone() PhpArray {
	return PhpArray{
		value: a.value.clone()
	}
}

pub fn (a PhpArray) clone_request_owned() RequestOwnedZBox {
	return a.to_request_owned_zbox()
}

pub fn (a PhpArray) with_array[T](run fn (PhpArray) T) T {
	return a.value.with_request_array[T](run) or { run(a) }
}

pub fn (mut a PhpArray) release() {
	a.value.release()
}
