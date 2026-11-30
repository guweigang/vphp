/*
 * Shared debug logging for all bridge shards.
 *
 * Included first from v_bridge.c so every subsequent .inc.c shard can call
 * vphp_bridge_debug_enabled() and vphp_bridge_debug_log() without duplicating
 * the getenv / fopen / fprintf boilerplate.
 *
 * Tag conventions (preserved from per-shard originals):
 *   "vphp-bridge-debug"  — call and object shards
 *   "vphp-value-debug"   — values shard
 *   "vphp-runtime-debug" — runtime shard
 */

/* Cache only inside a PHP internal call.  PHP callbacks and internal call
 * boundaries invalidate the snapshot so putenv() takes effect immediately. */
ZEND_TLS int vphp_bridge_debug_mode_cache = -1;

static void vphp_bridge_debug_invalidate(void) {
  vphp_bridge_debug_mode_cache = -1;
}

void vphp_bridge_debug_environment_changed(void) {
  vphp_bridge_debug_invalidate();
}

static int vphp_bridge_debug_enabled(void) {
  if (vphp_runtime_internal_call_depth > 0 && vphp_bridge_debug_mode_cache >= 0) {
    return vphp_bridge_debug_mode_cache;
  }
  const char *path = getenv("VSLIM_CLI_DEBUG_FILE");
  int mode = 0;
  if (path != NULL && path[0] != '\0') {
    mode = 2;
  } else {
    const char *flag = getenv("VSLIM_CLI_DEBUG");
    if (flag != NULL && flag[0] != '\0') {
      mode = 1;
    }
  }
  if (vphp_runtime_internal_call_depth > 0) {
    vphp_bridge_debug_mode_cache = mode;
  }
  return mode;
}

bool vphp_bridge_debug_environment_set(void) {
  return vphp_bridge_debug_enabled() != 0;
}

static void vphp_bridge_debug_log(const char *tag, const char *message) {
  int mode = vphp_bridge_debug_enabled();
  FILE *fp = NULL;
  if (mode == 0) {
    return;
  }
  if (mode == 2) {
    const char *path = getenv("VSLIM_CLI_DEBUG_FILE");
    fp = fopen(path, "ab");
    if (fp == NULL) {
      return;
    }
  } else {
    fp = stderr;
  }
  fprintf(fp, "[%s] %s\n", tag, message);
  fflush(fp);
  if (mode == 2 && fp != NULL) {
    fclose(fp);
  }
}

static void vphp_bridge_debug_log_zval(const char *tag, const char *prefix,
                                       zval *zv) {
  if (vphp_bridge_debug_enabled() == 0) {
    return;
  }
  char debug_buf[512];
  int type = zv ? Z_TYPE_P(zv) : -1;
  if (zv == NULL) {
    snprintf(debug_buf, sizeof(debug_buf), "%s zval=NULL", prefix);
    vphp_bridge_debug_log(tag, debug_buf);
    return;
  }
  if (Z_REFCOUNTED_P(zv)) {
    if (Z_TYPE_P(zv) == IS_OBJECT) {
      zend_class_entry *ce = Z_OBJCE_P(zv);
      snprintf(debug_buf, sizeof(debug_buf),
               "%s zval=%p type=%d refcount=%u gc_flags=0x%x object=%p "
               "handlers=%p class=%s",
               prefix, (void *)zv, type, GC_REFCOUNT(Z_COUNTED_P(zv)),
               GC_FLAGS(Z_COUNTED_P(zv)), (void *)Z_OBJ_P(zv),
               Z_OBJ_P(zv) ? (void *)Z_OBJ_HT_P(zv) : NULL,
               (ce && ZSTR_VAL(ce->name)) ? ZSTR_VAL(ce->name) : "(null)");
      vphp_bridge_debug_log(tag, debug_buf);
      return;
    }
    snprintf(debug_buf, sizeof(debug_buf),
             "%s zval=%p type=%d refcount=%u gc_flags=0x%x", prefix,
             (void *)zv, type, GC_REFCOUNT(Z_COUNTED_P(zv)),
             GC_FLAGS(Z_COUNTED_P(zv)));
    vphp_bridge_debug_log(tag, debug_buf);
    return;
  }
  snprintf(debug_buf, sizeof(debug_buf), "%s zval=%p type=%d non_refcounted",
           prefix, (void *)zv, type);
  vphp_bridge_debug_log(tag, debug_buf);
}

static const char *vphp_debug_zval_class_name(zval *z) {
  zend_class_entry *ce = NULL;
  if (z == NULL || Z_TYPE_P(z) != IS_OBJECT) {
    return "(none)";
  }
  ce = Z_OBJCE_P(z);
  if (ce == NULL || ce->name == NULL) {
    return "(null)";
  }
  return ZSTR_VAL(ce->name);
}
