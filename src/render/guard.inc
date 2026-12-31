// ================================================================ guard for the temporal scaler
// MetalFX runs its network on the Neural Engine. The game's command buffer waits on the GPU for MetalFX, and MetalFX waits for shared events that the Neural Engine signals.
// Seen on macOS 27.3.1: when a second scaler attaches to the same network while the first one is running, the engine's firmware can stop ("getL2SpillBufferAddr failed").
// Nobody then signals the event, the GPU times out about 4 s later, and after two such timeouts macOS refuses all further GPU work of the game. Therefore:
//  1. there is only ever one scaler; it is replaced only after every frame that used it has finished (runScaler)
//  2. if an upscaled frame is still not finished after gStall seconds, the events are signalled from here, so the GPU goes on. Upscaling then rests for REST seconds and starts
//     again with a new scaler: a busy GPU can also delay frames that long. After MAXSTALLS stalls, or a GPU error, it stays off until the next start
#import <os/lock.h>
#include <stdatomic.h>
static double gStall = 1.0; // seconds
#define REST 10.0
#define MAXSTALLS 3
static volatile int gScFail /* 1 = resting after a stall, 2 = off until the next start */, gScRenew; static int gScStalls; static double gScT; static _Atomic int gScFly; static _Atomic long gScDone; static volatile int gSimHang; static __unsafe_unretained id gScCb; static int gScCbSlot;
static os_unfair_lock gGl = OS_UNFAIR_LOCK_INIT; static struct { int used; double t; __strong id cb; } gSl[32]; static __strong id<MTLSharedEvent> gEv[16]; static uint64_t gEvV[16]; static double gEvT[16]; static int gEvN;
static BOOL onMFX(void) { const char *l = dispatch_queue_get_label(DISPATCH_CURRENT_QUEUE_LABEL); return l && strstr(l, "MetalFX"); }
static void scFail(NSString *why, BOOL final) {
    if (gScFail > (final ? 1 : 0)) return; double now = CACurrentMediaTime(); if (now - gScT > 600) gScStalls = 0; // only stalls close together count
    if (!final && ++gScStalls >= MAXSTALLS) final = YES; gScT = now; gScFail = final ? 2 : 1;
    L(final ? @"UPS: %@ -> upscaling off until the next start of the game" : @"UPS: %@ -> upscaling rests for a moment", why);
}
static IMP oWait; static void hWait(id s, SEL c, id<MTLEvent> e, uint64_t v) {
    if (e && onMFX() && [(id)e respondsToSelector:@selector(setSignaledValue:)]) { // the events MetalFX expects the Neural Engine to signal
        if (gSimHang) { gSimHang = 0; v += 100000; L(@"lab: simulating a Neural Engine that never answers"); }
        os_unfair_lock_lock(&gGl); int i = 0; while (i < gEvN && gEv[i] != (id)e) i++; if (i == gEvN && gEvN < 16) { gEv[gEvN++] = (id)e; gEvV[i] = 0; } if (i < gEvN && v > gEvV[i]) { gEvV[i] = v; gEvT[i] = CACurrentMediaTime(); } os_unfair_lock_unlock(&gGl);
    }
    ((void (*)(id, SEL, id, uint64_t))oWait)(s, c, e, v);
}
static void scRelease2(void) { // let the GPU pass every event it still waits for
    id<MTLSharedEvent> ev[16]; uint64_t val[16]; os_unfair_lock_lock(&gGl); int n = gEvN; for (int i = 0; i < n; i++) { ev[i] = gEv[i]; val[i] = gEvV[i]; } os_unfair_lock_unlock(&gGl);
    for (int i = 0; i < n; i++) if (ev[i].signaledValue < val[i]) ev[i].signaledValue = val[i];
}
static BOOL scIdle(void) { if (atomic_load(&gScFly) > 0) return NO; BOOL y = YES; os_unfair_lock_lock(&gGl); for (int i = 0; i < gEvN; i++) if (gEv[i].signaledValue < gEvV[i]) y = NO; os_unfair_lock_unlock(&gGl); return y; } // nothing of the scaler is running any more
static void scState(double now) { // what exactly is waiting, for the log
    NSMutableString *m = [NSMutableString string]; os_unfair_lock_lock(&gGl);
    for (int i = 0; i < gEvN; i++) [m appendFormat:@" event%d %llu of %llu (%.2f s)", i, gEv[i].signaledValue, gEvV[i], now - gEvT[i]];
    for (int i = 0; i < 32; i++) if (gSl[i].used) { id<MTLCommandBuffer> b = gSl[i].cb; [m appendFormat:@" | frame%d status %d age %.2f s", i, (int)b.status, gSl[i].t > 0 ? now - gSl[i].t : -1]; }
    os_unfair_lock_unlock(&gGl); L(@"UPS: state at the stall:%@", m);
}
static void scWatch(void) {
    double now = CACurrentMediaTime(), old = 0; os_unfair_lock_lock(&gGl); for (int i = 0; i < 32; i++) if (gSl[i].used && gSl[i].t > 0 && now - gSl[i].t > old) old = now - gSl[i].t; for (int i = 0; i < gEvN; i++) if (gEvT[i] > 0 && now - gEvT[i] > MAX(old, 2.0) && gEv[i].signaledValue < gEvV[i]) old = now - gEvT[i]; os_unfair_lock_unlock(&gGl); // creating a scaler also passes here and may be slower
    if (old > gStall && !gScFail) scState(now);
    if (old > gStall && !gScFail) scFail([NSString stringWithFormat:@"the Neural Engine did not answer for %.1f s (%d frames waiting)", old, atomic_load(&gScFly)], NO);
    if (gScFail && !scIdle()) { scRelease2(); static int n; if (n != gScStalls) { n = gScStalls; L(@"UPS: waiting frames released"); } }
    else if (gScFail == 1 && now - gScT > REST) { gScRenew = 1; gScFail = 0; L(@"UPS: trying again with a new scaler (stall %d of %d)", gScStalls, MAXSTALLS); }
}
static void scWatchStart(void) { static dispatch_source_t t; if (t) return; t = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_queue_create("fm27.guard", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INTERACTIVE, 0))); dispatch_source_set_timer(t, DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC, 20 * NSEC_PER_MSEC); dispatch_source_set_event_handler(t, ^{ scWatch(); }); dispatch_resume(t); }
static void scTime(id<MTLCommandBuffer> b) { static double last; double e = b.GPUEndTime, w = e - b.kernelStartTime; if (w > 0.25) L(@"lab: slow frame: scheduled %.3f, on the GPU %.3f-%.3f, frame before ended %.3f", b.kernelStartTime, b.GPUStartTime, e, last); last = e; }
static void scTrack(id<MTLCommandBuffer> cb) { // called once per upscaled frame, before the commit
    int s = -1; os_unfair_lock_lock(&gGl); for (int i = 0; i < 32; i++) if (!gSl[i].used) { gSl[i].used = 1; gSl[i].t = 0; gSl[i].cb = cb; s = i; break; } os_unfair_lock_unlock(&gGl);
    gScCb = cb; gScCbSlot = s; atomic_fetch_add(&gScFly, 1);
    [cb addCompletedHandler:^(id<MTLCommandBuffer> b) { if (gLab) scTime(b); if (b.error) scFail([NSString stringWithFormat:@"GPU error in an upscaled frame (%@)", b.error.localizedDescription], YES); if (s >= 0) { os_unfair_lock_lock(&gGl); gSl[s].used = 0; id old = gSl[s].cb; gSl[s].cb = nil; os_unfair_lock_unlock(&gGl); old = nil; } atomic_fetch_sub(&gScFly, 1); atomic_fetch_add(&gScDone, 1); }];
}
static inline void scCommitted(id cb) { if (cb != gScCb) return; gScCb = nil; if (gScCbSlot >= 0) { os_unfair_lock_lock(&gGl); if (gSl[gScCbSlot].used) gSl[gScCbSlot].t = CACurrentMediaTime(); os_unfair_lock_unlock(&gGl); } }
