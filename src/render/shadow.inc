// ================================================================ static shadow cache
// The floodlight shadow maps are redrawn from scratch every frame although the stadium never moves. Keep the stadium's depth in a texture of our own,
// start the atlas from a copy of it, and let only what moves be drawn. Depth testing does not care about order, so the picture is the same.
//  - an instance counts as static when its matrix (read from the game's instance buffer) has not changed for a while; otherwise it is always drawn
//  - static instances not yet in the cache are drawn into the cache instead, by an encoder that mirrors the game's state and runs before the game's
//  - anything unexpected (light or tile layout changed, a cached instance moved, camera cut) empties the cache; it refills in one frame
@interface FM27CastP : NSObject { @public int vg, vis, meta, data; } @end // first generation, kept so that a reloaded copy can read what an older one left behind
@implementation FM27CastP @end
@interface FM27CastQ : NSObject { @public int vg, vis, meta, data, vp; } @end // vis < 0: not GPU-instanced, always drawn; vp = byte offset of the light's matrix
@implementation FM27CastQ @end
#define kCast sel_registerName("fm27.cast.2") // library/function/pipeline -> buffer slots of a shadow caster
static int slotOf(NSString *s, NSString *name) { NSRange r = [s rangeOfString:[name stringByAppendingString:@" [[ buffer("]]; return r.location == NSNotFound ? -1 : [s substringWithRange:NSMakeRange(NSMaxRange(r), 2)].intValue; }
static int memberOffset(NSString *src, NSString *st, NSString *member) { // byte offset inside a struct of scalars, vectors and arrays
    NSRange o = [src rangeOfString:[NSString stringWithFormat:@"struct %@\n{", st]]; if (o.location == NSNotFound) return -1; NSRange e = [src rangeOfString:@"}" options:0 range:NSMakeRange(NSMaxRange(o), src.length - NSMaxRange(o))]; if (e.location == NSNotFound) return -1; int off = 0;
    for (NSString *raw in [[src substringWithRange:NSMakeRange(NSMaxRange(o), e.location - NSMaxRange(o))] componentsSeparatedByString:@";"]) { NSString *l = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; if (!l.length) continue;
        NSArray *p = [l componentsSeparatedByString:@" "]; NSString *t = p[0], *nm = p.lastObject; int n = 1; NSRange br = [nm rangeOfString:@"["]; if (br.location != NSNotFound) { n = [nm substringFromIndex:br.location + 1].intValue; nm = [nm substringToIndex:br.location]; } if (![@[@"float", @"int", @"uint", @"float2", @"float3", @"float4", @"int4", @"uint4", @"float4x4"] containsObject:t]) return -1;
        int sz = 4, al = 4; if ([t hasSuffix:@"4x4"]) { sz = 64; al = 16; } else if ([t hasSuffix:@"2"]) sz = al = 8; else if ([t hasSuffix:@"3"] || [t hasSuffix:@"4"]) sz = al = 16; off = (off + al - 1) / al * al; if ([nm isEqual:member]) return off; off += sz * n; }
    return -1; }
static FM27CastQ *castFrom(NSString *s) {
    if (![s containsString:@"_ShadowBias"] || ![s containsString:@"vertex Mtl_VertexOut xlatMtlMain("]) return nil; int vg = slotOf(s, @"VGlobals"), vp = memberOffset(s, @"VGlobals_Type", @"hlslcc_mtx4x4unity_MatrixVP"); if (vg < 0 || vg > 7 || vp < 0) return nil;
    FM27CastQ *p = [FM27CastQ new]; p->vg = vg; p->vp = vp; p->vis = -1; if (![s containsString:@"unity_DOTSVisibleInstances"] || [s containsString:@"_Time"] || ![s containsString:@"as_type<int>(u_xlat0.x) * 0x30"]) return p;
    int a = slotOf(s, @"UnityInstancingDOTS_InstanceVisibility"), b = slotOf(s, @"UnityDOTSInstancing_BuiltinPropertyMetadata"), c = slotOf(s, @"unity_DOTSInstanceData"); if (a >= 0 && a < 8 && b >= 0 && b < 8 && c >= 0 && c < 8) { p->vis = a; p->meta = b; p->data = c; } return p; }
static FM27CastQ *castOf(id pso) { id x = objc_getAssociatedObject(pso, kCast); if (x) return x; FM27CastP *o = objc_getAssociatedObject(pso, sel_registerName("fm27.cast.1")); if (!o) return nil; FM27CastQ *q = [FM27CastQ new]; q->vg = o->vg; q->vis = o->vis; q->meta = o->meta; q->data = o->data; q->vp = 0; objc_setAssociatedObject(pso, kCast, q, OBJC_ASSOCIATION_RETAIN); return q; }

#define SC_IDS (1 << 17)
#define SC_SET (1 << 16)
#define SC_ROWS 2 // cache height in atlas heights: room for twice as many lights as the atlas shows at once
static struct { uint64_t mh; int32_t since, cached; } gId[SC_IDS]; static uint64_t gSet[SC_SET]; static int gSetN, gScEpoch = 1; // what is in the cache
typedef struct { uint64_t light; uint32_t gen; int ok, lods; long used, born; } Slot; static Slot gSlot[32]; static uint32_t gGenNo; // one light's static shadows, wherever the game puts that light in its atlas
typedef struct { MTLViewport v; int slot; } Tile; static Tile gTl[32]; static int gTlN; static Tile *gT; // tiles met in the current pass
static id<MTLTexture> gCache; static NSUInteger gSide, gCols, gSlots; static id gTeeE; static __unsafe_unretained id gTee; static id<MTLCommandBuffer> gTeeCB; static MTLViewport gVP; static MTLScissorRect gSR; static int gScOn, gScWant, gScReset, gScDirty, gScBadN; static long gScBlock, gScBadT;
static struct { __unsafe_unretained id dss; NSUInteger cull, fill; float bias[3]; } gRS; static id<MTLRenderPipelineState> gQCopy, gQClear; static id<MTLDepthStencilState> gQDS;
static struct { long passes, draws, skipped, trisAll, trisSkip, moving, noInfo, added, teed, lod, tiles, noTile, moved, evict, cut, age; } gSS;
static inline uint64_t mix(uint64_t h, uint64_t v) { h ^= v; h *= 0x9E3779B97F4A7C15ull; return h ^ (h >> 29); }
static uint64_t hashW(const void *p, int n8) { const uint64_t *q = p; uint64_t h = 0x1234567; for (int i = 0; i < n8; i++) h = mix(h, q[i]); return h; }
static int inSet(uint64_t k, int add) { if (!k) k = 1; for (uint32_t i = (uint32_t)(k >> 40) & (SC_SET - 1);; i = (i + 1) & (SC_SET - 1)) { if (gSet[i] == k) return 1; if (!gSet[i]) { if (add) { gSet[i] = k; gSetN++; } return 0; } } }
static void slotDrop(int i) { gSlot[i].ok = 0; gSlot[i].gen = ++gGenNo; gSlot[i].lods = 0; gSlot[i].born = gFrame; gScWant = 1; }
static void scBad(NSString *why) { if (gFrame - gScBadT > 300) { gScBadT = gFrame; gScBadN = 0; } if (++gScBadN > 16) { gScBlock = gFrame + 600; gScBadN = 0; static int n; if (n++ < 5) L(@"SHC: %@ too often, pausing the shadow cache for 600 frames", why); } }
// ---- our own full-tile draws: copy a light's static shadows into the game's tile, or clear a cache slot
static NSString *const kShadowQ = @"#include <metal_stdlib>\nusing namespace metal;\nvertex float4 v(uint i [[vertex_id]]) { return float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1); }\nstruct D { float d [[depth(any)]]; };\n"
 "fragment D copy(float4 p [[position]], depth2d<float, access::read> t [[texture(65)]], constant int2& o [[buffer(29)]]) { return { t.read(uint2(int2(p.xy) + o)) }; }\nfragment D clear(constant float& z [[buffer(29)]]) { return { z }; }\n";
static BOOL quadInit(id<MTLDevice> dev, MTLPixelFormat zf) { if (gQDS) return gQCopy && gQClear; MTLDepthStencilDescriptor *sd = [MTLDepthStencilDescriptor new]; sd.depthCompareFunction = MTLCompareFunctionAlways; sd.depthWriteEnabled = YES; gQDS = [dev newDepthStencilStateWithDescriptor:sd]; NSError *e = nil;
    id<MTLLibrary> l = ((id (*)(id, SEL, id, id, NSError **))oLib)(dev, @selector(newLibraryWithSource:options:error:), kShadowQ, nil, &e); for (int i = 0; l && i < 2; i++) { MTLRenderPipelineDescriptor *q = [MTLRenderPipelineDescriptor new]; q.vertexFunction = [l newFunctionWithName:@"v"]; q.fragmentFunction = [l newFunctionWithName:i ? @"clear" : @"copy"]; q.depthAttachmentPixelFormat = zf; q.label = i ? @"FM27 clear slot" : @"FM27 static shadows"; id p = ((id (*)(id, SEL, id, NSError **))oPSO)(dev, @selector(newRenderPipelineStateWithDescriptor:error:), q, &e); if (i) gQClear = p; else gQCopy = p; }
    if (!gQCopy || !gQClear) L(@"SHC: could not build the copy pipelines: %@", e); return gQCopy && gQClear; }
static IMP mirrorOrig(SEL s); static float gScClear;
static void quad(id enc, int slot, int clear) { // leaves the encoder's state as the game set it
    static IMP iD, iC, iB, iF; if (!iD) { iD = mirrorOrig(@selector(setDepthStencilState:)); iC = mirrorOrig(@selector(setCullMode:)); iB = mirrorOrig(@selector(setDepthBias:slopeScale:clamp:)); iF = mirrorOrig(@selector(setTriangleFillMode:)); }
    ((void (*)(id, SEL, id))oSetPSO)(enc, @selector(setRenderPipelineState:), clear ? gQClear : gQCopy); ((void (*)(id, SEL, id))iD)(enc, @selector(setDepthStencilState:), gQDS); ((void (*)(id, SEL, NSUInteger))iC)(enc, @selector(setCullMode:), MTLCullModeNone); ((void (*)(id, SEL, float, float, float))iB)(enc, @selector(setDepthBias:slopeScale:clamp:), 0, 0, 0);
    if (clear) ((void (*)(id, SEL, const void *, NSUInteger, NSUInteger))oSetFBy)(enc, @selector(setFragmentBytes:length:atIndex:), &gScClear, 4, 29);
    else { int o[2] = {(int)(slot % gCols * gSide) - (int)gVP.originX, (int)(slot / gCols * gSide) - (int)gVP.originY}; ((void (*)(id, SEL, const void *, NSUInteger, NSUInteger))oSetFBy)(enc, @selector(setFragmentBytes:length:atIndex:), o, 8, 29); ((void (*)(id, SEL, id, NSUInteger))oSetFT)(enc, @selector(setFragmentTexture:atIndex:), gCache, 65); }
    static SEL sd; static IMP id_; if (!sd) { sd = @selector(drawPrimitives:vertexStart:vertexCount:); for (int i = 0; i < gDN; i++) if (gDS[i] == sd) id_ = gDI[i]; } ((void (*)(id, SEL, NSUInteger, NSUInteger, NSUInteger))id_)(enc, sd, MTLPrimitiveTypeTriangle, 0, 3);
    if (E.pso) ((void (*)(id, SEL, id))oSetPSO)(enc, @selector(setRenderPipelineState:), E.pso); if (gRS.dss) ((void (*)(id, SEL, id))iD)(enc, @selector(setDepthStencilState:), gRS.dss); ((void (*)(id, SEL, NSUInteger))iC)(enc, @selector(setCullMode:), gRS.cull); ((void (*)(id, SEL, float, float, float))iB)(enc, @selector(setDepthBias:slopeScale:clamp:), gRS.bias[0], gRS.bias[1], gRS.bias[2]);
}
static void teeView(int slot) { // the mirror encoder draws into the light's slot instead of the game's tile
    NSUInteger x = slot % gCols * gSide, y = slot / gCols * gSide; MTLViewport v = gVP; v.originX = x; v.originY = y; MTLScissorRect r = {x, y, gSide, gSide}; NSUInteger tx = (NSUInteger)gVP.originX, ty = (NSUInteger)gVP.originY;
    if (gSR.width && gSR.x >= tx && gSR.y >= ty && gSR.x + gSR.width <= tx + gSide && gSR.y + gSR.height <= ty + gSide) r = (MTLScissorRect){x + gSR.x - tx, y + gSR.y - ty, gSR.width, gSR.height};
    ((void (*)(id, SEL, MTLViewport))mirrorOrig(@selector(setViewport:)))(gTee, @selector(setViewport:), v); MTLScissorRect full = {x, y, gSide, gSide}; IMP sc = mirrorOrig(@selector(setScissorRect:));
    if (!gSlot[slot].ok) { ((void (*)(id, SEL, MTLScissorRect))sc)(gTee, @selector(setScissorRect:), full); quad(gTee, slot, 1); gSlot[slot].ok = 1; } ((void (*)(id, SEL, MTLScissorRect))sc)(gTee, @selector(setScissorRect:), r);
}
static void tileStart(id enc, FM27CastQ *p) { // first draw in a tile of this pass: which light is it?
    for (int i = 0; i < gTlN; i++) if (!memcmp(&gTl[i].v, &gVP, 32)) { gT = &gTl[i]; return; }
    static Tile none = {.slot = -1}; gT = &none; if (gTlN == 32) return; gT = &gTl[gTlN++]; gT->v = gVP; gT->slot = -1; gSS.tiles++; id<MTLBuffer> b = p ? E.vb[p->vg] : nil; if (!b || b.storageMode == MTLStorageModePrivate || gVP.width != gSide || gVP.height != gSide) { gSS.noTile++; return; }
    uint64_t l = hashW((const char *)b.contents + E.vo[p->vg] + p->vp, 8); int s = -1; for (int i = 0; i < (int)gSlots; i++) if (gSlot[i].light == l) s = i;
    if (s < 0) { for (int i = 0; i < (int)gSlots; i++) if (gSlot[i].used != gFrame && (s < 0 || gSlot[i].used < gSlot[s].used)) s = i; if (s < 0) { gSS.noTile++; return; } if (gSlot[s].light) { gSS.evict++; scBad(@"new lights"); } gSlot[s].light = l; slotDrop(s); }
    gSlot[s].used = gFrame; gT->slot = s; if (gScOn == 1 && (gTee || gSlot[s].ok)) { if (gTee && !gSlot[s].ok) teeView(s); quad(enc, s, 0); }
}
// 0 = draw normally, 1 = already in the cache, 2 = static but not in the cache yet
static int scDraw(FM27CastQ *p, uintptr_t cnt, uintptr_t ib, uintptr_t ibo, uintptr_t n, uintptr_t bv, uintptr_t pso) {
    if (gT->slot < 0) return 0; Slot *sl = &gSlot[gT->slot]; id<MTLBuffer> vb = E.vb[p->vis], mb = E.vb[p->meta], db = E.vb[p->data]; if (!vb || !mb || !db || n > 256 || !n || vb.storageMode == MTLStorageModePrivate || mb.storageMode == MTLStorageModePrivate || db.storageMode == MTLStorageModePrivate) { gSS.noInfo++; return 0; }
    const uint32_t *vis = (const uint32_t *)((const char *)vb.contents + E.vo[p->vis]); if (vis[1]) { gSS.noInfo++; return 0; } uint32_t meta = *(const uint32_t *)((const char *)mb.contents + E.vo[p->meta]) & 0x7fffffff; const char *base = (const char *)db.contents + E.vo[p->data] + meta; NSUInteger room = db.length - E.vo[p->data] - meta;
    uint64_t mesh = mix(mix(mix(mix(mix(ib, ibo), cnt), bv), pso), sl->gen); int all = 1, stat = 1; uint64_t ks[256]; int32_t fr = (int32_t)gFrame;
    for (uintptr_t i = 0; i < n; i++) { uint32_t id = vis[i * 4] & 0xffffff; if (id >= SC_IDS || (NSUInteger)(id + 1) * 48 > room) { gSS.noInfo++; return 0; } uint64_t h = hashW(base + id * 48, 6);
        if (gId[id].mh != h) { if (gId[id].mh && gId[id].cached == gScEpoch) { gScDirty = 1; gSS.moved++; } gId[id].mh = h; gId[id].since = fr; } if (fr - gId[id].since < 20) stat = 0; ks[i] = mix(mesh, id + 1); if (all && !inSet(ks[i], 0)) all = 0; }
    if (!stat) { gSS.moving++; return 0; } if (all) return 1;
    if (gTee || gScOn == 2) for (uintptr_t i = 0; i < n; i++) { uint32_t id = vis[i * 4] & 0xffffff; if (inSet(ks[i], 1)) continue; gSS.added++; if (gFrame - sl->born > 4) { sl->lods++; gSS.lod++; } gId[id].cached = gScEpoch; }
    return 2;
}
static int scAny(id enc, SEL c, uintptr_t cnt, uintptr_t ib, uintptr_t ibo, uintptr_t n, uintptr_t bv, uintptr_t bi) { // every draw of the atlas pass; 1 = do not draw it
    static SEL s8, s6; if (!s8) { s6 = @selector(drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:instanceCount:); s8 = @selector(drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:instanceCount:baseVertex:baseInstance:); }
    FM27CastQ *p = E.cast; if (!gT || memcmp(&gT->v, &gVP, 32)) tileStart(enc, p); int inst = c == s6 || c == s8, k = 0; if (c == s6) bv = bi = 0; if (!p) gSS.noInfo++; else if (inst && p->vis >= 0 && !bi) k = scDraw(p, cnt, ib, ibo, n, bv, (uintptr_t)(__bridge void *)E.pso);
    if (inst) { gSS.draws++; gSS.trisAll += cnt * n / 3; if (k == 1) { gSS.skipped++; gSS.trisSkip += cnt * n / 3; } } if (gScOn != 1) return 0;
    if (k == 2 && !gTee) gScWant = 1; return k == 1 ? 1 : k == 2 && gTee ? 2 : 0;
}
// Only during a match, and give the memory back afterwards. A texture may still be in use by frames on their way to the screen, so keep it a little longer.
static id<MTLTexture> gCacheOld; static long gCacheOldF;
static void scRelease(void) { if (!gCache) return; gCacheOld = gCache; gCacheOldF = gFrame; gCache = nil; gSide = 0; for (int i = 0; i < 32; i++) slotDrop(i); }
static void scBegin(id<MTLCommandBuffer> cb, MTLRenderPassDescriptor *d) {
    if (gCacheOld && gFrame - gCacheOldF > 8) gCacheOld = nil;
    if (!gMatchCam || !cfg.shadowcache) { if (gCache) { L(@"SHC: released"); scRelease(); } gScOn = 0; gTee = nil; gT = NULL; return; }
    gScOn = 0; gTee = nil; gT = NULL; gTlN = 0; gVP = (MTLViewport){0}; gSR = (MTLScissorRect){0}; memset(&gRS, 0, sizeof gRS); if (!cfg.shadowcache || gFrame < gScBlock) return; MTLRenderPassDepthAttachmentDescriptor *z = d.depthAttachment; id<MTLTexture> a = z.texture; if (z.loadAction != MTLLoadActionClear || z.level || z.slice) return; gSS.passes++;
    NSUInteger side = a.height; int fresh = 0; if (gSide != side || gCols != a.width / side) { gSide = side; gCols = a.width / side; gSlots = MIN(32, gCols * SC_ROWS); memset(gSlot, 0, sizeof gSlot); fresh = 1; } gScClear = z.clearDepth;
    if (gScDirty || gScReset || fresh || gSetN > SC_SET / 3) { if (gScDirty) scBad(@"cached objects moved"); if (gScReset) gSS.cut++; memset(gSet, 0, sizeof gSet); gSetN = 0; gScEpoch++; for (int i = 0; i < 32; i++) slotDrop(i); gScDirty = gScReset = 0; }
    static int rr; rr = (rr + 1) % (int)gSlots; if (gSlot[rr].ok && ((gSlot[rr].lods > 400 && gFrame - gSlot[rr].born > 120) || gFrame - gSlot[rr].born > 1800)) { gSS.age++; slotDrop(rr); } // now and then start a light afresh: other detail levels, objects that disappeared
    if (cfg.shadowcache == 2) { gScOn = 2; return; }
    if (cb.status != MTLCommandBufferStatusNotEnqueued || !quadInit(cb.device, a.pixelFormat)) return;
    if (!gCache || gCache.width != a.width || gCache.height != side * SC_ROWS || gCache.pixelFormat != a.pixelFormat) { NSUInteger oldSide = gSide; scRelease(); gSide = oldSide; MTLTextureDescriptor *t = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:a.pixelFormat width:a.width height:side * SC_ROWS mipmapped:NO]; t.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead; t.storageMode = MTLStorageModePrivate; gCache = [cb.device newTextureWithDescriptor:t]; gCache.label = @"FM27 static shadows"; for (int i = 0; i < 32; i++) slotDrop(i); L(@"SHC: cache %lux%lu f%lu, %lu lights", (unsigned long)gCache.width, (unsigned long)gCache.height, (unsigned long)a.pixelFormat, (unsigned long)gSlots); if (!gCache) return; }
    if (gScWant) { // mirror this pass into the cache; that command buffer is committed first, so whatever it draws is there when the game's pass copies from it
        gTeeCB = [cb.commandQueue commandBuffer]; MTLRenderPassDescriptor *t = [MTLRenderPassDescriptor renderPassDescriptor]; t.depthAttachment.texture = gCache; t.depthAttachment.loadAction = MTLLoadActionLoad; t.depthAttachment.storeAction = MTLStoreActionStore;
        gTeeE = ((id (*)(id, SEL, id))oRender)(gTeeCB, @selector(renderCommandEncoderWithDescriptor:), t); gTee = gTeeE; gScWant = 0; if (gTee) gSS.teed++; }
    gScOn = 1;
}
static void scEnd(void) { if (gTee) { gTee = nil; ((void (*)(id, SEL))oEnd)(gTeeE, @selector(endEncoding)); gTeeE = nil; ((void (*)(id, SEL))oCommit)(gTeeCB, @selector(commit)); gTeeCB = nil; } gScOn = 0;
    static long next; if (gLab && gFrame > next && gSS.passes) { next = gFrame + 240; double p = gSS.passes; int ok = 0; for (int i = 0; i < (int)gSlots; i++) ok += gSlot[i].ok; L(@"SHC%s: per pass %.0f draws %.0fk tris, skipped %.0f draws %.0fk tris (%.0f%%) | moving %.1f unreadable %.1f new %.2f | tiles %.1f unknown %.2f | refills %ld/%ld passes | moved %ld evicted %ld cuts %ld refreshed %ld late additions %ld | set %d lights %d", cfg.shadowcache == 2 ? " (dry run)" : "", gSS.draws / p, gSS.trisAll / p / 1e3, gSS.skipped / p, gSS.trisSkip / p / 1e3, 100.0 * gSS.trisSkip / MAX(1, gSS.trisAll), gSS.moving / p, gSS.noInfo / p, gSS.added / p, gSS.tiles / p, gSS.noTile / p, gSS.teed, gSS.passes, gSS.moved, gSS.evict, gSS.cut, gSS.age, gSS.lod, gSetN, ok); memset(&gSS, 0, sizeof gSS); } }
// State setters nobody else needs to see: forward them to the mirror encoder too. Integer and floating-point arguments travel in separate registers.
typedef void (*AnyFn)(id, SEL, uintptr_t, uintptr_t, uintptr_t, uintptr_t, uintptr_t, uintptr_t, double, double, double, double);
static SEL gMS[40]; static IMP gMI[40]; static int gMN;
static void hMirror(id self, SEL _cmd, uintptr_t a, uintptr_t b, uintptr_t c, uintptr_t d, uintptr_t e, uintptr_t f, double p, double q, double r, double s) {
    static SEL sV, sS, sD, sC, sB; if (!sV) { sB = @selector(setDepthBias:slopeScale:clamp:); sC = @selector(setCullMode:); sD = @selector(setDepthStencilState:); sS = @selector(setScissorRect:); sV = @selector(setViewport:); } int tee = gTee && self == E.enc; if (_cmd == sV && self == E.enc) E.vp = *(MTLViewport *)a;
    if (self == E.enc && E.atl) { if (_cmd == sV) { gVP = *(MTLViewport *)a; tee = 0; } else if (_cmd == sS) { gSR = *(MTLScissorRect *)a; tee = 0; } else if (_cmd == sD) gRS.dss = (__bridge id)(void *)a; else if (_cmd == sC) gRS.cull = a; else if (_cmd == sB) { memcpy(&gRS.bias[0], &p, 4); memcpy(&gRS.bias[1], &q, 4); memcpy(&gRS.bias[2], &r, 4); } }
    for (int i = 0; i < gMN; i++) if (gMS[i] == _cmd) { if (tee) ((AnyFn)gMI[i])(gTee, _cmd, a, b, c, d, e, f, p, q, r, s); ((AnyFn)gMI[i])(self, _cmd, a, b, c, d, e, f, p, q, r, s); return; }
}
static IMP mirrorOrig(SEL s) { for (int i = 0; i < gMN; i++) if (gMS[i] == s) return gMI[i]; return NULL; }
static void mirrorHooks(Class c) {
    for (NSString *n in @[@"setViewport:", @"setViewports:count:", @"setScissorRect:", @"setScissorRects:count:", @"setDepthStencilState:", @"setCullMode:", @"setFrontFacingWinding:", @"setDepthBias:slopeScale:clamp:", @"setDepthClipMode:", @"setStencilReferenceValue:", @"setTriangleFillMode:", @"setVertexBytes:length:atIndex:", @"setVertexSamplerState:atIndex:", @"setVertexSamplerStates:withRange:", @"setFragmentSamplerState:atIndex:", @"setFragmentSamplerStates:withRange:",
                          @"useResource:usage:", @"useResources:count:usage:", @"useResource:usage:stages:", @"useResources:count:usage:stages:", @"useHeap:", @"useHeaps:count:", @"useHeap:stages:", @"useHeaps:count:stages:"]) { SEL s = NSSelectorFromString(n); if (!class_getInstanceMethod(c, s)) continue; gMS[gMN] = s; gMI[gMN] = swz(c, s, (IMP)hMirror); gMN++; } }
