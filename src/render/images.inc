// Custom images (player faces, club logos): each time one appears the game reads and decodes the file on the main thread, and frees it as soon as it is
// off screen, so the same faces are loaded over and over in a match. Freed images are kept here for a while (imagecache = MB) and handed back at once when the
// same file is asked for again. A file that changed on disk is read again. Only two entries of the loader's own method table are replaced.
typedef void (*ImgF)(void *, void *, const void *); static ImgF iProv, iRel; static int iState; static long iHit, iMiss, iKept, iEvict; static double iMissMs;
typedef struct { uint64_t h; char *path; void *obj; uintptr_t gch; int refs; double used; long bytes, mt, sz; } Img; static Img iE[1024]; static int iN;
static const Il2Method *mLoc, *mComplete, *mTexNew, *mLoad, *mSetName, *mHide, *mTexW, *mTexH, *mDestroy; static Il2Class *kTex, *kByte;
static uint64_t iHash(const char *s) { uint64_t h = 1469598103934665603ULL; while (*s) h = (h ^ (uint8_t)*s++) * 1099511628211ULL; return h; }
static void **vslot(Il2Class *c, void *fn) { void **v = (void **)((char *)c + 0x138); for (int i = 0; i < 48; i++) if (v[i * 2] == fn) return &v[i * 2]; return NULL; } // Il2CppClass.vtable: {code, method} pairs
static void iHideFlags(void *o, int f) { void *a[] = {&f}; call(mHide, o, a); }
static void iDrop(int i) { il2cpp_gchandle_free(iE[i].gch); free(iE[i].path); iE[i] = iE[--iN]; }
static void iFree(int i) { void *o = iE[i].obj; if (alive(o)) { iHideFlags(o, 0); void *a[] = {o}; call(mDestroy, NULL, a); } iDrop(i); }
static void iTrim(long budget, void *self, const void *mi) { while (iKept > budget) { int b = -1; for (int i = 0; i < iN; i++) if (!iE[i].refs && (b < 0 || iE[i].used < iE[b].used)) b = i; if (b < 0) { iKept = 0; return; }
    iKept -= iE[b].bytes; iEvict++; iFree(b); } }
static void iDone(void *h, void *tex) { BOOL ok = YES; void *a[] = {tex, &ok, NULL}; call(mComplete, h, a); }
static NSString *iPath(void *h) { Il2Obj *loc = call(mLoc, h, NULL); if (!loc) return nil; static Il2Class *lc; static const Il2Method *m; Il2Class *c = il2cpp_object_get_class(loc); if (c != lc) { m = meth(c, "get_InternalId", 0, NULL); lc = c; } return m ? str((Il2Str *)call(m, loc, NULL)) : nil; }
static void hImgProvide(void *self, void *h, const void *mi) {
    if (cfg.imagecache <= 0 || !pthread_main_np() || !current()) { iProv(self, h, mi); return; }
    @autoreleasepool { const char *p = iPath(h).fileSystemRepresentation; struct stat st; if (!p || stat(p, &st) || st.st_size > 32 << 20) { iProv(self, h, mi); return; }
        uint64_t k = iHash(p); int i = 0; while (i < iN && (iE[i].h != k || strcmp(iE[i].path, p))) i++;
        if (i < iN && !alive(iE[i].obj)) { if (!iE[i].refs) iKept -= iE[i].bytes; iDrop(i); i = iN; }
        if (i < iN && (iE[i].mt != st.st_mtime || iE[i].sz != st.st_size)) { if (iE[i].refs) { iProv(self, h, mi); return; } iKept -= iE[i].bytes; iFree(i); i = iN; } // the file changed: read it again (still on screen: the game's own way)
        if (i < iN) { Img *e = &iE[i]; if (!e->refs) { iKept -= e->bytes; iHideFlags(e->obj, 0); } e->refs++; e->used = CACurrentMediaTime(); iHit++; iDone(h, e->obj); return; }
        double t = CACurrentMediaTime(); NSData *d = iN < 1024 ? [NSData dataWithContentsOfFile:@(p)] : nil; if (!d.length) { iProv(self, h, mi); return; }
        void *arr = il2cpp_array_new(kByte, d.length); memcpy((char *)arr + 32, d.bytes, d.length); Il2Obj *tex = il2cpp_object_new(kTex); uintptr_t gch = il2cpp_gchandle_new(tex, 0); int two = 2; void *a[] = {&two, &two}; call(mTexNew, tex, a); void *n[] = {il2cpp_string_new("LocalTexture")}; call(mSetName, tex, n);
        void *l[] = {tex, arr}; Il2Obj *r = alive(tex) ? call(mLoad, NULL, l) : NULL; if (!r || !*(char *)il2cpp_object_unbox(r)) { if (alive(tex)) { void *x[] = {tex}; call(mDestroy, NULL, x); } il2cpp_gchandle_free(gch); iProv(self, h, mi); return; }
        iE[iN++] = (Img){k, strdup(p), tex, gch, 1, t, (long)callI(mTexW, tex) * callI(mTexH, tex) * 32 / 3, st.st_mtime, st.st_size}; iMiss++; iMissMs += (CACurrentMediaTime() - t) * 1000; iDone(h, tex); }
}
static void hImgRelease(void *self, void *o, const void *mi) {
    int i = 0; while (i < iN && iE[i].obj != o) i++; if (i == iN) { iRel(self, o, mi); return; }
    if (--iE[i].refs > 0) return; if (!alive(o)) { iDrop(i); return; }
    iHideFlags(o, 32); iE[i].refs = 0; iE[i].used = CACurrentMediaTime(); iKept += iE[i].bytes; iTrim(current() ? (long)cfg.imagecache << 20 : 0, self, mi); // 32 = DontUnloadUnusedAsset
}
static void imagesTick(void) { // main thread
    if (iState > 0) { static int was = -1; if (was > 0 && cfg.imagecache <= 0) iTrim(0, NULL, NULL); was = cfg.imagecache; static int n; static long lh, lm; if (++n % 120 == 0 && (iHit != lh || iMiss != lm)) { lh = iHit; lm = iMiss; L(@"images: %ld loaded (%.1f ms each), %ld handed back without loading, %.0f MB kept, %ld let go", iMiss, iMiss ? iMissMs / iMiss : 0, iHit, iKept / 1048576.0, iEvict); } return; }
    if (iState < 0 || mState != 1 || cfg.imagecache <= 0) return; iState = -1;
    void *ga = NULL; for (uint32_t i = 0; i < _dyld_image_count(); i++) if (strstr(_dyld_get_image_name(i), "/GameAssembly.dylib")) ga = dlopen(_dyld_get_image_name(i), RTLD_NOLOAD | RTLD_LAZY);
    Il2Obj *(*mobj)(const Il2Method *, Il2Class *) = dlsym(ga, "il2cpp_method_get_object"); const Il2Method *(*mfrom)(const Il2Obj *) = dlsym(ga, "il2cpp_method_get_from_reflection");
    Il2Class *k = il2_class("SI.Core", "SI.Core", "LocalTextureResourceProvider"), *ph = il2_class(NULL, "UnityEngine.ResourceManagement.ResourceProviders", "ProvideHandle"), *ic = il2_class(NULL, "UnityEngine", "ImageConversion"), *kType = il2_class("mscorlib", "System", "Type"); kTex = il2_class("UnityEngine.CoreModule", "UnityEngine", "Texture2D"); kByte = il2_class("mscorlib", "System", "Byte");
    if (!mobj || !mfrom || !k || !ph || !ic || !kType || !kTex || !kByte) { L(@"images: classes missing, left alone"); return; }
    mLoc = meth(ph, "get_Location", 0, NULL); mTexNew = meth(kTex, ".ctor", 2, "System.Int32"); mLoad = meth(ic, "LoadImage", 2, NULL); mSetName = meth(kObject, "set_name", 1, NULL); mHide = meth(kObject, "set_hideFlags", 1, NULL); mTexW = meth(kTex, "get_width", 0, NULL); mTexH = meth(kTex, "get_height", 0, NULL); mDestroy = meth(kObject, "Destroy", 1, NULL);
    const Il2Method *gen = meth(ph, "Complete", 3, NULL), *p = meth(k, "Provide", 1, NULL), *r = meth(k, "Release", 1, NULL); Il2Obj *go = gen ? mobj(gen, ph) : NULL; const Il2Method *mk = go ? meth(il2cpp_object_get_class(go), "MakeGenericMethod", 1, NULL) : NULL;
    if (mk) { void *arr = il2cpp_array_new(kType, 1); AT(arr, 32, void *) = il2cpp_type_get_object(il2cpp_class_get_type(kTex)); void *a[] = {arr}; Il2Obj *in = call(mk, go, a); mComplete = in ? mfrom(in) : NULL; }
    void **sp = p ? vslot(k, p->ptr) : NULL, **sr = r ? vslot(k, r->ptr) : NULL; if (!mComplete || !mLoc || !mTexNew || !mLoad || !mSetName || !mHide || !mTexW || !mTexH || !mDestroy || !sp || !sr) { L(@"images: the loader looks different in this game version, left alone (%d%d%d%d%d%d%d%d%d %d%d)", !!mComplete, !!mLoc, !!mTexNew, !!mLoad, !!mSetName, !!mHide, !!mTexW, !!mTexH, !!mDestroy, !!sp, !!sr); return; }
    iProv = (ImgF)*sp; iRel = (ImgF)*sr; *sr = (void *)hImgRelease; *sp = (void *)hImgProvide; iState = 1; L(@"images: freed custom images are kept for reuse (up to %d MB)", cfg.imagecache);
}
