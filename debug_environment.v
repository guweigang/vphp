module vphp

#include "v_bridge.h"

fn C.vphp_bridge_debug_environment_changed()
fn C.vphp_bridge_debug_environment_set() bool

// Call after changing VSLIM_CLI_DEBUG or VSLIM_CLI_DEBUG_FILE from native code.
pub fn debug_environment_changed() {
	C.vphp_bridge_debug_environment_changed()
}

// Reports whether either debug environment variable has a nonempty value.
pub fn debug_environment_set() bool {
	return C.vphp_bridge_debug_environment_set()
}
