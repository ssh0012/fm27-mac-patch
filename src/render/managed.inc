// Managed side: everything here runs on Unity's main thread (run-loop timer, or a call made by URP itself).
static int gForce; // lab: accept any camera, to exercise the path at the main menu
static int mState; // 0 = runtime not up, 1 = ready, -1 = unusable
static Il2Class *kObject, *kCam, *kComp, *kUACD, *kAsset, *kTaa, *kGfx, *kRend;
static const Il2Method *mAllCams, *mCamCount, *mGetComp, *mCurRP, *mSetScale, *mName, *mFar, *mFov, *mW2C, *mPixW, *mPixH, *mEnabled, *mProj, *mFind, *mGOT, *mTPos, *mDynRes, *mBufScale;
static int oCached, oAA, oRType, oTaaSet, oQ, oInf, oJS, oMip, oVar, oCAS, oRS, oInvoke, oMethodPtr, oPost;
static Il2Field *fJitter;
#define AT(o, off, T) (*(T *)((char *)(o) + (off)))
static Il2Obj *call(const Il2Method *m, void *o, void **a) { if (!m) return NULL; Il2Exc *e = NULL; Il2Obj *r = il2cpp_runtime_invoke(m, o, a, &e); if (e) { static int n; char b[400] = ""; il2cpp_format_exception(e, b, sizeof b); if (n++ < 20) L(@"managed exception in %s: %s", il2cpp_method_get_name(m), b); return NULL; } return r; }
static BOOL callB(const Il2Method *m, void *o) { Il2Obj *r = call(m, o, NULL); return r && *(uint8_t *)il2cpp_object_unbox(r); }
static int callI(const Il2Method *m, void *o) { Il2Obj *r = call(m, o, NULL); return r ? *(int *)il2cpp_object_unbox(r) : 0; }
static float callF(const Il2Method *m, void *o) { Il2Obj *r = call(m, o, NULL); return r ? *(float *)il2cpp_object_unbox(r) : 0; }
static NSString *str(Il2Str *s) { return s ? [NSString stringWithCharacters:il2cpp_string_chars(s) length:il2cpp_string_length(s)] : nil; }
static const Il2Method *meth(Il2Class *c, const char *n, int argc, const char *p0) {
    void *it = NULL; const Il2Method *m; for (; c; c = il2cpp_class_get_parent(c), it = NULL) while ((m = il2cpp_class_get_methods(c, &it))) {
        if (strcmp(il2cpp_method_get_name(m), n) || (int)il2cpp_method_get_param_count(m) != argc) continue;
        if (p0) { char *t = il2cpp_type_get_name(il2cpp_method_get_param(m, 0)); int ok = !strcmp(t, p0); il2cpp_free(t); if (!ok) continue; } return m; }
    return NULL;
}
static int off(Il2Class *c, const char *f) { Il2Field *x = c ? il2cpp_class_get_field_from_name(c, f) : NULL; if (!x) { L(@"managed: field %s missing", f); mState = -1; return 0; } return (int)il2cpp_field_get_offset(x); }
static BOOL alive(Il2Obj *o) { return o && AT(o, oCached, void *) != NULL; }
static void managedInit(void) {
    if (!il2_load() || !il2cpp_domain_get()) return;
    kObject = il2_class("UnityEngine.CoreModule", "UnityEngine", "Object"); kCam = il2_class("UnityEngine.CoreModule", "UnityEngine", "Camera"); kComp = il2_class("UnityEngine.CoreModule", "UnityEngine", "Component");
    kRend = il2_class("UnityEngine.CoreModule", "UnityEngine", "Renderer"); kGfx = il2_class("UnityEngine.CoreModule", "UnityEngine.Rendering", "GraphicsSettings");
    kUACD = il2_class("Unity.RenderPipelines.Universal.Runtime", "UnityEngine.Rendering.Universal", "UniversalAdditionalCameraData"); kAsset = il2_class("Unity.RenderPipelines.Universal.Runtime", "UnityEngine.Rendering.Universal", "UniversalRenderPipelineAsset");
    kTaa = il2_class("Unity.RenderPipelines.Universal.Runtime", "UnityEngine.Rendering.Universal", "TemporalAA");
    if (!kObject || !kCam || !kUACD || !kAsset || !kTaa || !kGfx) return;
    mState = 1; oCached = off(kObject, "m_CachedPtr"); oAA = off(kUACD, "m_Antialiasing"); oRType = off(kUACD, "m_CameraType"); oTaaSet = off(kUACD, "m_TaaSettings"); oPost = off(kUACD, "m_RenderPostProcessing"); oRS = off(kAsset, "m_RenderScale");
    void *it = NULL; Il2Class *n, *kSet = NULL; while ((n = il2cpp_class_get_nested_types(kTaa, &it))) if (!strcmp(il2cpp_class_get_name(n), "Settings")) kSet = n;
    oQ = off(kSet, "m_Quality") - 16; oInf = off(kSet, "m_FrameInfluence") - 16; oJS = off(kSet, "m_JitterScale") - 16; oMip = off(kSet, "m_MipBias") - 16; oVar = off(kSet, "m_VarianceClampScale") - 16; oCAS = off(kSet, "m_ContrastAdaptiveSharpening") - 16;
    Il2Class *kDel = il2_class("mscorlib", "System", "Delegate"); oInvoke = off(kDel, "invoke_impl"); oMethodPtr = off(kDel, "method_ptr");
    il2cpp_runtime_class_init(kTaa); fJitter = il2cpp_class_get_field_from_name(kTaa, "s_JitterFunc");
    mAllCams = meth(kCam, "GetAllCameras", 1, NULL); mCamCount = meth(kCam, "get_allCamerasCount", 0, NULL); mGetComp = meth(kComp, "GetComponent", 1, "System.Type"); mCurRP = meth(kGfx, "get_currentRenderPipeline", 0, NULL);
    mSetScale = meth(kAsset, "set_renderScale", 1, NULL); mName = meth(kObject, "get_name", 0, NULL); mFar = meth(kCam, "get_farClipPlane", 0, NULL); mDynRes = meth(kCam, "get_allowDynamicResolution", 0, NULL); mBufScale = meth(il2_class("UnityEngine.CoreModule", "UnityEngine", "ScalableBufferManager"), "get_widthScaleFactor", 0, NULL); mFov = meth(kCam, "get_fieldOfView", 0, NULL); mW2C = meth(kCam, "get_worldToCameraMatrix", 0, NULL);
    mPixW = meth(kCam, "get_pixelWidth", 0, NULL); mPixH = meth(kCam, "get_pixelHeight", 0, NULL); mEnabled = meth(kCam, "get_isActiveAndEnabled", 0, NULL); mProj = meth(kCam, "get_projectionMatrix", 0, NULL); { Il2Class *go = il2_class("UnityEngine.CoreModule", "UnityEngine", "GameObject"); mFind = meth(go, "Find", 1, NULL); mGOT = meth(go, "get_transform", 0, NULL); mTPos = meth(il2_class("UnityEngine.CoreModule", "UnityEngine", "Transform"), "get_position", 0, NULL); }
    if (!mAllCams || !mCamCount || !mGetComp || !mCurRP || !mSetScale || !mName || !mFar || !mW2C || !fJitter) mState = -1;
    L(@"managed side %@ (taa settings +0x%x, invoke +0x%x)", mState == 1 ? @"ready" : @"INCOMPLETE - upscaling off", oTaaSet, oInvoke);
}
static NSArray<NSValue *> *cameras(void) {
    int n = callI(mCamCount, NULL); if (n <= 0) return @[]; void *arr = il2cpp_array_new(kCam, n); void *a[] = {arr};
    Il2Obj *r = call(mAllCams, NULL, a); n = r ? *(int *)il2cpp_object_unbox(r) : 0; NSMutableArray *o = [NSMutableArray array];
    for (int i = 0; i < n; i++) { Il2Obj *c = AT(arr, 32 + 8 * i, Il2Obj *); if (alive(c)) [o addObject:[NSValue valueWithPointer:c]]; } return o;
}
static Il2Obj *comp(Il2Obj *c, Il2Class *k) { void *a[] = {il2cpp_type_get_object(il2cpp_class_get_type(k))}; Il2Obj *r = call(mGetComp, c, a); return alive(r) ? r : NULL; }

// ---- upscaling control
static int gCamPW, gCamPH; static uintptr_t gCamH, gDataH; static int gOrigAA, gActive, gTag = 1; static float gOrigScale = -1; static void *gJitOrig, *gJitObjSeen; static long gJitCalls;
static float hal(int i, int b) { float f = 1, r = 0; while (i > 0) { f /= b; r += f * (i % b); i /= b; } return r; }
static uintptr_t gBallH; static float gBallP[3]; static long gBallN;
static void mul44(const double *a, const double *b, double *o) { for (int c = 0; c < 4; c++) for (int r = 0; r < 4; r++) { double x = 0; for (int k = 0; k < 4; k++) x += a[k * 4 + r] * b[c * 4 + k]; o[c * 4 + r] = x; } } // column major
static BOOL inv44(const double *m, double *o) { double a[4][8]; for (int r = 0; r < 4; r++) for (int c = 0; c < 4; c++) { a[r][c] = m[c * 4 + r]; a[r][c + 4] = r == c; }
    for (int i = 0; i < 4; i++) { int p = i; for (int r = i + 1; r < 4; r++) if (fabs(a[r][i]) > fabs(a[p][i])) p = r; if (fabs(a[p][i]) < 1e-12) return NO; for (int c = 0; c < 8; c++) { double t = a[i][c]; a[i][c] = a[p][c]; a[p][c] = t; } double d = a[i][i]; for (int c = 0; c < 8; c++) a[i][c] /= d; for (int r = 0; r < 4; r++) if (r != i) { double f = a[r][i]; for (int c = 0; c < 8; c++) a[r][c] -= f * a[i][c]; } }
    for (int r = 0; r < 4; r++) for (int c = 0; c < 4; c++) o[c * 4 + r] = a[r][c + 4]; return YES; }
// Camera matrices the way URP hands them to the GPU: jitter, then flipped y and reversed z.
static void frameMatrices(int tag, const float *view, const float *proj, float jx, float jy, float w, float h, const float *ball) {
    static double last[16]; static long lastFrame = -10; static float lastBall[3]; static int hadBall; double V[16], P[16], G[2][16], A[16], IV[16]; for (int i = 0; i < 16; i++) { V[i] = view[i]; P[i] = proj[i]; }
    for (int j = 0; j < 2; j++) for (int c = 0; c < 4; c++) { double x = P[c*4], y = P[c*4+1], z = P[c*4+2], q = P[c*4+3]; if (j) { x += 2.0 * jx / w * q; y += 2.0 * jy / h * q; } G[j][c*4] = x; G[j][c*4+1] = -y; G[j][c*4+2] = (q - z) * 0.5; G[j][c*4+3] = q; }
    double vp[16]; mul44(G[0], V, vp); mul44(G[1], V, A); gJ[tag].ok = inv44(A, IV); BOOL cont = gFrame - lastFrame <= 3; const double *pv = cont ? last : vp;
    for (int i = 0; i < 16; i++) { gJ[tag].inv[i] = IV[i]; gJ[tag].vp[i] = vp[i]; gJ[tag].pvp[i] = pv[i]; } memcpy(last, vp, sizeof last); lastFrame = gFrame;
    memset(gJ[tag].ball, 0, 16); memset(gJ[tag].ballD, 0, 16); if (ball) { for (int i = 0; i < 3; i++) { gJ[tag].ball[i] = ball[i]; gJ[tag].ballD[i] = hadBall && cont ? ball[i] - lastBall[i] : 0; } gJ[tag].ball[3] = 0.16f; memcpy(lastBall, ball, 12); } hadBall = ball != NULL;
}
// URP calls this once per frame for our camera while it sets up the jittered projection.
static void jitterFn(void *code, int32_t frame, float *jitter, uint8_t *allowScaling, const void *method) {
    static float lastM[16], lastFov; static int have; int reset = 0;
    int tag = gTag; int i = (int)(gJitCalls++ & 31) + 1; float jx = hal(i, 2) - 0.5f, jy = hal(i, 3) - 0.5f;
    Il2Obj *cam = gCamH ? il2cpp_gchandle_get_target(gCamH) : NULL, *data = gDataH ? il2cpp_gchandle_get_target(gDataH) : NULL;
    if (alive(cam)) { // camera cut -> tell MetalFX to drop its history
        Il2Obj *r = call(mW2C, cam, NULL); float fov = callF(mFov, cam); if (r) { float *m = il2cpp_object_unbox(r); // column major: rows 0..2 = right, up, -forward
            if (have) { float dot = m[2] * lastM[2] + m[6] * lastM[6] + m[10] * lastM[10]; float p[3], q[3]; for (int k = 0; k < 3; k++) { p[k] = -(m[k * 4] * m[12] + m[k * 4 + 1] * m[13] + m[k * 4 + 2] * m[14]); q[k] = -(lastM[k * 4] * lastM[12] + lastM[k * 4 + 1] * lastM[13] + lastM[k * 4 + 2] * lastM[14]); }
                float d = sqrtf((p[0]-q[0])*(p[0]-q[0]) + (p[1]-q[1])*(p[1]-q[1]) + (p[2]-q[2])*(p[2]-q[2])); if (dot < 0.94f || d > 4.0f || fabsf(fov - lastFov) > 0.25f * lastFov) { reset = 1; gScReset = 1; } }
            memcpy(lastM, m, 64); lastFov = fov; have = 1; Il2Obj *po = cfg.motion ? call(mProj, cam, NULL) : NULL; gJ[tag].ok = 0;
            if (po) { Il2Obj *bt = gBallH ? il2cpp_gchandle_get_target(gBallH) : NULL, *bp = alive(bt) ? call(mTPos, bt, NULL) : NULL; float sc = MIN(cfg.scale, gOrigScale); int w = MAX(1, (int)(gCamPW * sc)), h = MAX(1, (int)(gCamPH * sc)); frameMatrices(tag, lastM, il2cpp_object_unbox(po), jx, jy, w, h, bp ? il2cpp_object_unbox(bp) : NULL); } } }
    gJ[tag].jx = jx; gJ[tag].jy = jy; gJ[tag].reset = reset; jitter[0] = jx; jitter[1] = jy; *allowScaling = 0;
    gTag = tag % 255 + 1; if (alive(data)) AT(data, oTaaSet + oInf, float) = TAG_ENC(gTag); // travels with the TAA material constants of the next frame
}
static Il2Obj *jitterDelegate(void) { Il2Obj *d = NULL; il2cpp_field_static_get_value(fJitter, &d); return d; }
static void setScale(float s) { Il2Obj *a = call(mCurRP, NULL, NULL); if (!a || il2cpp_object_get_class(a) != kAsset) return; if (fabsf(AT(a, oRS, float) - s) < 0.001f) return; void *p[] = {&s}; call(mSetScale, a, p); }
static float curScale(void) { Il2Obj *a = call(mCurRP, NULL, NULL); return a && il2cpp_object_get_class(a) == kAsset ? AT(a, oRS, float) : -1; }
static void upscaleOff(NSString *why) {
    if (!gActive) return; gActive = 0; Il2Obj *data = gDataH ? il2cpp_gchandle_get_target(gDataH) : NULL; if (alive(data)) AT(data, oAA, int) = gOrigAA;
    if (gOrigScale > 0) setScale(gOrigScale); Il2Obj *d = jitterDelegate(); if (d && gJitOrig) AT(d, oInvoke, void *) = gJitOrig;
    if (gCamH) il2cpp_gchandle_free(gCamH); if (gDataH) il2cpp_gchandle_free(gDataH); gCamH = gDataH = 0; L(@"UPS: off (%@), scale back to %.2f, %ld frames upscaled so far", why, gOrigScale, gUpscaled);
}
// The game's shadow option only reaches the sun's shadow map; the floodlights keep the most expensive filter whatever the player picks.
// Give them the filter that matches the option, read with the game's own rule (URPQualityManager.get_Shadows: sun map <=1024 low, 2048 medium, 4096 high).
static void softShadow(BOOL on) {
    static int oSQ, oMR, orig = -1; static Il2Obj *mine; if (!oSQ) { Il2Field *a = il2cpp_class_get_field_from_name(kAsset, "m_SoftShadowQuality"), *b = il2cpp_class_get_field_from_name(kAsset, "m_MainLightShadowmapResolution"); oSQ = a ? (int)il2cpp_field_get_offset(a) : -1; oMR = b ? (int)il2cpp_field_get_offset(b) : -1; }
    if (oSQ < 0 || oMR < 0 || (!on && !mine)) return; Il2Obj *as = call(mCurRP, NULL, NULL); if (!as || il2cpp_object_get_class(as) != kAsset) return; int cur = AT(as, oSQ, int);
    if (!on) { if (as == mine) { AT(as, oSQ, int) = orig; L(@"SHD: floodlight shadow filter back to %d", orig); } mine = NULL; return; }
    if (as != mine) { char *sv = gLab ? getenv("FM27_SOFT0") : NULL; orig = sv ? atoi(sv) : cur; mine = as; if (gLab && !sv) { char b[8]; snprintf(b, 8, "%d", cur); setenv("FM27_SOFT0", b, 1); } } // (a reloaded development copy must not mistake its predecessor's value for the game's)
    int res = AT(as, oMR, int), want = MIN(orig, res <= 1024 ? 1 : res <= 2048 ? 2 : 3); if (cur != want && orig > 0) { AT(as, oSQ, int) = want; L(@"SHD: floodlight shadow filter %d -> %d (sun map %d)", cur, want, res); }
}
// Without the fullscreen fix the game halves everything it draws on a Retina screen (ScalableBufferManager), and URP has no TAA while a camera uses dynamic resolution.
static BOOL capped(Il2Obj *cam) {
    if (!mDynRes || !mBufScale || !callB(mDynRes, cam)) return NO; float f = callF(mBufScale, NULL); if (f <= 0 || f > 0.99f) return NO;
    static int n; if (n++ == 0) L(@"UPS: resting, the game itself draws the match at %.0f%% size (its Retina cap)", f * 100); return YES;
}
static void managedTick(void) {
    static int bad; if (mState == 0) managedInit(); if (mState != 1) return; softShadow(cfg.softshadow);
    Il2Obj *best = NULL, *bdata = NULL;
    for (NSValue *v in cameras()) { Il2Obj *c = v.pointerValue; if (!gForce && callF(mFar, c) < 400) continue; NSString *nm = str(call(mName, c, NULL)); if (!gForce && ![nm isEqual:@"MainCamera"]) continue; Il2Obj *d = comp(c, kUACD); if (gForce && d) AT(d, oPost, uint8_t) = 1; if (d && AT(d, oRType, int) == 0 && AT(d, oPost, uint8_t)) { best = c; bdata = d; } }
    gMatchCam = best != NULL;
    if (!cfg.upscale || gScFail || !best || cfg.scale >= 0.999f) { upscaleOff(gScFail ? @"stopped by the guard" : cfg.upscale ? @"no match camera" : @"disabled"); return; }
    if (capped(best)) { upscaleOff(@"the game's Retina cap is on"); return; }
    if (gActive && il2cpp_gchandle_get_target(gCamH) != best) upscaleOff(@"camera changed");
    if (!gActive) {
        Il2Obj *d = jitterDelegate(); if (!d) return; char *saved = getenv("FM27_JIT_ORIG"); if (!saved) { char b[32]; snprintf(b, 32, "%p", AT(d, oInvoke, void *)); setenv("FM27_JIT_ORIG", b, 1); saved = getenv("FM27_JIT_ORIG"); } gJitOrig = (void *)strtoull(saved, NULL, 16);
        gOrigAA = AT(bdata, oAA, int); if (gOrigAA == 3) gOrigAA = 2; gOrigScale = curScale(); if (gOrigScale < 0) return; gCamH = il2cpp_gchandle_new_weakref(best, 0); gDataH = il2cpp_gchandle_new_weakref(bdata, 0); gActive = 1; bad = 0;
        L(@"UPS: match camera found (%dx%d, AA mode %d, game scale %.2f) -> scale %.2f", callI(mPixW, best), callI(mPixH, best), gOrigAA, gOrigScale, MIN(cfg.scale, gOrigScale));
        AT(d, oInvoke, void *) = (void *)jitterFn;
    }
    gCamPW = callI(mPixW, best); gCamPH = callI(mPixH, best);
    if (cfg.motion && mFind && mGOT && mTPos && !(gBallH && alive(il2cpp_gchandle_get_target(gBallH)))) { static double nextT; double tn = CACurrentMediaTime(); if (tn > nextT) { nextT = tn + 3; if (gBallH) { il2cpp_gchandle_free(gBallH); gBallH = 0; } void *a[] = {il2cpp_string_new("BallPrefab(Clone)")}; Il2Obj *g = call(mFind, NULL, a), *t = alive(g) ? call(mGOT, g, NULL) : NULL; if (alive(t)) { gBallH = il2cpp_gchandle_new_weakref(t, 0); if (gBallN++ < 3) L(@"MOT: tracking the ball (search %.1f ms)", (CACurrentMediaTime() - tn) * 1000); } } }
    float target = MIN(cfg.scale, gOrigScale); float now = curScale(); if (now > 0 && fabsf(now - target) > 0.001f) { static float mine; if (fabsf(now - mine) > 0.001f && fabsf(now - gOrigScale) > 0.001f) { gOrigScale = now; target = MIN(cfg.scale, now); L(@"UPS: game changed its scale to %.2f", now); } mine = target; setScale(target); }
    char *t = (char *)bdata + oTaaSet; AT(t, oQ, int) = 0; AT(t, oInf, float) = TAG_ENC(gTag); AT(t, oJS, float) = 1.0f; AT(t, oMip, float) = cfg.mipbias; AT(t, oCAS, float) = 0; AT(bdata, oAA, int) = 3;
    static long lastUp, lastFrame; if (gFrame - lastFrame > 60) { if (gUpscaled == lastUp && ++bad == 6) { L(@"UPS: %ld frames without a successful upscale; giving up, back to the game's own path", gFrame - lastFrame); cfg.upscale = 0; } else if (gUpscaled != lastUp) bad = 0; lastUp = gUpscaled; lastFrame = gFrame; }
}
// ---- development commands
static NSArray<NSValue *> *findAll(const char *img, const char *ns, const char *name) { // Resources.FindObjectsOfTypeAll
    static const Il2Method *m; if (!m) m = meth(il2_class("UnityEngine.CoreModule", "UnityEngine", "Resources"), "FindObjectsOfTypeAll", 1, "System.Type"); Il2Class *k = il2_class(img, ns, name); if (!k) { L(@"no class %s", name); return @[]; }
    void *a[] = {il2cpp_type_get_object(il2cpp_class_get_type(k))}; void *arr = call(m, NULL, a); if (!arr) return @[]; NSMutableArray *o = [NSMutableArray array]; int n = il2cpp_array_length(arr); for (int i = 0; i < n; i++) { Il2Obj *c = AT(arr, 32 + 8 * i, Il2Obj *); if (alive(c)) [o addObject:[NSValue valueWithPointer:c]]; } return o; }
static void decalList(void) {
    const Il2Method *mT = meth(kComp, "get_transform", 0, NULL), *mPos = meth(il2_class("UnityEngine.CoreModule", "UnityEngine", "Transform"), "get_position", 0, NULL), *mAct = meth(il2_class("UnityEngine.CoreModule", "UnityEngine", "Behaviour"), "get_isActiveAndEnabled", 0, NULL);
    for (NSValue *v in findAll("Unity.RenderPipelines.Universal.Runtime", "UnityEngine.Rendering.Universal", "DecalProjector")) { Il2Obj *o = v.pointerValue; Il2Obj *b = call(mAct, o, NULL), *p = call(mPos, call(mT, o, NULL), NULL); float *f = p ? il2cpp_object_unbox(p) : (float[3]){0}; Il2Obj *mt = AT(o, 0x28, Il2Obj *); float *z = &AT(o, 0x64, float);
        L(@"decal '%@' mat '%@' active %d pos %.1f %.1f %.1f size %.1f %.1f %.1f fade %.2f dist %.0f layer %x", str(call(mName, o, NULL)), mt && alive(mt) ? str(call(mName, mt, NULL)) : @"-", b ? *(uint8_t *)il2cpp_object_unbox(b) : -1, f[0], f[1], f[2], z[0], z[1], z[2], AT(o, 0x70, float), AT(o, 0x30, float), AT(o, 0x50, int)); } }
static void xfList(NSString *shader, NSString *nameHas, int max) {
    const Il2Method *mT = meth(kComp, "get_transform", 0, NULL), *mPos = meth(il2_class("UnityEngine.CoreModule", "UnityEngine", "Transform"), "get_position", 0, NULL), *mSc = meth(il2_class("UnityEngine.CoreModule", "UnityEngine", "Transform"), "get_lossyScale", 0, NULL), *mPar = meth(il2_class("UnityEngine.CoreModule", "UnityEngine", "Transform"), "get_parent", 0, NULL);
    const Il2Method *mMat = meth(kRend, "get_sharedMaterial", 0, NULL), *mSh = meth(il2_class("UnityEngine.CoreModule", "UnityEngine", "Material"), "get_shader", 0, NULL), *mVis = meth(kRend, "get_isVisible", 0, NULL), *mEn = meth(kRend, "get_enabled", 0, NULL);
    for (NSValue *v in findAll("UnityEngine.CoreModule", "UnityEngine", "Renderer")) { Il2Obj *r = v.pointerValue; Il2Obj *b = call(mVis, r, NULL); int vis = b ? *(uint8_t *)il2cpp_object_unbox(b) : 0; b = call(mEn, r, NULL); int en = b ? *(uint8_t *)il2cpp_object_unbox(b) : 0; NSString *nm = str(call(mName, r, NULL)); if (nameHas.length && [nm rangeOfString:nameHas options:1].location == NSNotFound) continue; if (!nameHas.length && !vis) continue;
        Il2Obj *mt = call(mMat, r, NULL); NSString *sn = mt && alive(mt) ? str(call(mName, call(mSh, mt, NULL), NULL)) : @"-"; if (shader.length && ![sn containsString:shader]) continue; Il2Obj *t = call(mT, r, NULL), *po = call(mPos, t, NULL), *sc = call(mSc, t, NULL), *pa = call(mPar, t, NULL); float *f = il2cpp_object_unbox(po), *g = il2cpp_object_unbox(sc);
        L(@"xf %s '%@' (%@) parent '%@' pos %.2f %.2f %.2f scale %.2f vis %d en %d", il2cpp_class_get_name(il2cpp_object_get_class(r)), nm, sn, pa ? str(call(mName, pa, NULL)) : @"-", f[0], f[1], f[2], g[0], vis, en); if (--max == 0) break; } }
static BOOL labTweak(NSString *a) {
    if ([a hasPrefix:@"xfs "]) { xfList([a substringFromIndex:4], @"", 14); return YES; }
    if ([a hasPrefix:@"xfn "]) { xfList(@"", [a substringFromIndex:4], 30); return YES; }
    if ([a hasPrefix:@"decals"]) { decalList(); return YES; }
    NSArray *w = [a componentsSeparatedByString:@" "]; NSString *c = w[0]; float x = w.count > 1 ? [w.lastObject floatValue] : 0; int xi = (int)x;
    if ([c isEqual:@"lodbias"]) { Il2Class *q = il2_class("UnityEngine.CoreModule", "UnityEngine", "QualitySettings"); static float o; if (!o) { o = callF(meth(q, "get_lodBias", 0, NULL), NULL); L(@"lodBias was %.2f, shadowDistance n/a", o); } float v = x > 0 ? x : o; void *p[] = {&v}; call(meth(q, "set_lodBias", 1, NULL), NULL, p); return YES; }
    if ([c isEqual:@"crowdlod"]) { for (NSValue *v in findAll("FM.", "FM.Graphics.Crowd", "CrowdController")) { Il2Obj *r = AT(v.pointerValue, 0xc0, Il2Obj *); if (!r) continue; const char *cn = il2cpp_class_get_name(il2cpp_object_get_class(r)); if (strcmp(cn, "CrowdRenderIndirect")) { L(@"crowd renderer is %s", cn); continue; }
            float *t = &AT(r, 0xa8, float); static float o[4]; if (!o[0]) { memcpy(o, t, 16); L(@"crowd thresholds %.4f %.4f %.4f %.4f lods %d meshes %d", o[0], o[1], o[2], o[3], AT(r, 0xb8, int), AT(r, 0xbc, int)); } for (int i = 0; i < (w.count > 2 ? 4 : 3); i++) t[i] = o[i] * x; AT(r, 0x78, float) = 0;
            Il2Obj *cs = AT(r, 0xc8, Il2Obj *); static const Il2Method *mSV; if (!mSV) mSV = meth(il2_class("UnityEngine.CoreModule", "UnityEngine", "ComputeShader"), "SetVector", 2, "System.Int32"); int id = -1; il2cpp_field_static_get_value(il2cpp_class_get_field_from_name(il2cpp_object_get_class(r), "s_lodThresholdsProperty"), &id); if (alive(cs) && mSV && id >= 0) { float v4[4]; memcpy(v4, t, 16); void *p[] = {&id, v4}; call(mSV, cs, p); } else L(@"crowdlod: no shader (%d %d)", mSV != NULL, id); } return YES; }
    if ([c isEqual:@"fov"]) { static const Il2Method *m; if (!m) m = meth(kCam, "set_fieldOfView", 1, NULL); for (NSValue *v in cameras()) if ([str(call(mName, v.pointerValue, NULL)) isEqual:@"MainCamera"]) { float f = callF(mFov, v.pointerValue) + x; void *p[] = {&f}; call(m, v.pointerValue, p); L(@"fov %.2f", f); } return YES; }
    if ([c isEqual:@"crowd"]) { static const Il2Method *m; if (!m) m = meth(il2_class("UnityEngine.CoreModule", "UnityEngine", "Behaviour"), "set_enabled", 1, NULL); uint8_t b = xi; void *p[] = {&b}; for (NSValue *v in findAll("FM.", "FM.Graphics.Crowd", "CrowdController")) call(m, v.pointerValue, p); return YES; }
    if ([c isEqual:@"feat"]) { for (NSValue *v in findAll("Unity.RenderPipelines.Universal.Runtime", "UnityEngine.Rendering.Universal", "ScriptableRendererFeature")) { NSString *n = [NSString stringWithFormat:@"%s:%@", il2cpp_class_get_name(il2cpp_object_get_class(v.pointerValue)), str(call(mName, v.pointerValue, NULL))]; int off_ = (int)il2cpp_field_get_offset(il2cpp_class_get_field_from_name(il2cpp_object_get_class(v.pointerValue), "m_Active")); if (w.count < 3) L(@"feature %@ active %d", n, AT(v.pointerValue, off_, uint8_t)); else if ([n containsString:w[1]]) AT(v.pointerValue, off_, uint8_t) = xi; } return YES; }
    if ([c isEqual:@"rends"]) { // census of renderers by shader and layer
        NSMutableDictionary *d = [NSMutableDictionary dictionary]; const Il2Method *mMat = meth(kRend, "get_sharedMaterial", 0, NULL), *mSh = meth(il2_class("UnityEngine.CoreModule", "UnityEngine", "Material"), "get_shader", 0, NULL), *mCast = meth(kRend, "get_shadowCastingMode", 0, NULL), *mMV = meth(kRend, "get_motionVectorGenerationMode", 0, NULL), *mVis = meth(kRend, "get_isVisible", 0, NULL), *mEn = meth(kRend, "get_enabled", 0, NULL);
        for (NSValue *v in findAll("UnityEngine.CoreModule", "UnityEngine", "Renderer")) { Il2Obj *r = v.pointerValue; int en = 0, vis = 0; Il2Obj *b = call(mEn, r, NULL); if (b) en = *(uint8_t *)il2cpp_object_unbox(b); b = call(mVis, r, NULL); if (b) vis = *(uint8_t *)il2cpp_object_unbox(b); if (!en) continue; Il2Obj *mt = call(mMat, r, NULL); NSString *sn = mt && alive(mt) ? str(call(mName, call(mSh, mt, NULL), NULL)) : @"-";
            NSString *k = [NSString stringWithFormat:@"%-22s %@ cast%d mv%d vis%d", il2cpp_class_get_name(il2cpp_object_get_class(r)), sn, callI(mCast, r), callI(mMV, r), vis]; d[k] = @([d[k] intValue] + 1); }
        for (NSString *k in [d keysSortedByValueUsingComparator:^(id p, id q) { return [q compare:p]; }]) L(@"rend %5d %@", [d[k] intValue], k); return YES; }
    if ([c isEqual:@"asset"]) { Il2Obj *as = call(mCurRP, NULL, NULL); void *it = NULL; Il2Field *f; while ((f = il2cpp_class_get_fields(kAsset, &it))) { if (il2cpp_field_get_flags(f) & 0x10) continue; char *t = il2cpp_type_get_name(il2cpp_field_get_type(f)); int o = (int)il2cpp_field_get_offset(f); const char *n = il2cpp_field_get_name(f);
            if (w.count > 2) { if ([w[1] isEqual:@(n)]) { if (!strcmp(t, "System.Single")) AT(as, o, float) = x; else if (!strcmp(t, "System.Boolean")) AT(as, o, uint8_t) = xi; else AT(as, o, int) = xi; L(@"asset %s = %g", n, x); } }
            else if (!strcmp(t, "System.Single")) L(@"asset %s %g", n, AT(as, o, float)); else if (!strcmp(t, "System.Boolean")) L(@"asset %s %d", n, AT(as, o, uint8_t)); else if (!strcmp(t, "System.Int32") || strstr(t, "Universal.") || strstr(t, "Rendering.")) L(@"asset %s %d (%s)", n, AT(as, o, int), t); il2cpp_free(t); } return YES; }
    return NO; }
static void labManaged(NSString *a) {
    if (mState != 1) { managedInit(); if (mState != 1) { L(@"managed not ready"); return; } }
    if ([a hasPrefix:@"cams"]) for (NSValue *v in cameras()) { Il2Obj *c = v.pointerValue, *d = comp(c, kUACD); L(@"cam '%@' dynres %d buffers %.2f %dx%d far %.0f fov %.1f aa %d post %d type %d", str(call(mName, c, NULL)), mDynRes ? callB(mDynRes, c) : -1, mBufScale ? callF(mBufScale, NULL) : -1, callI(mPixW, c), callI(mPixH, c), callF(mFar, c), callF(mFov, c), d ? AT(d, oAA, int) : -1, d ? AT(d, oPost, uint8_t) : -1, d ? AT(d, oRType, int) : -1); }
    else if (labTweak(a)) {}
    else if ([a hasPrefix:@"force"]) gForce = [a substringFromIndex:5].intValue;
    else if ([a hasPrefix:@"scale "]) setScale([a substringFromIndex:6].floatValue);
    else L(@"? %@", a);
}
