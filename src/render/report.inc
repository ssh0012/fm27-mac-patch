// Error reporting (Backtrace). The match engine sets the same attribute (commentary.bad_id_count) up to 136 times in one frame, and every call goes through
// managed code and copies the reporter's whole attribute list.
// reports=0: off. The match engine's calls end here, and the reporter itself is switched off with its own off switches (reportOff below).
// reports=1: on, updates merged. The first value of a key goes through at once, later ones at most once a second (always the latest value), and anything
//            still waiting is handed over before a report is sent. reports=2: the game's own behaviour.
typedef void (*SetAttrF)(void *, void *, const char *, const char *); typedef void (*SendF)(void *, void *, void *, void *, void *, void *, void *, void *); typedef void (*SetPtrF)(void *); typedef void (*CrumbF)(void *, void *, const char *);
static struct { char *k, *v; void *a, *b; double sent; BOOL wait; } rA[64]; static int rN; static SetAttrF rSet; static SendF rSend; static CrumbF rCrumb; static SetPtrF rSetP, rSendP, rCrumbP; static void **rSetS, **rSendS, **rCrumbS; static long rIn, rOut; static int rState; static const double kReportGap = 1.0;
static void rPass(int i, double t) { rA[i].wait = NO; rA[i].sent = t; rOut++; char *v = rA[i].v; rA[i].v = NULL; rSet(rA[i].a, rA[i].b, rA[i].k, v); free(v); }
static void rFlush(BOOL all) { double t = CACurrentMediaTime(); for (int i = 0; i < rN; i++) if (rA[i].wait && (all || t - rA[i].sent >= kReportGap)) rPass(i, t); }
static void hSetAttr(void *a, void *b, const char *k, const char *v) {
    static void *la, *lb; static int same; rIn++; if (!cfg.reports) return; if (cfg.reports != 1 || !k || !v || !pthread_main_np()) { rOut++; rSet(a, b, k, v); return; }
    if (a == la && b == lb) same++; else { same = 0; la = a; lb = b; for (int i = 0; i < rN; i++) rA[i].wait = NO; } if (same < 8) { rOut++; rSet(a, b, k, v); return; } // only a reporter reference that stays the same may be used later
    int i = 0; while (i < rN && strcmp(rA[i].k, k)) i++; double t = CACurrentMediaTime();
    if (i == rN) { if (rN == 64) { rOut++; rSet(a, b, k, v); return; } rA[rN].k = strdup(k); rA[rN].sent = -1; rN++; }
    free(rA[i].v); rA[i].v = strdup(v); rA[i].a = a; rA[i].b = b; rA[i].wait = YES; if (rA[i].sent < 0 || t - rA[i].sent >= kReportGap) rPass(i, t);
}
static void hSend(void *a, void *b, void *c, void *d, void *e, void *f, void *g, void *h) { if (!cfg.reports) return; if (pthread_main_np()) rFlush(YES); rSend(a, b, c, d, e, f, g, h); }
static void hCrumb(void *a, void *b, const char *m) { if (cfg.reports) rCrumb(a, b, m); }
static void **rSlot(void *fn) { // the setter is "adrp x8, page; str x0, [x8, #off]; ret": work out where it stores the pointer, refuse anything else
    const uint32_t *w = fn; if (!w || (w[0] & 0x9f00001f) != 0x90000008 || (w[1] & 0xffc003ff) != 0xf9000100 || w[2] != 0xd65f03c0) return NULL;
    int64_t imm = (int64_t)(((w[0] >> 5 & 0x7ffff) << 2) | (w[0] >> 29 & 3)); imm = (imm ^ (1 << 20)) - (1 << 20); return (void **)(((uintptr_t)w & ~0xfffULL) + imm * 4096 + (w[1] >> 10 & 0xfff) * 8);
}
static Il2Obj *rField(Il2Obj *o, const char *f) { Il2Field *x = il2cpp_class_get_field_from_name(il2cpp_object_get_class(o), f); return x ? AT(o, il2cpp_field_get_offset(x), Il2Obj *) : NULL; }
static BOOL rCall(Il2Obj *o, const char *m, int n, void *arg) { const Il2Method *x = o ? meth(il2cpp_object_get_class(o), m, n, NULL) : NULL; if (!x) return NO; void *a[] = {arg}; Il2Exc *e = NULL; il2cpp_runtime_invoke(x, o, n ? a : NULL, &e); return !e; }
static void reportOff(void) { // the reporter's own off switches: crash capture and hang watchdog, breadcrumb file, stored reports, then the client. Not undone until the next start.
    static BOOL done; static Il2Field *inst; if (done || cfg.reports || mState != 1) return;
    if (!inst) { Il2Class *k = il2_class("Backtrace.Unity", "Backtrace.Unity", "BacktraceClient"); if (k) { il2cpp_runtime_class_init(k); inst = il2cpp_class_get_field_from_name(k, "_instance"); } if (!inst) { done = YES; L(@"reports: reporter not found in this game version, only the match engine's calls are dropped"); return; } }
    Il2Obj *c = NULL; il2cpp_field_static_get_value(inst, &c); if (!alive(c)) return; done = YES; int zero = 0; uint8_t no = 0; // the client appears a moment after start-up
    Il2Obj *n = rField(c, "_nativeClient"), *b = rField(c, "_breadcrumbs"), *d = rField(c, "Database"); Il2Field *en = il2cpp_class_get_field_from_name(il2cpp_object_get_class(c), "<Enabled>k__BackingField");
    BOOL on = !n || rCall(n, "Disable", 0, NULL); // before the client: without its per-frame heartbeat the watchdog would report a hang
    if (!on) { L(@"reports: the crash capture could not be stopped, reporter left on"); return; }
    BOOL ob = !b || (rCall(b, "UnregisterEvents", 0, NULL) & rCall(b, "set_BreadcrumbsLevel", 1, &zero) & rCall(b, "set_UnityLogLevel", 1, &zero)), od = !alive(d) || rCall(d, "set_enabled", 1, &no), oc = rCall(c, "set_enabled", 1, &no);
    L(@"reports: off (crash capture %@, breadcrumbs %@, stored reports %@, client %@)", n ? @"stopped" : @"not in use", ob ? @"off" : @"FAILED", od ? @"off" : @"FAILED", oc && en && !AT(c, il2cpp_field_get_offset(en), uint8_t) ? @"off" : @"FAILED");
}
static void reportTick(void) { // main thread, a few times a second
    reportOff(); if (rState == 2) { if (cfg.reports) rFlush(NO); return; } if (rState < 0) return;
    if (rState == 0) { void *h = NULL; for (uint32_t i = 0; i < _dyld_image_count(); i++) { const char *p = _dyld_get_image_name(i), *b = strrchr(p, '/'); if (b && !strcmp(b, "/game_plugin")) h = dlopen(p, RTLD_NOLOAD | RTLD_LAZY); } if (!h) return;
        rSetP = dlsym(h, "sicore__si__core__i_native_crash_reporter_set_attribute_set_func_ptr"); rSendP = dlsym(h, "sicore__si__core__i_native_crash_reporter_send_report_set_func_ptr"); rCrumbP = dlsym(h, "sicore__si__core__i_native_crash_reporter_add_breadcrumb_set_func_ptr"); rSetS = rSlot(rSetP); rSendS = rSlot(rSendP); rCrumbS = rSlot(rCrumbP);
        if (!rSetS || !rSendS || !rCrumbS) { rState = -1; L(@"reports: the hand-over looks different in this game version, left alone"); return; } rState = 1; }
    if (!*rSetS || !*rSendS || !*rCrumbS) return; rSet = *rSetS; rSend = *rSendS; rCrumb = *rCrumbS; rCrumbP(hCrumb); rSendP(hSend); rSetP(hSetAttr); rState = 2; L(@"reports: match engine calls are %@", cfg.reports == 0 ? @"dropped" : cfg.reports == 1 ? @"merged" : @"passed on");
}
