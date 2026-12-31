// FM27 fullscreen render-size fix (experimental).
// In fullscreen, Unity sizes the Metal drawable as window bounds x backing scale (2x on Retina),
// ignoring the resolution the game selected. This keeps the window aspect ratio but scales the
// drawable so its width matches the selected resolution width (or FM27_RENDER_SCALE points->pixels).
// Build: ./fm27patch.sh build
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <dlfcn.h>

static FILE *gLog;
static void L(NSString *fmt, ...) {
    if (!gLog) return;
    va_list ap; va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    fprintf(gLog, "%.3f %s\n", CACurrentMediaTime(), s.UTF8String);
    fflush(gLog);
}

static IMP origSetDrawable;
static double gEnvScale;          // FM27_RENDER_SCALE override (pixels per point), 0 = off
static __weak CAMetalLayer *gLayer; // Unity's fullscreen Metal layer
static NSInteger gAppliedW = -1;  // selected width the current drawable was sized for

// In fullscreen Unity never calls setDrawableSize: for Screen.SetResolution; it only saves the
// choice to PlayerPrefs. So the saved "Screenmanager Resolution Width" is the source of truth.
static NSInteger selectedWidth(void) {
    return [[NSUserDefaults standardUserDefaults] integerForKey:@"Screenmanager Resolution Width"];
}

static void hSetDrawable(CAMetalLayer *self, SEL _cmd, CGSize sz) {
    CGSize b = self.bounds.size;
    CGFloat native = self.contentsScale;
    NSWindow *w = nil;
    id d = self.delegate;
    if ([d isKindOfClass:[NSView class]]) w = ((NSView *)d).window;
    BOOL fs = w && (w.styleMask & NSWindowStyleMaskFullScreen);

    CGSize out = sz;
    NSInteger selW = selectedWidth();
    if (fs && b.width > 0) {
        gLayer = self;
        CGFloat s = gEnvScale > 0 ? gEnvScale : (selW > 0 ? selW / b.width : 0);
        if (s > 0) {
            s = MIN(MAX(s, 0.5), native);
            out = CGSizeMake(round(b.width * s), round(b.height * s));
        }
        gAppliedW = selW;
    }
    L(@"setDrawableSize req=%.0fx%.0f bounds=%.0fx%.0f fs=%d selW=%ld -> %.0fx%.0f",
      sz.width, sz.height, b.width, b.height, fs, (long)selW, out.width, out.height);
    ((void (*)(id, SEL, CGSize))origSetDrawable)(self, _cmd, out);
}

// Re-apply when the player picks a new resolution while in fullscreen.
// Setting drawableSize directly leaves Unity's own surface at the old size (input and
// rendering then disagree), so make Unity re-run its own resize path instead: nudge the
// view's frame by one point and back. Unity's resize handler then calls setDrawableSize:
// (handled above) and recreates its surface from the result.
static void poll(void) {
    CAMetalLayer *ly = gLayer;
    if (!ly || gEnvScale > 0) return;
    NSInteger selW = selectedWidth();
    if (selW == gAppliedW) return;
    id d = ly.delegate;
    if (![d isKindOfClass:[NSView class]]) return;
    NSView *v = d;
    if (!(v.window.styleMask & NSWindowStyleMaskFullScreen)) { gAppliedW = selW; return; }
    L(@"selected width changed %ld -> %ld, nudging %@", (long)gAppliedW, (long)selW, NSStringFromClass(v.class));
    NSSize f = v.frame.size;
    [v setFrameSize:NSMakeSize(f.width, f.height - 1)];
    [v setFrameSize:f];
    gAppliedW = selW;
}

// FM 27.1 added ApplyRetinaRenderScaleCap: the game's C# code (GameAssembly) asks the key window
// for backingScaleFactor via objc_msgSend and, on Retina (2.0), halves the whole frame (UI included):
// 2560x1600 was drawn at 1280x800 and pixel-doubled. Report 1.0 to GameAssembly only; Unity's own
// engine calls (UnityPlayer) still get the real value. FM27_KEEP_RETINA_CAP=1 turns this off.
static IMP origBacking;
static const void *gGameAsmBase;
static BOOL gKeepRetinaCap;
static const void *gameAssemblyBase(void) {
    if (gGameAsmBase) return gGameAsmBase;
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *n = _dyld_get_image_name(i);
        if (n && strstr(n, "/GameAssembly.dylib")) { gGameAsmBase = _dyld_get_image_header(i); break; }
    }
    return gGameAsmBase;
}
static CGFloat hBacking(NSWindow *self, SEL _cmd) __attribute__((noinline));
static CGFloat hBacking(NSWindow *self, SEL _cmd) {
    void *ret = __builtin_return_address(0);
    CGFloat v = ((CGFloat (*)(id, SEL))origBacking)(self, _cmd);
    if (gKeepRetinaCap || v <= 1.0) return v;
    Dl_info info;
    const void *ga = gameAssemblyBase();
    if (ga && dladdr(ret, &info) && info.dli_fbase == ga) {
        static int logged;
        if (logged++ < 3) L(@"backingScaleFactor %.1f -> 1.0 for GameAssembly (retina render cap off)", v);
        return 1.0;
    }
    return v;
}

static void logMethods(void) {
    Class c = NSClassFromString(@"PlayerWindowView");
    if (!c) return;
    unsigned n = 0; Method *ms = class_copyMethodList(c, &n);
    NSMutableArray *a = [NSMutableArray array];
    for (unsigned i = 0; i < n; i++) [a addObject:NSStringFromSelector(method_getName(ms[i]))];
    free(ms);
    L(@"PlayerWindowView methods: %@", [a componentsJoinedByString:@" "]);
}

__attribute__((constructor)) static void init(void) {
    NSDictionary *env = NSProcessInfo.processInfo.environment;
    NSString *dir = env[@"FM27_FIX_LOG_DIR"];
    if (dir) gLog = fopen([dir stringByAppendingPathComponent:@"fm27_fsfix.log"].UTF8String, "w");
    gEnvScale = [env[@"FM27_RENDER_SCALE"] doubleValue];
    Method m = class_getInstanceMethod([CAMetalLayer class], @selector(setDrawableSize:));
    origSetDrawable = method_setImplementation(m, (IMP)hSetDrawable);
    gKeepRetinaCap = [env[@"FM27_KEEP_RETINA_CAP"] boolValue];
    Method bm = class_getInstanceMethod([NSWindow class], @selector(backingScaleFactor));
    origBacking = method_setImplementation(bm, (IMP)hBacking);
    dispatch_async(dispatch_get_main_queue(), ^{
        logMethods();
        [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) { poll(); }];
    });
    L(@"fm27_fsfix loaded pid=%d envScale=%.2f", getpid(), gEnvScale);
}
