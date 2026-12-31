// ================================================================ motion: real motion vectors, and no wasted geometry
// The game renders the whole stadium twice more than it needs: a depth+normals prepass that only feeds a decal pass with no decals in it, and a
// motion pass for static geometry. And its build lacks URP's camera-motion shader, so pitch, crowd and players get no motion at all.
//  - the prepass becomes "how far did this player's vertex move since the last frame" (clip-space delta, players only, exact skinning via last frame's bone texture)
//  - the motion pass draws nothing; a compute pass derives motion for every pixel from depth, the camera matrices and that delta
#define kSrc  sel_registerName("fm27.src")   // library/function -> MSL source (player shaders only)
#define kDesc sel_registerName("fm27.desc")  // pipeline -> its descriptor
#define kDyn  sel_registerName("fm27.dyn.4") // pipeline -> DynP, or NSNull when there is none
@interface FM27DynP : NSObject { @public id<MTLRenderPipelineState> pso; int tq, mat, pd, vg, idxOff, mslot; volatile int state; } @end // state 0 compiling, 1 ready, -1 unusable
@implementation FM27DynP @end
static Class cDynP; // hot reload: each copy of the module registers its own class name
static id<MTLTexture> gPoseT[2], gDynT[2]; static __unsafe_unretained id<MTLTexture> gDynZ, gTQ; static __unsafe_unretained id<MTLTexture> gPre[3]; static int gPreSeen; static long gPreBlock, gPreClean, gDynFrames, gSkipped, gReaders;
static id<MTLComputePipelineState> gMotion;
typedef struct { float m[16]; int idx; long fr; uintptr_t ib; } DynM; static DynM gTab[2][512]; static int gTabN[2]; static long gDynNo;
static NSString *const kMotion = @"#include <metal_stdlib>\nusing namespace metal;\n"
 "struct U { float4x4 inv, vp, pvp; float4 ball, ballD; };\n"
 "kernel void motion(depth2d<float, access::read> Z [[texture(0)]], texture2d<float, access::read> D [[texture(1)]], depth2d<float, access::read> DZ [[texture(2)]], texture2d<float, access::write> O [[texture(3)]], constant U& u [[buffer(0)]], constant int& dyn [[buffer(1)]], uint2 g [[thread_position_in_grid]]) {\n"
 "  float z = Z.read(g); float2 uv = (float2(g) + 0.5) / float2(O.get_width(), O.get_height());\n"
 "  float4 h = u.inv * float4(uv.x * 2 - 1, 1 - uv.y * 2, z, 1); float3 w = h.xyz / h.w, p = w;\n"
 "  if (dyn) { float dz = DZ.read(g); if (dz > 0 && abs(dz - z) < 0.004 * z) p = w - (u.inv * D.read(g)).xyz; }\n"
 "  if (u.ball.w > 0 && distance(w, u.ball.xyz) < u.ball.w) p = w - u.ballD.xyz;\n"
 "  float4 a = u.vp * float4(w, 1), b = u.pvp * float4(p, 1); float2 m = b.w > 0 && a.w > 0 ? (b.xy / b.w - a.xy / a.w) * float2(0.5, -0.5) : float2(0);\n"
 "  O.write(float4(m, 0, 0), g);\n}\n";

// Turn "vertex Mtl_VertexOut xlatMtlMain(params) { body }" into a plain function and call it for this frame and the last one.
static NSString *dynSource(NSString *src, FM27DynP *o) {
    NSRange v = [src rangeOfString:@"vertex Mtl_VertexOut xlatMtlMain("]; if (v.location == NSNotFound || ![src containsString:@"hlslcc_mtx4x4unity_ObjectToWorld[4]"]) return nil;
    NSUInteger ps = NSMaxRange(v); NSRange pe = [src rangeOfString:@")\n{" options:0 range:NSMakeRange(ps, src.length - ps)]; if (pe.location == NSNotFound) return nil;
    NSString *params = [src substringWithRange:NSMakeRange(ps, pe.location - ps)]; NSMutableArray *plain = [NSMutableArray array], *cur = [NSMutableArray array], *prev = [NSMutableArray array]; o->tq = o->mat = o->pd = o->vg = o->idxOff = -1;
    NSRegularExpression *attr = [NSRegularExpression regularExpressionWithPattern:@"\\[\\[ *([a-z_]+)(?:\\((\\d+)\\))? *\\]\\]" options:0 error:nil];
    for (NSString *raw in [params componentsSeparatedByString:@",\n"]) {
        NSTextCheckingResult *m = [attr firstMatchInString:raw options:0 range:NSMakeRange(0, raw.length)]; if (!m) return nil;
        NSString *decl = [[raw substringToIndex:m.range.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; NSString *name = [decl componentsSeparatedByString:@" "].lastObject; while ([name hasPrefix:@"&"] || [name hasPrefix:@"*"]) name = [name substringFromIndex:1];
        int slot = [m rangeAtIndex:2].location == NSNotFound ? -1 : [raw substringWithRange:[m rangeAtIndex:2]].intValue; NSString *pv = name;
        if ([name isEqual:@"_TransQuatTexture"]) { o->tq = slot; pv = @"fm27_ptq"; } else if ([name isEqual:@"UnityPerMaterial"]) o->mat = slot; else if ([name isEqual:@"VGlobals"]) o->vg = slot;
        else if ([name isEqual:@"UnityPerDraw"]) { o->pd = slot; decl = @"thread const UnityPerDraw_Type& UnityPerDraw"; pv = @"fm27_pd"; }
        [plain addObject:decl]; [cur addObject:[name isEqual:@"UnityPerDraw"] ? @"fm27_cd" : name]; [prev addObject:pv];
    }
    if (o->pd < 0 || o->pd > 3 || o->tq > 3 || o->mat > 3) return nil;
    if (o->tq >= 0) { if (o->mat < 0 || ![src containsString:@"struct UnityPerMaterial_Type\n{\n    float4 _BindPose_TexelSize;\n    float4 _TransQuatTexture_TexelSize;\n    float4 _BonesScalesTexture_TexelSize;\n    float _TransformIndex;"]) return nil; o->idxOff = 48; }
    o->mslot = 27; NSMutableString *s = [src mutableCopy]; [s replaceCharactersInRange:NSMakeRange(v.location, NSMaxRange(pe) - v.location) withString:[NSString stringWithFormat:@"static Mtl_VertexOut fm27_orig(\n%@)\n{", [plain componentsJoinedByString:@",\n"]]];
    [s appendFormat:@"\nstruct FM27_VO { float4 pos [[position]]; float4 d [[user(fm27d)]]; };\nvertex FM27_VO fm27_vs(%@,\n constant float4* fm27_pm [[buffer(27)]]%@) {\n"
        "  UnityPerDraw_Type fm27_cd, fm27_pd; for (int i = 0; i < 4; i++) { fm27_cd.hlslcc_mtx4x4unity_ObjectToWorld[i] = UnityPerDraw.hlslcc_mtx4x4unity_ObjectToWorld[i]; fm27_pd.hlslcc_mtx4x4unity_ObjectToWorld[i] = fm27_pm[i]; }\n%@"
        "  FM27_VO o; o.pos = fm27_orig(%@).mtl_Position; o.d = o.pos - fm27_orig(%@).mtl_Position; return o; }\nfragment float4 fm27_fs(FM27_VO i [[stage_in]]) { return i.d; }\n",
        params, o->tq >= 0 ? @",\n texture2d<float, access::sample> fm27_ptq [[texture(30)]]" : @"", [src containsString:@"hlslcc_mtx4x4unity_WorldToObject[4]"] ? @"  for (int i = 0; i < 4; i++) fm27_cd.hlslcc_mtx4x4unity_WorldToObject[i] = fm27_pd.hlslcc_mtx4x4unity_WorldToObject[i] = float4(i == 0, i == 1, i == 2, i == 3);\n" : @"",
        [cur componentsJoinedByString:@", "], [prev componentsJoinedByString:@", "]];
    return s;
}
static BOOL inv44(const double *m, double *o);
static IMP oLib, oPSO; static long gDynOK, gDynBad;
static FM27DynP *dynFor(id pso) { // the player variant of a pipeline, compiled in the background the first time it is needed
    id x = objc_getAssociatedObject(pso, kDyn); if (x) return x == NSNull.null ? nil : x;
    MTLRenderPipelineDescriptor *d = objc_getAssociatedObject(pso, kDesc); NSString *src = d ? objc_getAssociatedObject(d.vertexFunction, kSrc) : nil; FM27DynP *o = src ? [cDynP new] : nil; NSString *ns = o ? dynSource(src, o) : nil;
    if (!ns) { static int n; if (n++ < 6) L(@"MOT: no player variant for %@ (%@)", [pso label], !d ? @"no descriptor" : !src ? @"no source" : @"unexpected shader"); objc_setAssociatedObject(pso, kDyn, NSNull.null, OBJC_ASSOCIATION_RETAIN); return nil; }
    objc_setAssociatedObject(pso, kDyn, o, OBJC_ASSOCIATION_RETAIN); NSString *label = [pso label]; id<MTLDevice> dev = [pso device];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ NSError *e = nil; id<MTLLibrary> l = ((id (*)(id, SEL, id, id, NSError **))oLib)(dev, @selector(newLibraryWithSource:options:error:), ns, nil, &e); MTLRenderPipelineDescriptor *q = [MTLRenderPipelineDescriptor new];
        if (l) { q.vertexFunction = [l newFunctionWithName:@"fm27_vs"]; q.fragmentFunction = [l newFunctionWithName:@"fm27_fs"]; q.vertexDescriptor = d.vertexDescriptor; q.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA16Float; q.depthAttachmentPixelFormat = d.depthAttachmentPixelFormat; q.stencilAttachmentPixelFormat = d.stencilAttachmentPixelFormat; q.rasterSampleCount = 1; q.label = @"FM27 player motion";
            o->pso = ((id (*)(id, SEL, id, NSError **))oPSO)(dev, @selector(newRenderPipelineStateWithDescriptor:error:), q, &e); }
        o->state = o->pso ? 1 : -1; if (o->pso) { if (++gDynOK == 1) L(@"MOT: first player variant ready (%@)", label); } else { static int n; if (++gDynBad && n++ < 5) L(@"MOT: player variant of %@ failed: %@", label, e.localizedDescription); } });
    return o;
}
static BOOL isPrepass(MTLRenderPassDescriptor *d) { id<MTLTexture> a = d.colorAttachments[0].texture, b = d.colorAttachments[1].texture, z = d.depthAttachment.texture; return a && b && z && a.pixelFormat == MTLPixelFormatRGBA8Snorm && b.pixelFormat == MTLPixelFormatR16Uint && a.width >= 800 && !d.colorAttachments[2].texture && d.depthAttachment.loadAction == MTLLoadActionClear; }
static BOOL isMotionPass(MTLRenderPassDescriptor *d) { id<MTLTexture> a = d.colorAttachments[0].texture; return a && a.pixelFormat == MTLPixelFormatRG16Float && a.width >= 800 && d.depthAttachment.texture && !d.colorAttachments[1].texture; }
static BOOL isDBuffer(MTLRenderPassDescriptor *d) { return d.colorAttachments[0].texture.pixelFormat == MTLPixelFormatRGBA8Unorm_sRGB && d.colorAttachments[1].texture && d.colorAttachments[2].texture && d.depthAttachment.texture; }
// Anything but the decal pass sampling a prepass result means the prepass matters here: give it back to the game for a while.
static void preReader(id<MTLTexture> t) { if (!t || !gPreSeen || E.isDB) return; if (t == gPre[0] || t == gPre[1] || t == gPre[2]) { gPreClean = 0; if (gDynOn) { gDynOn = 0; gPreBlock = gFrame + 600; } if (gReaders++ < 4) L(@"MOT: the prepass result is read by a pass %lux%lu f%lu; leaving the prepass alone", (unsigned long)E.c0.width, (unsigned long)E.c0.height, (unsigned long)E.c0.pixelFormat); } }
static MTLRenderPassDescriptor *motionPass(id<MTLCommandBuffer> cb, MTLRenderPassDescriptor *d, int *kind) { // kind: 1 player pass, 2 draw nothing, 3 decal pass
    if (isPrepass(d)) { gPre[0] = d.colorAttachments[0].texture; gPre[1] = d.colorAttachments[1].texture; gPre[2] = d.depthAttachment.texture; gPreSeen = 1; gDynZ = nil; if (gFrame > gPreBlock) gPreClean++; gDynOn = cfg.motion && cfg.upscale && gActive && gPreClean > 20; if (!gDynOn) return d;
        id<MTLTexture> a = gPre[0]; gDyn = nil; for (int i = 0; i < 2; i++) if (gDynT[i].width == a.width && gDynT[i].height == a.height) gDyn = gDynT[i];
        if (!gDyn) { MTLTextureDescriptor *t = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float width:a.width height:a.height mipmapped:NO]; t.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead; t.storageMode = MTLStorageModePrivate; gDyn = [cb.device newTextureWithDescriptor:t]; gDyn.label = @"FM27 player motion"; gDynT[0] = gDynT[1]; gDynT[1] = gDyn; }
        MTLRenderPassDescriptor *n = [d copy]; n.colorAttachments[0].texture = gDyn; n.colorAttachments[0].loadAction = MTLLoadActionClear; n.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0); n.colorAttachments[0].storeAction = MTLStoreActionStore; n.colorAttachments[1] = nil; n.depthAttachment.storeAction = MTLStoreActionStore;
        gDynZ = gPre[2]; gTQ = nil; static long lastF; if (gFrame != lastF) { gDynNo++; gTabN[gDynNo & 1] = 0; if (gFrame != lastF + 1) gTabN[~gDynNo & 1] = 0; lastF = gFrame; } gDynFrames++; *kind = 1; return n; }
    if (isMotionPass(d) && gDynOn && !cfg.mvcheck) { *kind = 2; return d; }
    if (isDBuffer(d)) *kind = 3;
    return d;
}
static BOOL dynDraw(id enc, uintptr_t ib) { // bind last frame's pose for one player part; NO = do not draw it
    FM27DynP *p = E.dynp; if (!p || p->state != 1) return NO; id<MTLBuffer> b = E.vb[p->pd]; if (!b || b.storageMode == MTLStorageModePrivate) return NO; const float *M = (const float *)((const char *)b.contents + E.vo[p->pd]); int idx = -1;
    if (p->idxOff >= 0) { id<MTLBuffer> m = E.vb[p->mat]; if (!m || m.storageMode == MTLStorageModePrivate) return NO; idx = (int)*(const float *)((const char *)m.contents + E.vo[p->mat] + p->idxOff); }
    if (gLab && p->vg >= 0 && p->vg < 8) { static long nf = -1; static int n, okN, off1, bad; id<MTLBuffer> g = E.vb[p->vg]; int tg = gLastTag % 255 + 1; if (nf != gFrame && g && g.storageMode != MTLStorageModePrivate && gJ[tg].ok) { nf = gFrame; const float *A = (const float *)((const char *)g.contents + E.vo[p->vg]); int hit = -9;
        for (int k = 0; k < 4 && hit < -8; k++) { int t2 = (tg - 1 + (k == 3 ? 254 : k)) % 255 + 1; double B[16], C[16]; for (int i = 0; i < 16; i++) B[i] = gJ[t2].inv[i]; if (!gJ[t2].ok || !inv44(B, C)) continue; float m = 0; for (int i = 0; i < 16; i++) m = fmaxf(m, fabsf((float)C[i] - A[i]) / fmaxf(1, fabsf(A[i]))); if (m < 0.0002f) hit = k == 3 ? -1 : k; }
        n++; if (hit == 0) okN++; else if (hit > -9) off1++; else bad++; if (n == 200) { L(@"MOT: camera matrix check over 200 frames: exact with the expected tag %d, with a neighbouring tag %d, no match %d", okN, off1, bad); n = okN = off1 = bad = 0; } } }
    DynM *now = gTab[gDynNo & 1], *was = gTab[~gDynNo & 1]; int nn = gTabN[gDynNo & 1], wn = gTabN[~gDynNo & 1]; const float *P = M;
    if (idx >= 0) { for (int i = 0; i < wn; i++) if (was[i].idx == idx) { P = was[i].m; break; } }
    else { float best = 1.0f; for (int i = 0; i < wn; i++) if (was[i].idx < 0 && was[i].ib == ib) { float x = was[i].m[12] - M[12], y = was[i].m[13] - M[13], z = was[i].m[14] - M[14], q = x*x + y*y + z*z; if (q < best) { best = q; P = was[i].m; } } }
    int have = 0; if (idx >= 0) for (int i = 0; i < nn; i++) if (now[i].idx == idx) { have = 1; break; }
    if (!have && nn < 512) { memcpy(now[nn].m, M, 64); now[nn].idx = idx; now[nn].ib = ib; gTabN[gDynNo & 1] = nn + 1; }
    [enc setVertexBytes:P length:64 atIndex:p->mslot];
    if (p->tq >= 0) { id<MTLTexture> t = E.vt[p->tq]; if (!t) return NO; gTQ = t; id<MTLTexture> gPrevTQ = gPoseT[~gDynNo & 1]; BOOL ok = P != M && gPrevTQ && gPrevTQ.width == t.width && gPrevTQ.height == t.height && gPrevTQ.pixelFormat == t.pixelFormat; ((void (*)(id, SEL, id, NSUInteger))oSetVT)(enc, @selector(setVertexTexture:atIndex:), ok ? gPrevTQ : t, 30); }
    return YES;
}
static BOOL buildMotion(id<MTLCommandBuffer> cb, id<MTLTexture> depth, int tag) { // -> gOwnMV: previous minus current position, in UV units of the texture
    if (!gJ[tag].ok || !gMotion) return NO; if (!gOwnMV || gOwnMV.width != depth.width || gOwnMV.height != depth.height) { MTLTextureDescriptor *t = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRG16Float width:depth.width height:depth.height mipmapped:NO]; t.usage = MTLTextureUsageShaderWrite | MTLTextureUsageShaderRead; t.storageMode = MTLStorageModePrivate; gOwnMV = [cb.device newTextureWithDescriptor:t]; }
    int dyn = gDynOn && gDynZ && gDyn.width == depth.width && gDynZ.width == depth.width && gDynZ.height == depth.height; id<MTLComputeCommandEncoder> ce = ((id (*)(id, SEL))oCompute)(cb, @selector(computeCommandEncoder)); ce.label = @"FM27 motion"; [ce setComputePipelineState:gMotion];
    [ce setTexture:depth atIndex:0]; [ce setTexture:dyn ? gDyn : gOwnMV atIndex:1]; [ce setTexture:dyn ? gDynZ : depth atIndex:2]; [ce setTexture:gOwnMV atIndex:3]; [ce setBytes:gJ[tag].inv length:16 * 4 * 3 + 32 atIndex:0]; [ce setBytes:&dyn length:4 atIndex:1];
    [ce dispatchThreads:MTLSizeMake(depth.width, depth.height, 1) threadsPerThreadgroup:MTLSizeMake(16, 16, 1)]; [ce endEncoding];
    static long poseF; if (dyn && gTQ && poseF != gFrame) { poseF = gFrame; id<MTLTexture> k = gPoseT[gDynNo & 1]; if (!k || k.width != gTQ.width || k.height != gTQ.height || k.pixelFormat != gTQ.pixelFormat) { MTLTextureDescriptor *t = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:gTQ.pixelFormat width:gTQ.width height:gTQ.height mipmapped:NO]; t.usage = MTLTextureUsageShaderRead; t.storageMode = MTLStorageModePrivate; gPoseT[gDynNo & 1] = k = [cb.device newTextureWithDescriptor:t]; }
        id<MTLBlitCommandEncoder> be = ((id (*)(id, SEL))oBlit)(cb, @selector(blitCommandEncoder)); be.label = @"FM27 keep pose"; [be copyFromTexture:gTQ toTexture:k]; [be endEncoding]; }
    return YES;
}
