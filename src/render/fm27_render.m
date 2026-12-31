// fm27_render: two rendering fixes for Football Manager 27 on macOS, in-process only (no game files changed).
//
// 1. Upscaling (upscale, scale, motion): only the 3D match view renders at a lower resolution, with URP's own sub-pixel jitter; MetalFX Temporal rebuilds it
//    at full resolution. The UI is a separate layer and stays native. Motion vectors are computed here from the camera and the players' own animation.
// 2. Floodlight shadows: the stadium's shadows are kept instead of being redrawn every frame (shadowcache), and the filter follows the game's shadow
//    option, which so far only reached the sun (softshadow). hsm=1 additionally rewrites shaders to skip the filter where the answer is known;
//    it measured no net gain on an M4 once the filter is light, so it is off.
//
// Config (re-read while playing): ~/Library/fm27_fsfix/render/render.cfg   Log: render.log next to it.
#include <pthread.h>
#include <signal.h>
#include <fcntl.h>
#include <unistd.h>
#include <execinfo.h>
#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#import <MetalFX/MetalFX.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <CommonCrypto/CommonDigest.h>
#include <sys/stat.h>
#include <math.h>
#include "il2.h"

// ================================================================ util
static NSString *gDir, *gLab; static FILE *gLog; static char gGen[24]; static BOOL current(void) { const char *g = getenv("FM27_RENDER_GEN"); return g && !strcmp(g, gGen); }
static void L(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt); NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap]; va_end(ap);
    if (gLog) { fprintf(gLog, "%.3f %s\n", CACurrentMediaTime(), s.UTF8String); fflush(gLog); }
}
static struct { int upscale, hsm, shadowcache, autoexp; float scale, mipbias; int motion, mvcheck, softshadow, reports, imagecache, hotcap, crowd, pitch; } cfg = {1, 0, 1, 0, 0.6f, 0, 1, 0, 1, 0, 128, 0, 1, 1};
static int gHsm; // shaders can only be rewritten while they load: decided once, at start
static int gActive; static volatile int gMatchCam; @class FM27DynP, FM27Crowd;
static IMP (*coreHook)(Class, SEL, IMP);
static IMP swz(Class c, SEL s, IMP n) { if (coreHook) return coreHook(c, s, n); Method m = class_getInstanceMethod(c, s); return m ? method_setImplementation(m, n) : NULL; }
#define kPend sel_registerName("fm27.pend")
#define kTag  sel_registerName("fm27.tag")
#include "msl_patch.inc"

// ================================================================ frame state (render thread)
typedef struct { __unsafe_unretained id enc; __unsafe_unretained id<MTLTexture> dt; int isTaa, isFinal, tagRead; __unsafe_unretained id<MTLTexture> c0; __unsafe_unretained id<MTLTexture> ft[4]; __unsafe_unretained id fb[16]; NSUInteger fo[16]; __unsafe_unretained id vb[12]; NSUInteger vo[12]; __unsafe_unretained id<MTLTexture> vt[4]; int kind, isDB, atl; __unsafe_unretained FM27DynP *dynp; __unsafe_unretained id cast, pso, crowdP; __unsafe_unretained FM27Crowd *crowd; BOOL pitch; MTLViewport vp; } EncState;
static EncState E; static int eDraws;
// Which depth buffer belongs to the scene colour: the one most draws used together with a colour target of that format.
static struct { id<MTLTexture> d; MTLPixelFormat cf; int draws; } gDT[16]; static int gDTn;
static id<MTLTexture> sceneDepth(MTLPixelFormat cf, NSUInteger w, NSUInteger h) { int b = -1; for (int i = 0; i < gDTn; i++) if (gDT[i].cf == cf && gDT[i].d.width == w && gDT[i].d.height == h && (b < 0 || gDT[i].draws > gDT[b].draws)) b = i; return b < 0 ? nil : gDT[b].d; }
static void readTag(void);
// The jitter tag (1..255) rides in _TaaFrameInfluence as 1 - tag/2^20: still "take the current frame" for the shader.
#define TAG_ENC(t) (1.0f - (t) / 1048576.0f)
static int tagDec(float v) { float t = (1.0f - v) * 1048576.0f; int i = (int)lroundf(t); return i >= 1 && i <= 255 && fabsf(t - i) < 0.01f ? i : -1; }
static struct { int taa, done, tag; NSUInteger rw, rh; __unsafe_unretained id<MTLTexture> hist, out, sub; __unsafe_unretained id<MTLBuffer> tb; NSUInteger to; } F;
static int gLastTag, gUsedTag; static id<MTLBuffer> gVerB; static NSUInteger gVerO; static long gTagHit, gTagLate, gTagGuess, gTagOK, gTagBad;
static id<MTLTexture> gMV, gDepth, gLastColor, gR32;
static struct { NSUInteger rw, rh, ow, oh; MTLPixelFormat f; int early; } gView[4]; static int gViewN;
#define VIEW() ({ int _i = 0; for (; _i < gViewN; _i++) if (gView[_i].rw == F.rw && gView[_i].rh == F.rh && gView[_i].f == F.out.pixelFormat) break; _i < gViewN ? &gView[_i] : NULL; })
// early = nothing at render resolution touches the colour after TAA, so upscale before bloom and feed every later pass
static volatile long gFrame, gUpscaled, gMissNoInput;
static int gTaaTagOff = 68;                // byte offset of _TaaFrameInfluence in the TAA shader's globals
static struct { float jx, jy; int reset, ok; float inv[16], vp[16], pvp[16], ball[4], ballD[4]; } gJ[256]; // one entry per frame tag
static NSString *gShot; static __unsafe_unretained id<MTLTexture> gFrameTex; static NSUInteger gFrameW;
static int gTrN; static int gTrace; static NSMutableString *gTr; static int gSeq; static int gSeqTotal;

// ================================================================ HSM: min/max map of the additional-light shadow atlas
static IMP oRender, oCompute, oComputeDT, oComputeDesc, oBlit, oBlitDesc, oCommit, oNext;
static id<MTLComputePipelineState> gTile, gDilate; static id<MTLTexture> gTiles, gMM, gIdent; static long gMMFrame = -1, gBuilt;
static NSString *const kKernels = @"#include <metal_stdlib>\nusing namespace metal;\n"
 "kernel void tileMinMax(depth2d<float, access::read> atlas [[texture(0)]], texture2d<float, access::write> tiles [[texture(1)]], uint2 g [[thread_position_in_grid]]) {\n"
 "  uint W = atlas.get_width(), H = atlas.get_height(); if (g.x >= tiles.get_width() || g.y >= tiles.get_height()) return;\n"
 "  float mn = 3.0, mx = -3.0;\n"
 "  for (uint y = 0; y < 8; y++) for (uint x = 0; x < 8; x++) { uint2 p = g * 8 + uint2(x, y); if (p.x < W && p.y < H) { float d = atlas.read(p); mn = min(mn, d); mx = max(mx, d); } }\n"
 "  tiles.write(float4(mn, mx, 0, 0), g);\n}\n"
 "kernel void dilate(texture2d<float, access::read> tiles [[texture(0)]], texture2d<float, access::write> outT [[texture(1)]], uint2 g [[thread_position_in_grid]]) {\n"
 "  int w = tiles.get_width(), h = tiles.get_height(); if ((int)g.x >= w || (int)g.y >= h) return;\n"
 "  float mn = 3.0, mx = -3.0;\n"
 "  for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) { int2 q = clamp(int2(g) + int2(dx, dy), int2(0), int2(w - 1, h - 1)); float2 v = tiles.read(uint2(q)).xy; mn = min(mn, v.x); mx = max(mx, v.y); }\n"
 "  outT.write(float4(mn, mx, 0, 0), g);\n}\n";
static BOOL isAtlasPass(MTLRenderPassDescriptor *d) {
    for (int i = 0; i < 8; i++) if (d.colorAttachments[i].texture) return NO;
    id<MTLTexture> t = d.depthAttachment.texture; return t && t.width >= 4096 && (t.usage & MTLTextureUsageShaderRead);
}
static void flush(id<MTLCommandBuffer> cb) {
    id<MTLTexture> atlas = objc_getAssociatedObject(cb, kPend); if (!atlas) return;
    objc_setAssociatedObject(cb, kPend, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSUInteger tw = (atlas.width + 7) / 8, th = (atlas.height + 7) / 8;
    if (!gMM || gMM.width != tw || gMM.height != th) {
        MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRG32Float width:tw height:th mipmapped:NO];
        td.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite; td.storageMode = MTLStorageModePrivate;
        gTiles = [cb.device newTextureWithDescriptor:td]; gMM = [cb.device newTextureWithDescriptor:td];
    }
    id<MTLComputeCommandEncoder> ce = ((id (*)(id, SEL))oCompute)(cb, @selector(computeCommandEncoder)); ce.label = @"FM27 HSM";
    MTLSize tg = MTLSizeMake(8, 8, 1), n = MTLSizeMake(tw, th, 1);
    [ce setComputePipelineState:gTile]; [ce setTexture:atlas atIndex:0]; [ce setTexture:gTiles atIndex:1]; [ce dispatchThreads:n threadsPerThreadgroup:tg];
    [ce setComputePipelineState:gDilate]; [ce setTexture:gTiles atIndex:0]; [ce setTexture:gMM atIndex:1]; [ce dispatchThreads:n threadsPerThreadgroup:tg];
    [ce endEncoding]; gMMFrame = gFrame; { static int once; if (!once++) L(@"command buffers retain their resources: %d", cb.retainedReferences); }
    if (++gBuilt == 1) L(@"HSM: first min/max build (atlas %lux%lu)", (unsigned long)atlas.width, (unsigned long)atlas.height);
}

#include "guard.inc"
// ================================================================ MetalFX temporal upscale
static id<MTLFXTemporalScaler> gScaler; static id<MTLTexture> gOut, gOutView, gInView; static __unsafe_unretained id<MTLTexture> gInViewOf;
static MTLPixelFormat linearOf(MTLPixelFormat f) { switch (f) { case MTLPixelFormatRGBA8Unorm_sRGB: return MTLPixelFormatRGBA8Unorm; case MTLPixelFormatBGRA8Unorm_sRGB: return MTLPixelFormatBGRA8Unorm; default: return f; } }
static float gSX = -1, gSY = -1, gJX = 1, gJY = 1; // sign conventions (URP -> MetalFX), settled by replaying captured frames
static void dumpTex(id<MTLCommandBuffer> cb, id<MTLTexture> t, NSString *name) {
    if (!t) return; NSUInteger bpp; MTLBlitOption opt = MTLBlitOptionNone; MTLPixelFormat f = t.pixelFormat;
    switch (f) { case MTLPixelFormatRGBA16Float: bpp = 8; break; case MTLPixelFormatDepth16Unorm: case MTLPixelFormatR16Float: bpp = 2; break; case MTLPixelFormatDepth32Float_Stencil8: bpp = 4; opt = MTLBlitOptionDepthFromDepthStencil; break; case MTLPixelFormatRGBA32Float: bpp = 16; break; default: bpp = 4; }
    NSUInteger row = t.width * bpp; id<MTLBuffer> b = [cb.device newBufferWithLength:row * t.height options:MTLResourceStorageModeShared];
    id<MTLBlitCommandEncoder> be = ((id (*)(id, SEL))oBlit)(cb, @selector(blitCommandEncoder));
    [be copyFromTexture:t sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(t.width, t.height, 1) toBuffer:b destinationOffset:0 destinationBytesPerRow:row destinationBytesPerImage:row * t.height options:opt]; [be endEncoding];
    NSString *p = [gLab stringByAppendingPathComponent:[NSString stringWithFormat:@"%@_%lux%lu_f%lu.raw", name, (unsigned long)t.width, (unsigned long)t.height, (unsigned long)f]];
    [cb addCompletedHandler:^(id<MTLCommandBuffer> c) { [[NSData dataWithBytesNoCopy:b.contents length:b.length freeWhenDone:NO] writeToFile:p atomically:NO]; }];
}
static int gScFresh; static id<MTLTexture> gOwnMV, gDyn; static int gDynOn; static BOOL buildMotion(id<MTLCommandBuffer> cb, id<MTLTexture> depth, int tag);
static BOOL runScaler(id<MTLCommandBuffer> cb, id<MTLTexture> color, NSUInteger ow, NSUInteger oh) {
    id<MTLTexture> depth = gDepth, mv = gMV; if (cfg.motion && depth && gMV) mv = gMV;
    if (!depth || !mv || depth.width != color.width || mv.width != color.width || depth.height != color.height || mv.height != color.height) { if (gMissNoInput++ < 5) L(@"UPS: inputs not ready (depth %@ %lu, mv %@ %lu, colour %lu)", depth ? @"yes" : @"no", (unsigned long)depth.width, mv ? @"yes" : @"no", (unsigned long)mv.width, (unsigned long)color.width); return NO; }
    MTLPixelFormat lf = linearOf(color.pixelFormat); id<MTLTexture> in = color;
    if (lf != color.pixelFormat) { if (gInViewOf != color || !gInView) { gInView = [color newTextureViewWithPixelFormat:lf]; gInViewOf = color; } in = gInView; }
    if (!in) { if (gMissNoInput++ < 5) L(@"UPS: no linear view of format %lu usage 0x%lx", (unsigned long)color.pixelFormat, (unsigned long)color.usage); return NO; }
    // one scaler at a time (see guard.inc): a new size waits until the old scaler has finished all its frames; the plain upscale is shown meanwhile
    static NSString *cur, *want; static int wantN; static volatile int building; static long lastUp = -10, lastBuild = -1000; static NSArray *volatile made; if (gScFail || building) return NO;
    if (made) { gScaler = made[0]; gOut = made[1]; gOutView = made[2]; cur = made[3]; made = nil; gScFresh = 1; }
    if (gScRenew) { gScRenew = 0; cur = nil; } // after a stall never go on with the old one
    NSString *key = [NSString stringWithFormat:@"%lux%lu-%lux%lu-%lu-%lu-%lu-%d", (unsigned long)in.width, (unsigned long)in.height, (unsigned long)ow, (unsigned long)oh, (unsigned long)lf, (unsigned long)depth.pixelFormat, (unsigned long)mv.pixelFormat, cfg.autoexp];
    if (![key isEqual:cur]) {
        if (![key isEqual:want]) { want = key; wantN = 0; } wantN++;
        if (cur && (wantN < 15 || gFrame - lastBuild < 60)) return NO; // a size that only appears briefly does not replace the scaler
        if (!scIdle() || gFrame - lastUp < 5) return NO;
        MTLFXTemporalScalerDescriptor *td = [MTLFXTemporalScalerDescriptor new]; MTLPixelFormat of = color.pixelFormat;
        td.colorTextureFormat = lf; td.outputTextureFormat = lf; td.depthTextureFormat = depth.pixelFormat; td.motionTextureFormat = mv.pixelFormat;
        td.inputWidth = in.width; td.inputHeight = in.height; td.outputWidth = ow; td.outputHeight = oh; td.autoExposureEnabled = cfg.autoexp; td.requiresSynchronousInitialization = YES; id<MTLDevice> dev = cb.device;
        static dispatch_queue_t mq; if (!mq) mq = dispatch_queue_create("fm27.MetalFX.create", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INITIATED, 0)); scWatchStart();
        building = 1; lastBuild = gFrame; __block id old = gScaler; gScaler = nil; gOut = gOutView = nil; cur = nil; os_unfair_lock_lock(&gGl); __block NSMutableArray *oe = [NSMutableArray array]; for (int i = 0; i < gEvN; i++) { [oe addObject:gEv[i]]; gEv[i] = nil; } gEvN = 0; os_unfair_lock_unlock(&gGl);
        dispatch_async(mq, ^{ if (old) { usleep(50000); @autoreleasepool { old = nil; oe = nil; } usleep(100000); }
            double t0 = CACurrentMediaTime(); id<MTLFXTemporalScaler> sc = [td newTemporalScalerWithDevice:dev]; L(@"UPS: scaler %@ %@ in %.0f ms", key, sc ? @"ready" : @"REFUSED by MetalFX", (CACurrentMediaTime() - t0) * 1000);
            MTLTextureDescriptor *t = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:lf width:ow height:oh mipmapped:NO]; t.usage = sc.outputTextureUsage | MTLTextureUsageShaderRead | MTLTextureUsagePixelFormatView; t.storageMode = MTLStorageModePrivate;
            id<MTLTexture> o = sc ? [dev newTextureWithDescriptor:t] : nil, v = of != lf ? [o newTextureViewWithPixelFormat:of] : o; if (sc && o && v) made = @[sc, o, v, key]; else scFail(@"MetalFX gave no scaler", YES); atomic_thread_fence(memory_order_seq_cst); building = 0; });
        return NO;
    }
    wantN = 0; want = nil; BOOL fresh = gScFresh; gScFresh = 0;
    if (F.tag >= 0) gTagHit++; else { readTag(); if (F.tag >= 0) gTagLate++; else { F.tag = gLastTag % 255 + 1; gTagGuess++; } } // a guess is verified (and the sequence re-aligned) at commit
    gLastTag = F.tag; gUsedTag = F.tag; gVerB = F.tb; gVerO = F.to;
    int tag = F.tag & 255;
    BOOL own = cfg.motion && buildMotion(cb, depth, tag); if (own) mv = gOwnMV;
    gScaler.colorTexture = in; gScaler.depthTexture = depth; gScaler.motionTexture = mv; gScaler.outputTexture = gOut;
    gScaler.depthReversed = YES; gScaler.preExposure = 1.0f;
    gScaler.jitterOffsetX = gJX * gJ[tag].jx; gScaler.jitterOffsetY = gJY * gJ[tag].jy;
    gScaler.motionVectorScaleX = own ? in.width : gSX * in.width; gScaler.motionVectorScaleY = own ? in.height : gSY * in.height;
    BOOL reset = fresh || gJ[tag].reset || gFrame - lastUp > 2; gScaler.reset = reset; lastUp = gFrame;
    [gScaler encodeToCommandBuffer:cb]; scTrack(cb); gUpscaled++;
    if (gSeq > 0) { int i = gSeqTotal - gSeq; NSString *b = [NSString stringWithFormat:@"seq%02d", i];
        dumpTex(cb, in, [b stringByAppendingString:@"_color"]); dumpTex(cb, depth, [b stringByAppendingString:@"_depth"]); dumpTex(cb, mv, [b stringByAppendingString:@"_mv"]); if (own && gMV && gMV != mv) dumpTex(cb, gMV, [b stringByAppendingString:@"_umv"]); if (own && gDynOn && gDyn) dumpTex(cb, gDyn, [b stringByAppendingString:@"_dyn"]); dumpTex(cb, gOut, [b stringByAppendingString:@"_out"]);
        L(@"seq %d tag %d jitter %.4f %.4f reset %d", i, tag, gJ[tag].jx, gJ[tag].jy, reset); gSeq--; }
    return YES;
}

// ================================================================ command buffer hooks
static IMP oEnd; static pthread_t gRT;
static NSMutableDictionary *gGeo; static NSMutableArray *gInd; static NSString *gProfL; static int gProf, gProfN; static id<MTLCounterSampleBuffer> gCS; static NSUInteger gCSi; static NSMutableArray *gCSk; static NSMutableDictionary *gPT; static NSMutableArray *gPO;
static void profPass(id<MTLCommandBuffer> cb, MTLRenderPassDescriptor *d) {
    if (gProf <= 0) return; if (!gCS) { MTLCounterSampleBufferDescriptor *cd = [MTLCounterSampleBufferDescriptor new]; for (id<MTLCounterSet> x in cb.device.counterSets) if ([x.name isEqual:MTLCommonCounterSetTimestamp]) cd.counterSet = x; cd.sampleCount = 4096; cd.storageMode = MTLStorageModeShared; gCS = [cb.device newCounterSampleBufferWithDescriptor:cd error:nil]; gCSi = 0; gCSk = [NSMutableArray array]; }
    if (!gCS || gCSi + 4 > 4096) return; id<MTLTexture> c0 = d.colorAttachments[0].texture, z = d.depthAttachment.texture; if (gProfL && (c0 ?: z).width < 800) return; MTLRenderPassSampleBufferAttachmentDescriptor *a = d.sampleBufferAttachments[0]; if (a.sampleBuffer) return;
    a.sampleBuffer = gCS; a.startOfVertexSampleIndex = gCSi; a.endOfVertexSampleIndex = gCSi + 1; a.startOfFragmentSampleIndex = gCSi + 2; a.endOfFragmentSampleIndex = gCSi + 3; gCSi += 4;
    int nc = 0; for (int i = 0; i < 8; i++) nc += d.colorAttachments[i].texture != nil;
    [gCSk addObject:[NSString stringWithFormat:@"c%lu %lux%lu x%d%@", (unsigned long)c0.pixelFormat, (unsigned long)(c0 ?: z).width, (unsigned long)(c0 ?: z).height, nc, z ? @" +depth" : @""]];
}
// Robust per-stage numbers: the 20th percentile over frames, because other apps on the GPU can only add time.
enum { qFrame, qVA, qVN, qVM, qVF, qVT, qFA, qFN, qFF, qFP, qFU, qGap, qN };
static int cmpd(const void *a, const void *b) { double x = *(double *)a - *(double *)b; return x < 0 ? -1 : x > 0; }
static void profQuick(id<MTLCounterSampleBuffer> cs, NSArray *k, NSUInteger n, NSString *lab) {
    const MTLCounterResultTimestamp *t = [cs resolveCounterRange:NSMakeRange(0, n)].bytes; if (!t) return; static double q[qN][512]; int fr = 0; NSUInteger i = 0; uint64_t prev = 0, fs = 0; int idx = 0; memset(q, 0, sizeof q);
    for (NSString *x in k) { if ([x isEqual:@"|"]) { fr++; idx = 0; if (fr >= 511) break; continue; } if (i + 4 > n) break; uint64_t v0 = t[i].timestamp, v1 = t[i+1].timestamp, f0 = t[i+2].timestamp, f1 = t[i+3].timestamp; i += 4; uint64_t bad = -1; if (f1 == bad || f0 == bad) { f0 = v0; f1 = v1; }
        double v = v1 != bad && v1 > v0 ? (v1 - v0) / 1e6 : 0; uint64_t beg = v0 && v0 != bad ? MIN(v0, f0) : f0; if (prev && beg > prev) q[qGap][fr] += (beg - prev) / 1e6; if (idx++ == 0) { if (fs && fr) q[qFrame][fr - 1] = (beg - fs) / 1e6; fs = beg; } uint64_t s0 = MAX(f0, prev); double f = f1 > s0 ? (f1 - s0) / 1e6 : 0; prev = MAX(prev, f1);
        int kv = qVT, kf = qFP; if ([x hasPrefix:@"c0 "]) { kv = qVA; kf = qFA; } else if ([x hasPrefix:@"c72 "]) { kv = qVN; kf = qFN; } else if ([x hasPrefix:@"c65 "]) { kv = qVM; kf = qFN; } else if ([x hasPrefix:@"c115 "] && [x containsString:@"x2"]) { kv = qVF; kf = qFF; } else if ([x hasPrefix:@"c80 "] || [x hasPrefix:@"c81 "]) kf = qFU; q[kv][fr] += v; q[kf][fr] += f; }
    int m = fr - 1; if (m < 3) return; double o[qN]; for (int c = 0; c < qN; c++) { qsort(q[c], m, 8, cmpd); o[c] = q[c][m / 5]; }
    L(@"Q %-24s frame %5.1f | vtx %5.2f = atlas %.2f norm %.2f mv %.2f fwd %.2f | frag atlas %.2f norm %.2f fwd %5.2f post %.2f ui %.2f | gap %.2f (%d fr)", lab.UTF8String, o[qFrame], o[qVA] + o[qVN] + o[qVM] + o[qVF], o[qVA], o[qVN], o[qVM], o[qVF], o[qFA], o[qFN], o[qFF], o[qFP], o[qFU], o[qGap], m);
}
static void profFrame(void) { // called at each new frame
    static int seen; if (gProf <= 0) return; if (--gProf > 0) { [gCSk addObject:@"|"]; return; }
    id<MTLCounterSampleBuffer> cs = gCS; NSArray *k = gCSk; NSUInteger n = gCSi; int frames = gProfN; gCS = nil; gCSk = nil; if (!n) return;
    if (gProfL) { NSString *lab = gProfL; gProfL = nil; dispatch_after(dispatch_time(0, 300 * NSEC_PER_MSEC), dispatch_get_global_queue(0, 0), ^{ profQuick(cs, k, n, lab); }); return; }
    dispatch_after(dispatch_time(0, 300 * NSEC_PER_MSEC), dispatch_get_global_queue(0, 0), ^{ NSData *dt = [cs resolveCounterRange:NSMakeRange(0, n)]; const MTLCounterResultTimestamp *t = dt.bytes; NSMutableDictionary *sum = [NSMutableDictionary dictionary]; NSMutableArray *order = [NSMutableArray array]; NSUInteger i = 0; int idx = 0; double tot = 0; uint64_t prev = 0, fs = 0; double span = 0; int ns = 0; double *gaps = calloc(4096, 8);
        for (NSString *x in k) { if ([x isEqual:@"|"]) { idx = 0; continue; } NSString *key = [NSString stringWithFormat:@"%02d %@", idx++, x]; if ([x hasPrefix:@"compute"]) { i += 4; idx--; continue; } uint64_t v0 = t[i].timestamp, v1 = t[i+1].timestamp, f0 = t[i+2].timestamp, f1 = t[i+3].timestamp; i += 4; if (f1 == (uint64_t)-1 || f0 == (uint64_t)-1) { f0 = v0; f1 = v1; } double v = v1 > v0 ? (v1 - v0) / 1e6 : 0; uint64_t beg = v0 && v0 != (uint64_t)-1 ? MIN(v0, f0) : f0; double gap = prev && beg > prev ? (beg - prev) / 1e6 : 0; if (gap < 200) gaps[idx - 1] += gap; if (idx == 1) { if (fs) { double per = (beg - fs) / 1e6; if (per < 400) { span += per; ns++; } } fs = beg; } uint64_t s0 = MAX(f0, prev); double f = f1 > s0 ? (f1 - s0) / 1e6 : 0; prev = MAX(prev, f1); if (v > 1000 || f > 1000) continue;
            NSMutableArray *a = sum[key]; if (!a) { sum[key] = a = [@[@0, @0, @0] mutableCopy]; [order addObject:key]; } a[0] = @([a[0] doubleValue] + v); a[1] = @([a[1] doubleValue] + f); a[2] = @([a[2] intValue] + 1); tot += f; }
        { NSMutableString *al = [NSMutableString string]; NSUInteger j = 0; int fr = 0; uint64_t z = t[0].timestamp; for (NSString *x in k) { if ([x isEqual:@"|"]) { fr++; continue; } uint64_t *q = (uint64_t *)&t[j]; [al appendFormat:@"%d\t%lld\t%lld\t%lld\t%lld\t%@\n", fr, (long long)(q[0]-z), (long long)(q[1]-z), (long long)(q[2]-z), (long long)(q[3]-z), x]; j += 4; } [al writeToFile:[gLab stringByAppendingPathComponent:@"all.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil]; }
        { NSMutableString *tl = [NSMutableString string]; NSUInteger j = 0; int fr = 0; uint64_t z = t[0].timestamp; for (NSString *x in k) { if ([x isEqual:@"|"]) { fr++; continue; } if (fr >= 3 && fr < 6) { uint64_t *q = (uint64_t *)&t[j]; if ([x hasPrefix:@"compute"]) { if (q[1] - q[0] > 100000) [tl appendFormat:@"%d %7.2f..%7.2f = %5.2f  %@\n", fr, (q[0]-z)/1e6, (q[1]-z)/1e6, (q[1]-q[0])/1e6, [x substringToIndex:MIN(110, x.length)]]; } else if (q[1] - q[0] > 300000 || q[3] - q[2] > 300000) [tl appendFormat:@"%d %-34s vtx %7.2f..%7.2f  frag %7.2f..%7.2f\n", fr, x.UTF8String, (q[0]-z)/1e6, (q[1]-z)/1e6, (q[2]-z)/1e6, (q[3]-z)/1e6]; } j += 4; } [tl writeToFile:[gLab stringByAppendingPathComponent:@"timeline.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil]; }
        NSMutableString *o = [NSMutableString stringWithFormat:@"prof: %d frames, exclusive fragment total %.2f ms/f, start-to-start %.2f ms\n", frames, tot / frames, ns ? span / ns : 0]; int gi = 0; for (NSString *x in order) { NSArray *a = sum[x]; double f = [a[1] doubleValue] / frames, v = [a[0] doubleValue] / frames; double g = gaps[gi++] / frames; if (f > 0.15 || v > 0.3 || g > 0.15) [o appendFormat:@"   %-42s vtx %6.2f  frag %6.2f ms  idle/compute before %6.2f\n", x.UTF8String, v, f, g]; } free(gaps); L(@"%@", o); });
}
static NSString *texDesc(id<MTLTexture> t, MTLLoadAction la) { return t ? [NSString stringWithFormat:@"%p f%lu %lux%lu u%lx s%lu%@", t, (unsigned long)t.pixelFormat, (unsigned long)t.width, (unsigned long)t.height, (unsigned long)t.usage, (unsigned long)t.storageMode, la == MTLLoadActionLoad ? @" load" : la == MTLLoadActionClear ? @" clear" : @""] : @"-"; }
static void hookEncoder(Class c);
static IMP oSetVB, oSetVBO, oSetVBs, oSetVT, oSetVTs; static __unsafe_unretained id gTee;
#define TEE (gTee && self == E.enc)
static void hSetVB(id self, SEL _cmd, id b, NSUInteger o, NSUInteger i) { if (i < 12 && self == E.enc) { E.vb[i] = b; E.vo[i] = o; } if (TEE) ((void (*)(id, SEL, id, NSUInteger, NSUInteger))oSetVB)(gTee, _cmd, b, o, i); ((void (*)(id, SEL, id, NSUInteger, NSUInteger))oSetVB)(self, _cmd, b, o, i); }
static void hSetVBO(id self, SEL _cmd, NSUInteger o, NSUInteger i) { if (i < 12 && self == E.enc) E.vo[i] = o; if (TEE) ((void (*)(id, SEL, NSUInteger, NSUInteger))oSetVBO)(gTee, _cmd, o, i); ((void (*)(id, SEL, NSUInteger, NSUInteger))oSetVBO)(self, _cmd, o, i); }
static void hSetVBs(id self, SEL _cmd, const id __unsafe_unretained *b, const NSUInteger *o, NSRange r) { if (self == E.enc) for (NSUInteger k = 0; k < r.length && r.location + k < 12; k++) { E.vb[r.location + k] = b[k]; E.vo[r.location + k] = o[k]; } if (TEE) ((void (*)(id, SEL, const id __unsafe_unretained *, const NSUInteger *, NSRange))oSetVBs)(gTee, _cmd, b, o, r); ((void (*)(id, SEL, const id __unsafe_unretained *, const NSUInteger *, NSRange))oSetVBs)(self, _cmd, b, o, r); }
static void hSetVT(id self, SEL _cmd, id t, NSUInteger i) { if (i < 4 && self == E.enc) E.vt[i] = t; if (TEE) ((void (*)(id, SEL, id, NSUInteger))oSetVT)(gTee, _cmd, t, i); ((void (*)(id, SEL, id, NSUInteger))oSetVT)(self, _cmd, t, i); }
static void hSetVTs(id self, SEL _cmd, const id __unsafe_unretained *t, NSRange r) { if (self == E.enc) for (NSUInteger k = 0; k < r.length && r.location + k < 4; k++) E.vt[r.location + k] = t[k]; if (TEE) ((void (*)(id, SEL, const id __unsafe_unretained *, NSRange))oSetVTs)(gTee, _cmd, t, r); ((void (*)(id, SEL, const id __unsafe_unretained *, NSRange))oSetVTs)(self, _cmd, t, r); }
static SEL gDS[12]; static IMP gDI[12]; static int gDN; static IMP oSetPSO, oSetFT, oSetFTs, oSetFB, oSetFBO, oSetFBs, oSetFBy;
#include "motion.inc"
#include "shadow.inc"
#include "crowd.inc"
#include "pitch.inc"
static int gDumpF; static id<MTLTexture> gDumpT[4];
static BOOL isWindow(id<MTLTexture> t); static int gDrawSeen;
// Everything below keeps the state of ONE pass, the one the game is encoding. Others draw into the same window from threads of their own, in the middle of the
// game's pass: Apple's performance HUD, MetalFX, overlays. Taking such a pass for the game's left the real one without its pipeline, and the game crashed.
// Unity names its render thread. Only if it never shows up (rendering without a thread of its own) the size of the target has to do.
static BOOL gameDraws(NSUInteger width) {
    static __thread signed char mine; static volatile BOOL named;
    if (!mine) { char n[64] = ""; pthread_getname_np(pthread_self(), n, sizeof n); mine = strcmp(n, "UnityGfxDeviceWorker") ? -1 : 1; }
    if (mine > 0) { named = YES; gRT = pthread_self(); return YES; }
    if (!named) return !gRT || pthread_equal(pthread_self(), gRT) || width >= 800;
    static volatile BOOL told; if (width >= 800 && !told) { told = YES; L(@"something else draws in the game's window too (performance HUD or overlay): left alone"); } return NO;
}
static id hRender(id self, SEL _cmd, MTLRenderPassDescriptor *d) {
    if (!gameDraws((d.colorAttachments[0].texture ?: d.depthAttachment.texture).width)) return ((id (*)(id, SEL, id))oRender)(self, _cmd, d);
    flush(self);
    if (gDumpT[0]) { for (int i = 0; i < 4; i++) if (gDumpT[i]) { dumpTex(self, gDumpT[i], [NSString stringWithFormat:@"pass%d_%d", gDumpF, i]); gDumpT[i] = nil; } gDumpF = 0; L(@"pass dumped"); }
    if (gDumpF && d.colorAttachments[0].texture.pixelFormat == gDumpF && d.colorAttachments[0].texture.width >= 800) for (int i = 0; i < 4; i++) gDumpT[i] = d.colorAttachments[i].texture;
    id<MTLTexture> c0 = d.colorAttachments[0].texture, dt = d.depthAttachment.texture; int final = 0;
    if (F.taa && !F.done && cfg.upscale && c0 && gLastColor && (c0.width > F.rw || c0.height > F.rh) && c0.width >= F.rw && c0.pixelFormat != MTLPixelFormatRG16Float) {
        F.done = 1; typeof(&gView[0]) vw = VIEW(); if (!vw) { if (gViewN == 4) gViewN = 0; vw = &gView[gViewN++]; vw->rw = F.rw; vw->rh = F.rh; vw->f = F.out.pixelFormat; } vw->ow = c0.width; vw->oh = c0.height; vw->early = gLastColor == F.out; if (runScaler(self, gLastColor, c0.width, c0.height)) final = 1;
    } else if (F.taa && !F.done && cfg.upscale && c0 && c0 != F.hist && c0 != F.out && VIEW() && VIEW()->early) {
        F.done = 1; if (runScaler(self, F.out, VIEW()->ow, VIEW()->oh)) F.sub = F.out;
    }
    if (c0 && c0.pixelFormat == MTLPixelFormatBGRA8Unorm_sRGB && !c0.framebufferOnly && c0.width >= 1280 && c0.width == gFrameW) gFrameTex = c0;
    if (F.sub && c0 == F.sub) F.sub = nil; // the pool reuses that texture as a target from here on
    int kind = 0, atl = isAtlasPass(d); d = motionPass(self, d, &kind); if (atl) scBegin(self, d); if ((c0 ?: dt).width >= 800) gRT = pthread_self();
    if (c0 && isWindow(c0)) gDrawSeen = 1;
    if (gProf > 0) profPass(self, d);
    id e = ((id (*)(id, SEL, id))oRender)(self, _cmd, d); if (!e) return e;
    hookEncoder([e class]);
    memset(&E, 0, sizeof E); E.enc = e; E.c0 = c0; E.dt = c0 ? dt : nil; eDraws = 0; E.isFinal = final; E.kind = kind; E.isDB = kind == 3; E.atl = atl;
    if (c0) {
        if (c0.pixelFormat == MTLPixelFormatRG16Float && c0.width >= 480) gMV = c0; if (kind == 1) E.c0 = gDyn;
        if (c0.pixelFormat == MTLPixelFormatR32Float && c0.width >= 480) gR32 = c0;
        if (F.taa && c0.width == F.rw && c0.height == F.rh && c0 != F.hist && c0 != F.out && c0.pixelFormat == F.out.pixelFormat) { if (!F.done) gLastColor = c0; else if (F.sub) { if (VIEW()) VIEW()->early = 0; static int n; if (n++ < 3) L(@"UPS: a render-resolution pass follows TAA, upscaling later in the frame"); } }
    }
    if (gHsm) [(id<MTLRenderCommandEncoder>)e setFragmentTexture:(cfg.hsm && gMM && gMMFrame == gFrame) ? gMM : gIdent atIndex:64];
    if (gHsm && cfg.hsm && isAtlasPass(d)) objc_setAssociatedObject(self, kPend, dt, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (gTrace == 2) { [gTr appendFormat:@"R c0[%@]", texDesc(c0, d.colorAttachments[0].loadAction)]; for (int i = 1; i < 4; i++) if (d.colorAttachments[i].texture) [gTr appendFormat:@" c%d[%@]", i, texDesc(d.colorAttachments[i].texture, d.colorAttachments[i].loadAction)]; [gTr appendFormat:@" d[%@]%s\n", texDesc(dt, d.depthAttachment.loadAction), final ? " <== FINAL" : ""]; }
    return e;
}
#define TR(k) if (gTrace == 2) [gTr appendString:@k "\n"]
// lab: time compute encoders too while profiling (same sample buffer; vertex pair = compute span)
static id profCompute(id cb, MTLComputePassDescriptor *d, MTLDispatchType t) { if (gProf <= 0 || !pthread_equal(pthread_self(), gRT) || gProfL || !gCS || gCSi + 4 > 4096) return nil; d = d ? [d copy] : [MTLComputePassDescriptor computePassDescriptor]; if (t >= 0) d.dispatchType = t; if (d.sampleBufferAttachments[0].sampleBuffer) return nil; d.sampleBufferAttachments[0].sampleBuffer = gCS; d.sampleBufferAttachments[0].startOfEncoderSampleIndex = gCSi; d.sampleBufferAttachments[0].endOfEncoderSampleIndex = gCSi + 1; gCSi += 4; NSMutableString *k = [NSMutableString stringWithString:@"compute"]; [gCSk addObject:k]; id e = ((id (*)(id, SEL, id))oComputeDesc)(cb, @selector(computeCommandEncoderWithDescriptor:), d); static IMP oCPS; static NSMutableString *cur; cur = k; static dispatch_once_t once; dispatch_once(&once, ^{ oCPS = class_getMethodImplementation([e class], @selector(setComputePipelineState:)); Method m = class_getInstanceMethod([e class], @selector(setComputePipelineState:)); method_setImplementation(m, imp_implementationWithBlock(^(id en, id ps) { if (gProf > 0 && pthread_equal(pthread_self(), gRT) && cur.length < 90) [cur appendFormat:@" %@", [ps label] ?: @"?"]; ((void (*)(id, SEL, id))oCPS)(en, @selector(setComputePipelineState:), ps); })); }); return e; }
static id hCompute(id s, SEL c) { flush(s); TR("C"); id e = profCompute(s, nil, -1); if (e) return e; return ((id (*)(id, SEL))oCompute)(s, c); }
static id hComputeDT(id s, SEL c, MTLDispatchType t) { flush(s); TR("C"); id e = profCompute(s, nil, t); if (e) return e; return ((id (*)(id, SEL, MTLDispatchType))oComputeDT)(s, c, t); }
static id hComputeDesc(id s, SEL c, id d) { flush(s); TR("C"); id e = profCompute(s, d, -1); if (e) return e; return ((id (*)(id, SEL, id))oComputeDesc)(s, c, d); }
static id hBlit(id s, SEL c) { flush(s); TR("B"); return ((id (*)(id, SEL))oBlit)(s, c); }
static id hBlitDesc(id s, SEL c, id d) { flush(s); TR("B"); return ((id (*)(id, SEL, id))oBlitDesc)(s, c, d); }
static double gGpu; static long gGpuN;
static void verifyTag(void) { id<MTLBuffer> b = gVerB; if (!b) return; int t = tagDec(*(float *)((char *)b.contents + gVerO + gTaaTagOff)); gVerB = nil; if (t < 0) return; if (t == gUsedTag) gTagOK++; else { gTagBad++; gLastTag = t; } }
static NSMutableArray *gCbs; static int gCbN; // lab: when each command buffer was committed and when the GPU ran it
static void cbLog(NSString *x) { @synchronized (NSNull.null) { [gCbs addObject:x]; } }
// The game asks for the next drawable on another thread, in the middle of the frame being encoded. A frame therefore ends here: when the render thread
// commits the command buffer that drew the back buffer (a texture as large as the window; that other thread copies it to the screen). All per-frame state belongs to the render thread and is only touched there.
static volatile NSUInteger gFrameH; static int gDrawSeen, gNoDraw; static long gNoEnd; static void profFrame(void);
static BOOL isWindow(id<MTLTexture> t) { return gFrameW && t.width == gFrameW && t.height == gFrameH && (t.pixelFormat == MTLPixelFormatBGRA8Unorm_sRGB || t.pixelFormat == MTLPixelFormatBGRA8Unorm); }
static void frameEnd(id<MTLCommandBuffer> cbq) {
    profFrame(); gFrame++; gPreSeen = 0; gDynOn = 0; gDynZ = nil; gTQ = nil; gFrameTex = nil; memset(&F, 0, sizeof F); gLastColor = nil; for (int i = 0; i < gDTn; i++) gDT[i].d = nil; gDTn = 0; crowdFrame(); pitchFrame();
    if (gTrace == 2 && gGeo) { NSArray *in = gInd; gInd = nil; NSMutableDictionary *geo = gGeo; gGeo = nil; id<MTLDevice> dv = cbq.device; static id<MTLCommandQueue> lq; if (!lq) lq = [dv newCommandQueue]; id<MTLBuffer> rb = [dv newBufferWithLength:MAX(20, in.count * 20) options:0]; id<MTLCommandBuffer> cb = [lq commandBuffer]; id<MTLBlitCommandEncoder> bl = [cb blitCommandEncoder]; for (NSUInteger i = 0; i < in.count; i++) { id<MTLBuffer> ib = in[i][1]; NSUInteger o = [in[i][2] unsignedLongValue]; if (ib.length >= o + 16) [bl copyFromBuffer:ib sourceOffset:o toBuffer:rb destinationOffset:i * 20 size:MIN(20, ib.length - o)]; } [bl endEncoding];
        [cb addCompletedHandler:^(id<MTLCommandBuffer> x) { const uint32_t *q = rb.contents; NSMutableString *ia = [NSMutableString string]; for (NSUInteger i = 0; i < in.count; i++) if ([in[i][0] containsString:@"People"]) [ia appendFormat:@" %ux%u", q[i * 5] / 3, q[i * 5 + 1]]; if (ia.length) L(@"crowd draws (tris x people):%@", ia); for (NSUInteger i = 0; i < in.count; i++) { NSMutableArray *a = geo[in[i][0]]; a[1] = @([a[1] longLongValue] + (long long)q[i * 5] * q[i * 5 + 1] / 3); a[2] = @([a[2] longLongValue] + q[i * 5 + 1] - 1); }
        NSMutableString *o = [NSMutableString string]; for (NSString *k in [geo keysSortedByValueUsingComparator:^(NSArray *p, NSArray *q) { return [q[1] compare:p[1]]; }]) { NSArray *a = geo[k]; [o appendFormat:@"%9lld tris %4d draws %6lld inst  %@\n", [a[1] longLongValue], [a[0] intValue], [a[2] longLongValue], k]; } [o writeToFile:[gLab stringByAppendingPathComponent:@"geo.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil]; }]; [cb commit]; }
    if (gTrace == 2) { [gTr writeToFile:[gLab stringByAppendingFormat:@"/trace%d.txt", gTrN++ % 6] atomically:YES encoding:NSUTF8StringEncoding error:nil]; gTrace = 0; L(@"trace%d written", (gTrN - 1) % 6); }
    if (gTrace == 1) { gTr = [NSMutableString string]; gTrace = 2; }
}
static void hCommit(id s, SEL c) { if (gCbN > 0) { double t = CACurrentMediaTime(); long f = gFrame; int rt = pthread_equal(pthread_self(), gRT); NSString *lb = [s label] ?: @""; [(id<MTLCommandBuffer>)s addCompletedHandler:^(id<MTLCommandBuffer> b) { cbLog([NSString stringWithFormat:@"%.6f commit f%ld %s kstart %+.2f kend %+.2f gpu %+.2f..%+.2f %@", t, f, rt ? "render" : "other ", (b.kernelStartTime - t) * 1e3, (b.kernelEndTime - t) * 1e3, (b.GPUStartTime - t) * 1e3, (b.GPUEndTime - t) * 1e3, lb]); }]; }
    BOOL mine = pthread_equal(pthread_self(), gRT); /* MetalFX commits its own work from its own thread */ flush(s); if (mine) verifyTag(); if (mine && gShot && gFrameTex) { NSString *n = gShot; gShot = nil; dumpTex(s, gFrameTex, n); L(@"shot %@", n); } if (gLab) [(id<MTLCommandBuffer>)s addCompletedHandler:^(id<MTLCommandBuffer> b) { double g = b.GPUEndTime - b.GPUStartTime; if (g > 0 && g < 1) { @synchronized (gLab) { gGpu += g; } } }]; if (mine) scCommitted(s); ((void (*)(id, SEL))oCommit)(s, c); if (mine && (gDrawSeen || ++gNoDraw > 3)) { if (!gDrawSeen) gNoEnd++; gDrawSeen = gNoDraw = 0; frameEnd(s); } }
static double gFt[4096]; static int gFtN;
static double gNextWait, gCommitGap; static id hNext(id s, SEL c) {
    { CGSize z = ((CAMetalLayer *)s).drawableSize; gFrameW = z.width; gFrameH = z.height; }
    double nw = CACurrentMediaTime(); id r = ((id (*)(id, SEL))oNext)(s, c); static double last; double now = CACurrentMediaTime(); if (gCbN > 0) { cbLog([NSString stringWithFormat:@"%.6f nextDrawable f%ld waited %.2f %s", nw, gFrame, (now - nw) * 1e3, pthread_equal(pthread_self(), gRT) ? "render" : "other thread"]); if (--gCbN == 0) dispatch_after(dispatch_time(0, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ @synchronized (NSNull.null) { [[[gCbs sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@"\n"] writeToFile:[gLab stringByAppendingPathComponent:@"cbs.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil]; gCbs = nil; } }); } gNextWait += now - nw; if (gFtN < 4096 && last) gFt[gFtN++] = now - last; last = now; return r;
}

// ================================================================ render encoder hooks (TAA pass detection, input replacement at the final pass)
static void taaInputs(void) { for (int i = 0; i < 4; i++) { id<MTLTexture> t = E.ft[i]; if (!t) continue; if (t.pixelFormat == MTLPixelFormatRG16Float) gMV = t; else if (i == 2) F.hist = t; } } // 0 colour, 1 motion, 2 history
static void readTag(void) { if (F.tag >= 0 || !F.tb || gTaaTagOff < 0 || F.to + gTaaTagOff + 4 > F.tb.length) return; float v = *(float *)((char *)F.tb.contents + F.to + gTaaTagOff); F.tag = tagDec(v); }
static void hSetPSO(id self, SEL _cmd, id pso) {
    if (gTrace == 2) objc_setAssociatedObject(self, "psoL", [pso label] ?: @"-", OBJC_ASSOCIATION_COPY);
    if (self == E.enc && E.kind == 2) return;
    if (self == E.enc && E.kind == 1) { FM27DynP *p = dynFor(pso); E.dynp = p && p->state == 1 ? p : nil; if (E.dynp) ((void (*)(id, SEL, id))oSetPSO)(self, _cmd, p->pso); return; }
    if (TEE) ((void (*)(id, SEL, id))oSetPSO)(gTee, _cmd, pso);
    if (self == E.enc && E.atl) { E.pso = pso; E.cast = castOf(pso); }
    if (self == E.enc) { E.crowdP = pso; E.crowd = cfg.crowd && mayBeCrowd(pso) ? crowdFor(pso) : nil; E.pitch = cfg.pitch && mayBePitch(pso); }
    ((void (*)(id, SEL, id))oSetPSO)(self, _cmd, pso);
    if (self == E.enc && !F.taa && objc_getAssociatedObject(pso, kTag) && E.c0) { E.isTaa = 1; F.taa = 1; F.tag = -1; F.rw = E.c0.width; F.rh = E.c0.height; gLastColor = F.out = E.c0; taaInputs(); gDepth = sceneDepth(E.c0.pixelFormat, F.rw, F.rh); if (gTrace == 2) [gTr appendString:@"  (TAA pipeline)\n"]; }
}
static id<MTLTexture> swapTex(id self, id<MTLTexture> t) { if (!t || self != E.enc) return t; if (E.isFinal && t == gLastColor) { E.isFinal = 2; return gOutView; } if (F.sub && t == F.sub && E.c0 != F.hist && !E.isTaa) return gOutView; return t; }
static void hSetFT(id self, SEL _cmd, id<MTLTexture> t, NSUInteger i) {
    if (gPreSeen) preReader(t);
    if (self == E.enc && i < 4) { E.ft[i] = t; if (E.isTaa) taaInputs(); }
    if (gTrace == 2 && self == E.enc && t && i < 8) [gTr appendFormat:@"   ft%lu %p f%lu %lux%lu\n", (unsigned long)i, t, (unsigned long)t.pixelFormat, (unsigned long)t.width, (unsigned long)t.height];
    if (TEE) ((void (*)(id, SEL, id, NSUInteger))oSetFT)(gTee, _cmd, t, i);
    ((void (*)(id, SEL, id, NSUInteger))oSetFT)(self, _cmd, swapTex(self, t), i);
}
static void hSetFTs(id self, SEL _cmd, const id<MTLTexture> __unsafe_unretained *ts, NSRange r) {
    if (gPreSeen) for (NSUInteger i = 0; i < r.length; i++) preReader(ts[i]);
    if (gTrace == 2 && self == E.enc && E.isFinal) for (NSUInteger i = 0; i < r.length; i++) if (ts[i]) [gTr appendFormat:@"   final fts%lu %p f%lu %lux%lu\n", (unsigned long)(r.location + i), ts[i], (unsigned long)ts[i].pixelFormat, (unsigned long)ts[i].width, (unsigned long)ts[i].height];
    if (self == E.enc && (E.isFinal || F.sub) && r.length <= 32) { __unsafe_unretained id<MTLTexture> v[32]; for (NSUInteger i = 0; i < r.length; i++) v[i] = swapTex(self, ts[i]); ((void (*)(id, SEL, const id __unsafe_unretained *, NSRange))oSetFTs)(self, _cmd, (const id __unsafe_unretained *)v, r); return; }
    if (self == E.enc && r.location < 4) { for (NSUInteger i = 0; i < r.length && r.location + i < 4; i++) E.ft[r.location + i] = ts[i]; if (E.isTaa) taaInputs(); }
    if (gTrace == 2 && self == E.enc) for (NSUInteger i = 0; i < r.length; i++) if (ts[i]) [gTr appendFormat:@"   fts%lu %p f%lu %lux%lu\n", (unsigned long)(r.location + i), ts[i], (unsigned long)ts[i].pixelFormat, (unsigned long)ts[i].width, (unsigned long)ts[i].height];
    if (TEE) ((void (*)(id, SEL, const id __unsafe_unretained *, NSRange))oSetFTs)(gTee, _cmd, (const id __unsafe_unretained *)ts, r);
    ((void (*)(id, SEL, const id __unsafe_unretained *, NSRange))oSetFTs)(self, _cmd, (const id __unsafe_unretained *)ts, r);
}
static void hSetFB(id self, SEL _cmd, id b, NSUInteger o, NSUInteger i) { if (self == E.enc && i < 16) { E.fb[i] = b; E.fo[i] = o; } if (TEE) ((void (*)(id, SEL, id, NSUInteger, NSUInteger))oSetFB)(gTee, _cmd, b, o, i); ((void (*)(id, SEL, id, NSUInteger, NSUInteger))oSetFB)(self, _cmd, b, o, i); }
static void hSetFBO(id self, SEL _cmd, NSUInteger o, NSUInteger i) { if (self == E.enc && i < 16) E.fo[i] = o; if (TEE) ((void (*)(id, SEL, NSUInteger, NSUInteger))oSetFBO)(gTee, _cmd, o, i); ((void (*)(id, SEL, NSUInteger, NSUInteger))oSetFBO)(self, _cmd, o, i); }
static void hSetFBs(id self, SEL _cmd, const id<MTLBuffer> __unsafe_unretained *b, const NSUInteger *o, NSRange r) { if (self == E.enc) for (NSUInteger i = 0; i < r.length; i++) if (r.location + i < 16) { E.fb[r.location + i] = b[i]; E.fo[r.location + i] = o[i]; } if (TEE) ((void (*)(id, SEL, const id __unsafe_unretained *, const NSUInteger *, NSRange))oSetFBs)(gTee, _cmd, (const id __unsafe_unretained *)b, o, r); ((void (*)(id, SEL, const id __unsafe_unretained *, const NSUInteger *, NSRange))oSetFBs)(self, _cmd, (const id __unsafe_unretained *)b, o, r); }
static void hSetFBy(id self, SEL _cmd, const void *p, NSUInteger n, NSUInteger i) { if (self == E.enc && E.isTaa && F.tag < 0 && gTaaTagOff >= 0 && n >= (NSUInteger)gTaaTagOff + 4) { float v = *(float *)((char *)p + gTaaTagOff); F.tag = tagDec(v); } if (self == E.enc && i < 16) E.fb[i] = nil; if (TEE) ((void (*)(id, SEL, const void *, NSUInteger, NSUInteger))oSetFBy)(gTee, _cmd, p, n, i); ((void (*)(id, SEL, const void *, NSUInteger, NSUInteger))oSetFBy)(self, _cmd, p, n, i); }
// lab: triangles per pass and pipeline
static void geoDraw(id self, SEL sel, uintptr_t b, uintptr_t c, uintptr_t d, uintptr_t e, uintptr_t f) {
    const char *n = sel_getName(sel); uintptr_t cnt = 0, inst = 1; int ind = strstr(n, "indirectBuffer") != NULL; if (!ind) { if (!strncmp(n, "drawIndexed", 11)) { cnt = b; if (strstr(n, "instanceCount")) inst = f; } else { cnt = c; if (strstr(n, "instanceCount")) inst = d; } }
    if (!gGeo) gGeo = [NSMutableDictionary dictionary]; NSString *k = [NSString stringWithFormat:@"%lu:%lux%lu|%@|%s", (unsigned long)(E.c0 ?: E.dt).pixelFormat, (unsigned long)(E.c0 ?: E.dt).width, (unsigned long)(E.c0 ?: E.dt).height, objc_getAssociatedObject(self, "psoL") ?: @"?", ind ? "indirect" : "direct"];
    if (ind) { if (!gInd) gInd = [NSMutableArray array]; int ix = !strncmp(n, "drawIndexed", 11); [gInd addObject:@[k, (__bridge id)(void *)(ix ? e : b), @(ix ? f : c)]]; }
    NSMutableArray *a = gGeo[k]; if (!a) gGeo[k] = a = [@[@0, @0, @0] mutableCopy]; a[0] = @([a[0] intValue] + 1); a[1] = @([a[1] longLongValue] + (long long)(cnt * inst / 3)); a[2] = @([a[2] longLongValue] + (long long)inst); }
static int gDraws;
typedef void (*DrawFn)(id, SEL, uintptr_t, uintptr_t, uintptr_t, uintptr_t, uintptr_t, uintptr_t, uintptr_t, uintptr_t);
static void hDraw(id self, SEL _cmd, uintptr_t a, uintptr_t b, uintptr_t c, uintptr_t d, uintptr_t e, uintptr_t f, uintptr_t g, uintptr_t h) {
    if (E.isTaa && !E.tagRead && self == E.enc) { // which frame's jitter: the tag travels in _TaaVarianceClampScale
        E.tagRead = 1; F.tb = E.fb[1]; F.to = E.fo[1]; if (F.tb.storageMode == MTLStorageModePrivate) F.tb = nil; readTag(); // buffer(1) = TemporalAAData
    }
    if (gTrace == 2 && E.c0.pixelFormat == 72 && [objc_getAssociatedObject(self, "psoL") containsString:@"AnimSkinned"]) { static int nn; if (nn++ < 12 || nn % 50 == 0) { id<MTLBuffer> d1 = E.vb[1], m2 = E.vb[2]; id<MTLTexture> tq = E.vt[1];
        const float *M = d1.storageMode != 2 && d1.contents ? (const float *)((char *)d1.contents + E.vo[1]) : NULL, *K = m2.storageMode != 2 && m2.contents ? (const float *)((char *)m2.contents + E.vo[2]) : NULL; int pm = (4+4+7+1+12+2) * 4; (void)pm; 
        L(@"dyn %@ perdraw %@ st%lu len%lu off%lu  mat st%lu off%lu | M3 %.3f %.3f %.3f prevM3 %.3f %.3f %.3f | idx %.0f num %.0f bones %.0f | tq %p %lux%lu f%lu st%lu", objc_getAssociatedObject(self, "psoL"), d1 ? @"ok" : @"nil", (unsigned long)d1.storageMode, (unsigned long)d1.length, (unsigned long)E.vo[1], (unsigned long)m2.storageMode, (unsigned long)E.vo[2], M ? M[12] : -1, M ? M[13] : -1, M ? M[14] : -1, M ? M[4*33+12] : -1, M ? M[4*33+13] : -1, M ? M[4*33+14] : -1, K ? K[12] : -1, K ? K[13] : -1, K ? K[15] : -1, tq, (unsigned long)tq.width, (unsigned long)tq.height, (unsigned long)tq.pixelFormat, (unsigned long)tq.storageMode); } }
    if (gTrace == 2 && !E.c0 && [objc_getAssociatedObject(self, "psoL") containsString:@"FMUber"]) { static int nn; if (nn++ < 10) { NSMutableString *o = [NSMutableString string]; for (int i = 0; i < 8; i++) { id<MTLBuffer> x = E.vb[i]; if (x) [o appendFormat:@" b%d st%lu len%lu off%lu", i, (unsigned long)x.storageMode, (unsigned long)x.length, (unsigned long)E.vo[i]]; }
        const uint32_t *vis = E.vb[1] && [E.vb[1] storageMode] != 2 ? (const uint32_t *)((char *)((id<MTLBuffer>)E.vb[1]).contents + E.vo[1]) : NULL; if (vis) { [o appendFormat:@" | vis %08x %08x %08x %08x", vis[0], vis[1], vis[2], vis[3]]; id<MTLBuffer> iv = E.vb[4]; if (iv && iv.storageMode != 2 && vis[1]) { const uint32_t *ids = (const uint32_t *)((char *)iv.contents + E.vo[4]) + (vis[1] & 0x7fffffff); [o appendFormat:@" ids %u %u %u", ids[0] & 0xffffff, ids[1] & 0xffffff, ids[2] & 0xffffff]; } } L(@"atl count %lu inst %lu%@", (unsigned long)b, (unsigned long)f, o); } }
    if (E.kind && self == E.enc) { if (E.kind == 2 || (E.kind == 1 && !dynDraw(self, d ^ (e * 31)))) { gSkipped++; return; } if (E.kind == 3) { if (eDraws >= 1 && gDynOn) { gDynOn = 0; gPreBlock = gFrame + 600; gPreClean = 0; static int n; if (n++ < 3) L(@"MOT: decals are being drawn; giving the prepass back"); } else if (eDraws >= 1) gPreClean = 0; } }
    if (gScOn && E.atl && self == E.enc) { int k = scAny(self, _cmd, b, d, e, f, g, h); if (k == 1) return; if (k == 2) { teeView(gT->slot); for (int i = 0; i < gDN; i++) if (gDS[i] == _cmd) { ((DrawFn)gDI[i])(gTee, _cmd, a, b, c, d, e, f, g, h); return; } } }
    if (self == E.enc) eDraws++; if (gTrace == 2) { gDraws++; geoDraw(self, _cmd, b, c, d, e, f); }
    for (int i = 0; i < gDN; i++) if (gDS[i] == _cmd) { if (E.crowd && self == E.enc && crowdDraw(self, _cmd, a, b, c, d, e, f, gDI[i])) return; BOOL ours = E.pitch && self == E.enc && pitchBegin(self, E.crowdP); ((DrawFn)gDI[i])(self, _cmd, a, b, c, d, e, f, g, h); if (ours) ((void (*)(id, SEL, id))oSetPSO)(self, @selector(setRenderPipelineState:), E.crowdP); return; }
}
static void hEnd(id self, SEL _cmd) {
    if (gTrace == 2) { [gTr appendFormat:@"   draws=%d\n", gDraws]; gDraws = 0; }
    if (self == E.enc && E.dt && !F.taa && !E.kind && eDraws && E.c0.width >= 480) { int i = 0; for (; i < gDTn; i++) if (gDT[i].d == E.dt && gDT[i].cf == E.c0.pixelFormat) break; if (i < 16) { if (i == gDTn) { gDT[i].d = E.dt; gDT[i].cf = E.c0.pixelFormat; gDT[i].draws = 0; gDTn++; } gDT[i].draws += eDraws; } }
    if (self == E.enc && E.atl) scEnd();
    if (self == E.enc) { static int w; if (E.isFinal == 1 && w++ < 5) L(@"UPS: final pass did not sample the predicted texture"); E.enc = nil; }
    ((void (*)(id, SEL))oEnd)(self, _cmd);
}
static void hookEncoder(Class c) {
    static dispatch_once_t once; dispatch_once(&once, ^{
        oSetPSO = swz(c, @selector(setRenderPipelineState:), (IMP)hSetPSO); oSetFT = swz(c, @selector(setFragmentTexture:atIndex:), (IMP)hSetFT); oSetFTs = swz(c, @selector(setFragmentTextures:withRange:), (IMP)hSetFTs);
        oSetFB = swz(c, @selector(setFragmentBuffer:offset:atIndex:), (IMP)hSetFB); oSetFBO = swz(c, @selector(setFragmentBufferOffset:atIndex:), (IMP)hSetFBO); oSetFBs = swz(c, @selector(setFragmentBuffers:offsets:withRange:), (IMP)hSetFBs); oSetFBy = swz(c, @selector(setFragmentBytes:length:atIndex:), (IMP)hSetFBy); oEnd = swz(c, @selector(endEncoding), (IMP)hEnd);
        oSetVB = swz(c, @selector(setVertexBuffer:offset:atIndex:), (IMP)hSetVB); oSetVBO = swz(c, @selector(setVertexBufferOffset:atIndex:), (IMP)hSetVBO); oSetVBs = swz(c, @selector(setVertexBuffers:offsets:withRange:), (IMP)hSetVBs); oSetVT = swz(c, @selector(setVertexTexture:atIndex:), (IMP)hSetVT); oSetVTs = swz(c, @selector(setVertexTextures:withRange:), (IMP)hSetVTs);
        mirrorHooks(c);
        for (NSString *n in @[@"drawIndexedPrimitives:indexType:indexBuffer:indexBufferOffset:indirectBuffer:indirectBufferOffset:", @"drawPrimitives:indirectBuffer:indirectBufferOffset:", @"drawPrimitives:vertexStart:vertexCount:", @"drawPrimitives:vertexStart:vertexCount:instanceCount:", @"drawPrimitives:vertexStart:vertexCount:instanceCount:baseInstance:", @"drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:",
                              @"drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:instanceCount:", @"drawIndexedPrimitives:indexCount:indexType:indexBuffer:indexBufferOffset:instanceCount:baseVertex:baseInstance:"]) {
            SEL sel = NSSelectorFromString(n); if (!class_getInstanceMethod(c, sel)) continue; gDS[gDN] = sel; gDI[gDN] = swz(c, sel, (IMP)hDraw); gDN++; }
    });
}

// ================================================================ shader hooks: HSM patch + tag the TAA pipelines
static IMP oLibA, oFn, oFnC, oPSOo, oPSOa, oPSOoa; static long gPatched, gFailed, gTagged;
static void parseTaa(NSString *src) { // offset of _TaaFrameInfluence inside its constant struct (scalars, vectors, arrays)
    NSRange m = [src rangeOfString:@" _TaaFrameInfluence;"]; if (m.location == NSNotFound) return;
    NSRange st = [src rangeOfString:@"struct " options:NSBackwardsSearch range:NSMakeRange(0, m.location)]; NSRange ob = [src rangeOfString:@"{" options:0 range:NSMakeRange(st.location, src.length - st.location)];
    int off = 0; for (NSString *raw in [[src substringWithRange:NSMakeRange(ob.location + 1, NSMaxRange(m) - ob.location - 1)] componentsSeparatedByString:@";"]) {
        NSString *l = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; if (!l.length) continue;
        NSArray *p = [l componentsSeparatedByString:@" "]; NSString *t = p[0], *nm = p.lastObject; int n = 1; NSRange br = [nm rangeOfString:@"["]; if (br.location != NSNotFound) n = [nm substringFromIndex:br.location + 1].intValue;
        int sz = 4, al = 4; if ([t hasSuffix:@"2"]) sz = al = 8; else if ([t hasSuffix:@"3"] && ![t hasPrefix:@"packed"]) sz = al = 16; else if ([t hasSuffix:@"4x4"]) { sz = 64; al = 16; } else if ([t hasSuffix:@"4"]) sz = al = 16;
        off = (off + al - 1) / al * al; if ([nm hasPrefix:@"_TaaFrameInfluence"]) { if (gTaaTagOff != off) L(@"UPS: TAA shader found, tag offset %d", off); gTaaTagOff = off; return; } off += sz * n; }
}
static BOOL isTaaSrc(NSString *s) { return [s containsString:@"_TaaVarianceClampScale"] || [s containsString:@"_TaaFrameInfluence"]; }
static void sawSource(NSString *src) {
    if (!gLab || !src) return; unsigned char h[20]; NSData *dd = [src dataUsingEncoding:NSUTF8StringEncoding]; CC_SHA1(dd.bytes, (CC_LONG)dd.length, h);
    NSString *p = [gLab stringByAppendingFormat:@"/msl/%02x%02x%02x%02x%02x%02x.metal", h[0], h[1], h[2], h[3], h[4], h[5]]; if (access(p.UTF8String, F_OK)) [dd writeToFile:p atomically:NO];
}
// Unity hands over strings that only borrow its memory: gone once the call returns, and -copy would just retain the borrower. Copy the characters.
static NSString *ownCopy(NSString *s) { NSData *d = [s dataUsingEncoding:NSUTF8StringEncoding]; return [[NSString alloc] initWithBytes:d.bytes length:d.length encoding:NSUTF8StringEncoding]; }
static id tagLib(id lib, NSString *src) { int ck = lib ? crowdKind(src) ?: pitchKind(src) : 0; if (ck) objc_setAssociatedObject(lib, kCKind, @(ck), OBJC_ASSOCIATION_RETAIN); if (ck >= 11) objc_setAssociatedObject(lib, kCSrc, ownCopy(src), OBJC_ASSOCIATION_RETAIN); if (lib && src.length < 60000 && [src containsString:@"fragment Mtl_FragmentOut xlatMtlMain("] && [src containsString:@"_MOSS [[ texture("]) objc_setAssociatedObject(lib, kCSrc, ownCopy(src), OBJC_ASSOCIATION_RETAIN); FM27CastQ *cp = lib ? castFrom(src) : nil; if (cp) objc_setAssociatedObject(lib, kCast, cp, OBJC_ASSOCIATION_RETAIN); if (lib && src.length < 60000 && [src containsString:@"vertex Mtl_VertexOut xlatMtlMain("] && [src containsString:@"hlslcc_mtx4x4unity_ObjectToWorld[4]"]) objc_setAssociatedObject(lib, kSrc, ownCopy(src), OBJC_ASSOCIATION_RETAIN); if (lib && isTaaSrc(src)) { parseTaa(src); objc_setAssociatedObject(lib, kTag, @1, OBJC_ASSOCIATION_RETAIN); gTagged++; } return lib; }
static id hLib(id self, SEL _cmd, NSString *src, MTLCompileOptions *o, NSError **e) {
    sawSource(src); int n = 0; NSString *p = gHsm ? patchMSL(src, &n) : nil;
    if (p) { NSError *pe = nil; id lib = ((id (*)(id, SEL, id, id, NSError **))oLib)(self, _cmd, p, o, &pe); if (lib) { if (++gPatched == 1 || gPatched % 25 == 0) L(@"HSM: patched shader #%ld", gPatched); return tagLib(lib, src); } gFailed++; L(@"HSM: patched shader failed, using original: %@", pe.localizedDescription); }
    return tagLib(((id (*)(id, SEL, id, id, NSError **))oLib)(self, _cmd, src, o, e), src);
}
static void hLibA(id self, SEL _cmd, NSString *src, MTLCompileOptions *o, void (^h)(id, NSError *)) {
    src = ownCopy(src); sawSource(src); int n = 0; NSString *p = gHsm ? patchMSL(src, &n) : nil; id dev = self;
    if (!p) { ((void (*)(id, SEL, id, id, id))oLibA)(self, _cmd, src, o, ^(id lib, NSError *er) { h(tagLib(lib, src), er); }); return; }
    ((void (*)(id, SEL, id, id, id))oLibA)(self, _cmd, p, o, ^(id lib, NSError *er) { if (lib) { gPatched++; h(tagLib(lib, src), er); return; } gFailed++; L(@"HSM: patched shader failed (async), using original: %@", er.localizedDescription); ((void (*)(id, SEL, id, id, id))oLibA)(dev, _cmd, src, o, h); });
}
static id tagFn(id lib, id f) { for (int i = 0; f && i < 2; i++) { const void *k = i ? kCKind : kCSrc; id x = objc_getAssociatedObject(lib, k); if (x) objc_setAssociatedObject(f, k, x, OBJC_ASSOCIATION_RETAIN); } id cp = f ? objc_getAssociatedObject(lib, kCast) : nil; if (cp) objc_setAssociatedObject(f, kCast, cp, OBJC_ASSOCIATION_RETAIN); NSString *sr = f ? objc_getAssociatedObject(lib, kSrc) : nil; if (sr) objc_setAssociatedObject(f, kSrc, sr, OBJC_ASSOCIATION_RETAIN); if (f && objc_getAssociatedObject(lib, kTag)) objc_setAssociatedObject(f, kTag, @1, OBJC_ASSOCIATION_RETAIN); return f; }
static id hFn(id s, SEL c, NSString *n) { return tagFn(s, ((id (*)(id, SEL, id))oFn)(s, c, n)); }
static id hFnC(id s, SEL c, NSString *n, id cv, NSError **e) { id f = tagFn(s, ((id (*)(id, SEL, id, id, NSError **))oFnC)(s, c, n, cv, e)); if (f && cv && objc_getAssociatedObject(f, kCSrc)) objc_setAssociatedObject(f, kCVal, [cv copy], OBJC_ASSOCIATION_RETAIN); return f; }
static id tagP(id p, id f, MTLRenderPipelineDescriptor *d) { if (p && [d.label containsString:@"CrowdPeople"]) crowdTag(p, d); if (p && f && [objc_getAssociatedObject(f, kCKind) intValue] >= 11) pitchTag(p, d); id cp = p && d.vertexFunction ? objc_getAssociatedObject(d.vertexFunction, kCast) : nil; if (cp && !d.colorAttachments[0].pixelFormat) objc_setAssociatedObject(p, kCast, cp, OBJC_ASSOCIATION_RETAIN); if (p && d.colorAttachments[0].pixelFormat == MTLPixelFormatRGBA8Snorm && d.colorAttachments[1].pixelFormat == MTLPixelFormatR16Uint && [d.label containsString:@"AnimSkinned"]) objc_setAssociatedObject(p, kDesc, [d copy], OBJC_ASSOCIATION_RETAIN); if (p && f && objc_getAssociatedObject(f, kTag)) objc_setAssociatedObject(p, kTag, @1, OBJC_ASSOCIATION_RETAIN); return p; }
static id hPSO(id s, SEL c, MTLRenderPipelineDescriptor *d, NSError **e) { return tagP(((id (*)(id, SEL, id, NSError **))oPSO)(s, c, d, e), d.fragmentFunction, d); }
static id hPSOo(id s, SEL c, MTLRenderPipelineDescriptor *d, MTLPipelineOption o, id *r, NSError **e) { return tagP(((id (*)(id, SEL, id, MTLPipelineOption, void *, NSError **))oPSOo)(s, c, d, o, (void *)r, e), d.fragmentFunction, d); }
static void hPSOa(id s, SEL c, MTLRenderPipelineDescriptor *d, void (^h)(id, NSError *)) { id f = d.fragmentFunction; MTLRenderPipelineDescriptor *q = [d copy]; ((void (*)(id, SEL, id, id))oPSOa)(s, c, d, ^(id p, NSError *e) { h(tagP(p, f, q), e); }); }
static void hPSOoa(id s, SEL c, MTLRenderPipelineDescriptor *d, MTLPipelineOption o, void (^h)(id, id, NSError *)) { id f = d.fragmentFunction; MTLRenderPipelineDescriptor *q = [d copy]; ((void (*)(id, SEL, id, MTLPipelineOption, id))oPSOoa)(s, c, d, o, ^(id p, id r, NSError *e) { h(tagP(p, f, q), r, e); }); }

// ================================================================ managed side (main thread)
#include "managed.inc"
#include "report.inc"
#include "images.inc"
#include "hot.inc"

// ================================================================ setup
static struct sigaction gPrevSA[2]; static char gCrashP[1024];
static void onCrash(int sg, siginfo_t *si, void *uc) { static volatile int once; if (!once++) { int fd = open(gCrashP, O_WRONLY | O_CREAT | O_TRUNC, 0644); if (fd >= 0) { char b[160]; int n = snprintf(b, 160, "signal %d address %p\n", sg, si ? si->si_addr : NULL); write(fd, b, n); void *a[64]; int k = backtrace(a, 64); backtrace_symbols_fd(a, k, fd); close(fd); } }
    struct sigaction *p = &gPrevSA[sg == SIGBUS]; sigaction(sg, p, NULL); if (p->sa_flags & SA_SIGINFO && p->sa_sigaction) p->sa_sigaction(sg, si, uc); else if (p->sa_handler != SIG_DFL && p->sa_handler != SIG_IGN) p->sa_handler(sg); }
static void catchCrashes(void) { snprintf(gCrashP, sizeof gCrashP, "%s/crash.txt", gLab.UTF8String); struct sigaction a = {0}; a.sa_sigaction = onCrash; a.sa_flags = SA_SIGINFO | SA_ONSTACK; sigaction(SIGSEGV, &a, &gPrevSA[0]); sigaction(SIGBUS, &a, &gPrevSA[1]); void *w[2]; backtrace(w, 2); }
static void loadCfg(void) {
    static struct timespec last; struct stat st; NSString *p = [gDir stringByAppendingPathComponent:@"render.cfg"]; if (stat(p.UTF8String, &st) || !memcmp(&st.st_mtimespec, &last, sizeof last)) return; last = st.st_mtimespec; // to the nanosecond: the settings app can write twice within a second
    for (NSString *l in [[NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:nil] componentsSeparatedByString:@"\n"]) {
        NSArray *a = [[l componentsSeparatedByString:@"#"][0] componentsSeparatedByString:@"="]; if (a.count != 2) continue; NSString *k = [a[0] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]; float v = [a[1] floatValue];
        if ([k isEqual:@"upscale"]) cfg.upscale = v; else if ([k isEqual:@"hsm"]) cfg.hsm = v; else if ([k isEqual:@"motion"]) cfg.motion = v; else if ([k isEqual:@"mvcheck"]) cfg.mvcheck = v; else if ([k isEqual:@"softshadow"]) cfg.softshadow = v; else if ([k isEqual:@"shadowcache"]) cfg.shadowcache = v; else if ([k isEqual:@"reports"]) cfg.reports = v; else if ([k isEqual:@"crowd"]) cfg.crowd = v; else if ([k isEqual:@"pitch"]) cfg.pitch = v; else if ([k isEqual:@"imagecache"]) cfg.imagecache = v; else if ([k isEqual:@"hotcap"]) cfg.hotcap = v; else if ([k isEqual:@"autoexposure"]) cfg.autoexp = v; else if ([k isEqual:@"mipbias"]) cfg.mipbias = v; else if ([k isEqual:@"scale"]) cfg.scale = MIN(MAX(v, 0.5f), 1.0f); }
    L(@"config: upscale=%d scale=%.2f hsm=%d motion=%d shadowcache=%d softshadow=%d crowd=%d pitch=%d reports=%d imagecache=%d hotcap=%d", cfg.upscale, cfg.scale, cfg.hsm, cfg.motion, cfg.shadowcache, cfg.softshadow, cfg.crowd, cfg.pitch, cfg.reports, cfg.imagecache, cfg.hotcap);
}
static void stats(NSString *label) {
    int n = gFtN; if (n < 2) return; double *v = malloc(n * 8); memcpy(v, gFt, n * 8); gFtN = 0; double g; @synchronized (gLab ?: @"") { g = gGpu; gGpu = 0; } dispatch_async(dispatch_get_main_queue(), ^{ gNextWait = 0; });
    qsort_b(v, n, 8, ^int(const void *a, const void *b) { double x = *(double *)a - *(double *)b; return x < 0 ? -1 : x > 0; }); double s = 0; for (int i = 0; i < n; i++) s += v[i];
    L(@"stats %@: n=%d avg %.2f ms (%.1f fps) med %.2f p95 %.2f max %.1f | nextDrawable wait %.2f | gpu-span %.2f ms/f | upscaled %ld hsm %ld patched %ld failed %ld | tag draw/late/guess %ld/%ld/%ld ok/bad %ld/%ld | no input %ld guessed frame ends %ld", label, n, s / n * 1000, n / s, v[n / 2] * 1000, v[n * 95 / 100] * 1000, v[n - 1] * 1000, gNextWait / n * 1000, g / n * 1000, gUpscaled, gBuilt, gPatched, gFailed, gTagHit, gTagLate, gTagGuess, gTagOK, gTagBad, gMissNoInput, gNoEnd); free(v);
}
__attribute__((visibility("default"))) void lab_main(const char *arg) { // development commands
    NSString *a = @(arg ?: "");
    if ([a hasPrefix:@"hang"]) gSimHang = 1; else if ([a hasPrefix:@"stall "]) { gStall = [a substringFromIndex:6].doubleValue; gScStalls = 0; L(@"lab: stall limit %.1f s", gStall); } else if ([a hasPrefix:@"cbs"]) { gCbs = [NSMutableArray array]; gCbN = 8; } else if ([a hasPrefix:@"trace"]) gTrace = 1; else if ([a hasPrefix:@"q "]) { NSArray *w = [a componentsSeparatedByString:@" "]; gProfN = [w[1] intValue]; gProfL = [[w subarrayWithRange:NSMakeRange(2, w.count - 2)] componentsJoinedByString:@" "]; gProf = gProfN; } else if ([a hasPrefix:@"prof"]) { int n = [a substringFromIndex:4].intValue; gProfN = n > 0 ? n : 10; gProf = gProfN + 1; }
    else if ([a hasPrefix:@"dumpc "]) gDumpF = [a substringFromIndex:6].intValue; else if ([a hasPrefix:@"shot "]) gShot = [a substringFromIndex:5]; else if ([a hasPrefix:@"stats"]) stats(a); else if ([a hasPrefix:@"seq"]) { int n = [a substringFromIndex:3].intValue; gSeqTotal = n; gSeq = n; }
    else labManaged(a);
}
// If the game ended abnormally twice in a row, start once without this module, so that a fault here can never keep the game from running.
static NSString *gMark; static void leftWell(void) { if (gMark) unlink(gMark.UTF8String); }
static BOOL crashedTwice(void) {
    gMark = [gDir stringByAppendingPathComponent:@"unclean_exits"]; int n = [[NSString stringWithContentsOfFile:gMark encoding:NSUTF8StringEncoding error:nil] intValue]; BOOL skip = n >= 2;
    [[NSString stringWithFormat:@"%d\n", skip ? 1 : n + 1] writeToFile:gMark atomically:YES encoding:NSUTF8StringEncoding error:nil]; atexit(leftWell);
    [NSNotificationCenter.defaultCenter addObserverForName:@"NSApplicationWillTerminateNotification" object:nil queue:nil usingBlock:^(NSNotification *x) { L(@"game closed normally"); leftWell(); }]; return skip;
}
__attribute__((constructor)) static void init(void) { @autoreleasepool {
    NSDictionary *env = NSProcessInfo.processInfo.environment; if ([env[@"FM27_RENDER_OFF"] boolValue]) return;
    gDir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/fm27_fsfix/render"]; gLab = env[@"FM27_LAB_DIR"]; if (gLab) { gDir = gLab; mkdir([gLab stringByAppendingPathComponent:@"msl"].UTF8String, 0755); }
    gLog = fopen([gDir stringByAppendingPathComponent:@"render.log"].UTF8String, gLab ? "a" : "w"); coreHook = dlsym(RTLD_DEFAULT, "fm27_core_hook"); if (!gLab && crashedTwice()) { L(@"the game ended abnormally twice in a row: this start runs without the module"); return; }
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice(); NSError *e = nil; id<MTLLibrary> lib = [dev newLibraryWithSource:kKernels options:nil error:&e];
    gTile = [dev newComputePipelineStateWithFunction:[lib newFunctionWithName:@"tileMinMax"] error:&e]; gDilate = [dev newComputePipelineStateWithFunction:[lib newFunctionWithName:@"dilate"] error:&e];
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRG32Float width:1 height:1 mipmapped:NO]; td.usage = MTLTextureUsageShaderRead; td.storageMode = MTLStorageModeShared; gIdent = [dev newTextureWithDescriptor:td];
    float v[2] = {-1, 2}; [gIdent replaceRegion:MTLRegionMake2D(0, 0, 1, 1) mipmapLevel:0 withBytes:v bytesPerRow:8];
    { id<MTLLibrary> ml = [dev newLibraryWithSource:kMotion options:nil error:&e]; gMotion = ml ? [dev newComputePipelineStateWithFunction:[ml newFunctionWithName:@"motion"] error:&e] : nil; if (!gMotion) { cfg.motion = 0; L(@"MOT: kernel failed: %@", e); } char cn[40]; snprintf(cn, 40, "FM27DynP_%p", (void *)gGen); cDynP = FM27DynP.class; }
    if (!gTile || !gDilate || !gIdent) { L(@"init failed: %@", e); return; }
    if (![MTLFXTemporalScalerDescriptor supportsDevice:dev]) { cfg.upscale = 0; L(@"MetalFX temporal not supported"); }
    snprintf(gGen, sizeof gGen, "%p", (void *)gGen); setenv("FM27_RENDER_GEN", gGen, 1);
    loadCfg(); gHsm = cfg.hsm;
    Class dc = [(NSObject *)dev class], lc = [(NSObject *)lib class];
    oLib = swz(dc, @selector(newLibraryWithSource:options:error:), (IMP)hLib); oLibA = swz(dc, @selector(newLibraryWithSource:options:completionHandler:), (IMP)hLibA);
    oFn = swz(lc, @selector(newFunctionWithName:), (IMP)hFn); oFnC = swz(lc, @selector(newFunctionWithName:constantValues:error:), (IMP)hFnC);
    oPSO = swz(dc, @selector(newRenderPipelineStateWithDescriptor:error:), (IMP)hPSO); oPSOo = swz(dc, @selector(newRenderPipelineStateWithDescriptor:options:reflection:error:), (IMP)hPSOo);
    oPSOa = swz(dc, @selector(newRenderPipelineStateWithDescriptor:completionHandler:), (IMP)hPSOa); oPSOoa = swz(dc, @selector(newRenderPipelineStateWithDescriptor:options:completionHandler:), (IMP)hPSOoa);
    Class cc = [(NSObject *)[[dev newCommandQueue] commandBuffer] class];
    oCompute = swz(cc, @selector(computeCommandEncoder), (IMP)hCompute); oComputeDT = swz(cc, @selector(computeCommandEncoderWithDispatchType:), (IMP)hComputeDT); oComputeDesc = swz(cc, @selector(computeCommandEncoderWithDescriptor:), (IMP)hComputeDesc);
    oBlit = swz(cc, @selector(blitCommandEncoder), (IMP)hBlit); oBlitDesc = swz(cc, @selector(blitCommandEncoderWithDescriptor:), (IMP)hBlitDesc); oCommit = swz(cc, @selector(commit), (IMP)hCommit); oWait = swz(cc, @selector(encodeWaitForEvent:value:), (IMP)hWait);
    oNext = swz([CAMetalLayer class], @selector(nextDrawable), (IMP)hNext); oRender = swz(cc, @selector(renderCommandEncoderWithDescriptor:), (IMP)hRender);
    dispatch_async(dispatch_get_main_queue(), ^{ NSTimer *t = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *t) { if (!current()) { upscaleOff(@"replaced by a newer copy"); hotSet(1); [t invalidate]; return; } loadCfg(); reportTick(); managedTick(); imagesTick(); hotTick(); }]; t.fireDate = [NSDate dateWithTimeIntervalSinceNow:0.7]; [[NSRunLoop mainRunLoop] addTimer:t forMode:NSRunLoopCommonModes]; });
    if (gLab) dispatch_after(dispatch_time(0, 20 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ catchCrashes(); });
    L(@"fm27_render loaded (%@)%@", dev.name, gLab ? @" [lab]" : @"");
} }
