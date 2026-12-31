// Heat: a fanless Mac cannot keep the GPU at full clock. Once macOS reports heavy thermal pressure the GPU falls from 1470 MHz to 340-900 MHz, and the match
// swings between 60 and under 10 fps. hotcap=1 draws every second frame (a steady 30 fps on a 60 Hz screen) from that moment until the machine is cool again;
// input and game logic keep their full rate. hotcap=2 does so all the time. Off by default: it trades the peak frame rate for an even one.
#include <notify.h>
static int gEvery = 1;
static uint64_t thermalLevel(void) { static int tok = -1; uint64_t v = 0; if (tok < 0 && notify_register_check("com.apple.system.thermalpressurelevel", &tok)) { tok = -1; return 0; } return notify_get_state(tok, &v) ? 0 : v; } // 0 nominal, 1 moderate, 2 heavy
static void hotSet(int n) {
    static Il2Field *f; static BOOL no; if (gEvery == n || no) return;
    if (!f) { Il2Class *k = il2_class("UnityEngine.CoreModule", "UnityEngine.Rendering", "OnDemandRendering"); f = k ? il2cpp_class_get_field_from_name(k, "m_RenderFrameInterval") : NULL; if (!f) { no = YES; L(@"HOT: render interval not found, left alone"); return; } }
    il2cpp_field_static_set_value(f, &n); gEvery = n;
}
static void hotTick(void) { // main thread, a few times a second
    if (mState != 1) return; static BOOL hot; BOOL on = gMatchCam; static int was, scene; uint64_t th = thermalLevel(); if (th >= 2) hot = YES; else if (!th) hot = NO;
    if (on && !was) scene++; int mode = cfg.hotcap == 9 ? (scene & 1 ? 2 : 0) : cfg.hotcap, want = on && (mode == 2 || (mode == 1 && hot)) ? 2 : 1; // 9: every second scene, for measuring
    if (on != was || (want != gEvery && on)) L(@"HOT: scene %d %s, interval %d, thermal %llu", scene, on == was ? "changes" : on ? "starts" : "ends", want, th); was = on; hotSet(want);
}
