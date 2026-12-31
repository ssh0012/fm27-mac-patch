// FM27 Optimizer: switches for the patch, laid out like System Settings.
// System Settings itself is a NavigationSplitView with a sidebar List and grouped Forms, so the same public parts are used here.
// No @State: since the macOS 27 SDK it is a macro that needs the full Xcode, and this has to build with the Command Line Tools.
import Combine
import SwiftUI

enum Page: String, CaseIterable {
    case patch, screen, stadium, performance, advanced
    func title(_ t: Language) -> String { switch self { case .patch: t("FM27 최적화", "FM27 Optimizer"); case .screen: t("화면", "Display"); case .stadium: t("경기장", "Stadium"); case .performance: t("끊김과 발열", "Stutter & Heat"); case .advanced: t("고급", "Advanced") } }
    var symbol: String { switch self { case .patch: "power"; case .screen: "display"; case .stadium: "sportscourt.fill"; case .performance: "speedometer"; case .advanced: "gearshape.2.fill" } }
    var tint: SettingIcon.Tint { switch self { case .patch, .advanced: .gray; case .screen: .blue; case .stadium: .green; case .performance: .orange } }
}

final class Navigation: ObservableObject {
    @Published private(set) var history: [Page] = [.patch]
    @Published private(set) var at = 0
    var page: Page { history[at] }
    func open(_ p: Page) { if p != page { history = history.prefix(at + 1) + [p]; at += 1 } }
    func step(_ d: Int) { if history.indices.contains(at + d) { at += d } }
    func can(_ d: Int) -> Bool { history.indices.contains(at + d) }
    @Published var askReset = false
    @Published var askRemove = false
    @Published var copied = false
}

@main struct SettingsApp: App {
    init() { let l = Language(); _t = StateObject(wrappedValue: l) } // before the menus are made
    @StateObject private var patch = Patch()
    @StateObject private var nav = Navigation()
    @StateObject private var t: Language
    @NSApplicationDelegateAdaptor private var delegate: Delegate
    var body: some Scene {
        Window(Page.patch.title(t), id: "main") { Root().environmentObject(patch).environmentObject(nav).environmentObject(t).environment(\.locale, t.locale) }
            .windowResizability(.contentSize)
            .commands {
                CommandGroup(replacing: .newItem) {}
                CommandGroup(replacing: .help) {}
                CommandMenu(t("이동", "Go")) {
                    ForEach(Array(Page.allCases.enumerated()), id: \.element) { i, p in Button(p.title(t)) { nav.open(p) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)"))) }
                }
            }
    }
    final class Delegate: NSObject, NSApplicationDelegate { func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true } }
}

struct Root: View {
    @EnvironmentObject private var patch: Patch
    @EnvironmentObject private var nav: Navigation
    @EnvironmentObject private var t: Language
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect() // the file, the switches and the game can change behind our back

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<Page?>(get: { nav.page }, set: { if let p = $0 { nav.open(p) } })) {
                Section { PatchRow().tag(Page.patch) }
                Section { row(.screen); row(.stadium); row(.performance) }
                Section { row(.advanced) }
            }
            .listStyle(.sidebar)
            .fixedSidebar()
            .safeAreaInset(edge: .bottom, spacing: 0) { LanguageSwitch() }
            .navigationSplitViewColumnWidth(min: 232, ideal: 232, max: 232)
        } detail: {
            Group {
                switch nav.page {
                case .patch: PatchPage()
                case .screen: ScreenPage()
                case .stadium: StadiumPage()
                case .performance: PerformancePage()
                case .advanced: AdvancedPage()
                }
            }
            .formStyle(.grouped)
            .navigationTitle(nav.page.title(t))
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    ControlGroup {
                        Button { nav.step(-1) } label: { Label(t("뒤로", "Back"), systemImage: "chevron.left") }.disabled(!nav.can(-1)).keyboardShortcut("[")
                        Button { nav.step(1) } label: { Label(t("앞으로", "Forward"), systemImage: "chevron.right") }.disabled(!nav.can(1)).keyboardShortcut("]")
                    }
                    .controlGroupStyle(.navigation)
                }
            }
        }
        .frame(width: 740).frame(minHeight: 573, maxHeight: .infinity) // with the toolbar: 740 x 625, the size of System Settings
        .onAppear { patch.refreshSlow() }
        .onReceive(tick) { _ in patch.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in patch.refresh(); patch.refreshSlow() }
        .alert(t("변경하지 못했습니다", "The change could not be made"), isPresented: Binding(get: { patch.failure != nil }, set: { if !$0 { patch.failure = nil } })) { Button(t("확인", "OK")) {} } message: { Text(patch.failure ?? "") }
    }

    private func row(_ p: Page) -> some View {
        Label { Text(p.title(t)) } icon: { SettingIcon(symbol: p.symbol, tint: p.tint) }.tag(p)
    }
}

/// The first row of the sidebar, where System Settings shows the account.
struct PatchRow: View {
    @EnvironmentObject private var patch: Patch
    @EnvironmentObject private var t: Language
    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(Page.patch.title(t)).fontWeight(.semibold)
                Text(patch.installed ? (patch.isOn(.all) ? t("켜짐", "On") : t("꺼짐", "Off")) + (patch.gameRunning ? t(" · 게임 실행 중", " · Game running") : "") : t("설치되지 않음", "Not installed")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// Bottom left: the language of this app.
struct LanguageSwitch: View {
    @EnvironmentObject private var t: Language
    var body: some View {
        Picker(t("언어", "Language"), selection: $t.code) { ForEach(Language.Code.allCases, id: \.self) { Text($0.label).tag($0) } }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 12)
    }
}

/// White symbol on a coloured tile, the way the system draws the icons of its own settings.
struct SettingIcon: View {
    enum Tint { case gray, blue, green, orange
        var colors: [Color] { switch self {
            case .gray: [Color(red: 0.611, green: 0.611, blue: 0.63), Color(red: 0.48, green: 0.48, blue: 0.5)]
            case .blue: [Color(red: 0.25, green: 0.57, blue: 0.99), Color(red: 0.22, green: 0.5, blue: 0.93)]
            case .green: [Color(red: 0.43, green: 0.82, blue: 0.45), Color(red: 0.37, green: 0.74, blue: 0.38)]
            case .orange: [Color(red: 1, green: 0.66, blue: 0.27), Color(red: 0.96, green: 0.55, blue: 0.13)] } }
    }
    let symbol: String, tint: Tint
    var size: CGFloat = 20
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
            .fill(LinearGradient(colors: tint.colors, startPoint: .top, endPoint: .bottom))
            .overlay { Image(systemName: symbol).resizable().scaledToFit().fontWeight(.medium).frame(width: size * 0.66, height: size * 0.6).foregroundStyle(.white) }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.18), radius: size * 0.02, y: size * 0.02)
    }
}

extension View {
    /// System Settings has no button to hide its sidebar.
    @ViewBuilder func fixedSidebar() -> some View { if #available(macOS 14, *) { toolbar(removing: .sidebarToggle) } else { self } }
}
