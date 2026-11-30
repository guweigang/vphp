module vphp

import vphp.zend

pub fn (v ZVal) is_closure() bool {
	return zend.is_closure_ptr(v.raw_ptr())
}

fn call_zval_target(target ZendCallTarget, args []ZVal, ownership OwnershipKind) ZVal {
	if args.len == 1 {
		arg := args[0].raw_ptr()
		return call_zval_target_with_params(target, 1, unsafe { &arg }, ownership)
	}
	if args.len == 2 {
		params := [args[0].raw_ptr(), args[1].raw_ptr()]!
		return call_zval_target_with_params(target, params.len, unsafe { &params[0] }, ownership)
	}
	mut params := []voidptr{cap: args.len}
	for arg in args {
		params << arg.raw_ptr()
	}
	ptr := if params.len == 0 { unsafe { nil } } else { unsafe { params.data } }
	return call_zval_target_with_params(target, params.len, ptr, ownership)
}

fn call_zval_target_with_params(target ZendCallTarget, count int, params voidptr, ownership OwnershipKind) ZVal {
	retval := ZVal.new_request()
	res := invoke_zval_call_target(target, retval.raw, count, params)
	return adopt_zval_call_result(retval, res, ownership)
}

fn adopt_zval_call_result(retval ZVal, res int, ownership OwnershipKind) ZVal {
	if res == -1 {
		mut failed := retval
		failed.release()
		return invalid_zval()
	}
	return adopt_raw_with_ownership(retval.raw, ownership)
}

fn call_callable_one_zval(callable ZVal, arg ZVal) ZVal {
	if !callable.is_valid() {
		return invalid_zval()
	}
	retval := ZVal.new_request()
	res := zend.call_callable_one_ptr(callable.raw, retval.raw, arg.raw)
	return adopt_zval_call_result(retval, res, .owned_request)
}

fn call_method_zval(receiver ZVal, method string, args []ZVal, ownership OwnershipKind) ZVal {
	if !receiver.is_valid() || !receiver.is_object() {
		return invalid_zval()
	}
	return call_zval_target(ZendMethodCall{
		receiver: receiver
		method:   method
	}, args, ownership)
}

fn call_callable_zval(callable ZVal, args []ZVal, ownership OwnershipKind) ZVal {
	if !callable.is_valid() {
		return invalid_zval()
	}
	return call_zval_target(ZendCallableCall{
		callable: callable
	}, args, ownership)
}

pub fn (v ZVal) method_owned_request(method string, args []ZVal) ZVal {
	return call_method_zval(v, method, args, .owned_request)
}

pub fn (v ZVal) method_owned_persistent(method string, args []ZVal) ZVal {
	return call_method_zval(v, method, args, .owned_persistent)
}

pub fn (v ZVal) method(method string, args []ZVal) ZVal {
	return v.method_owned_request(method, args)
}

pub fn (v ZVal) call_owned_request(args []ZVal) ZVal {
	if !v.is_valid() {
		framework_debug_log('zval.call_owned_request skip raw=0 args=${args.len}')
		return invalid_zval()
	}
	if framework_debug_enabled() {
		framework_debug_log('zval.call_owned_request enter raw=${usize(v.raw_ptr())} valid=${v.is_valid()} type=${v.type_name()} class=${v.class_name()} args=${args.len}')
		for idx, arg in args {
			framework_debug_log('zval.call_owned_request arg idx=${idx} raw=${usize(arg.raw_ptr())} valid=${arg.is_valid()} type=${arg.type_name()} class=${arg.class_name()}')
		}
	}

	result := call_callable_zval(v, args, .owned_request)
	if !result.is_valid() {
		framework_debug_log('zval.call_owned_request failure raw=${usize(v.raw_ptr())}')
		return invalid_zval()
	}
	if framework_debug_enabled() {
		framework_debug_log('zval.call_owned_request exit raw=${usize(v.raw_ptr())} retval=${usize(result.raw_ptr())} valid=${result.is_valid()} type=${result.type_name()} class=${result.class_name()}')
	}
	return result
}

pub fn (v ZVal) call_owned_persistent(args []ZVal) ZVal {
	return call_callable_zval(v, args, .owned_persistent)
}

pub fn (v ZVal) call(args []ZVal) ZVal {
	return v.call_owned_request(args)
}

pub fn (v ZVal) must_call(args []ZVal) !ZVal {
	callable := v.must_callable()!
	res := callable.call(args)
	if !res.is_valid() {
		return error('callable invocation failed')
	}
	return res
}
