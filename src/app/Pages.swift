// The pages. Every control is bound to one key of render.cfg or to one switch file.
import SwiftUI

extension Patch {
    func flag(_ key: String) -> Binding<Bool> { Binding(get: { self[key] != 0 }, set: { self.set(key, $0 ? 1 : 0) }) }
    func number(_ key: String) -> Binding<Double> { Binding(get: { self[key] }, set: { self.set(key, $0) }) }
    func power(_ s: Switch) -> Binding<Bool> { Binding(get: { self.isOn(s) }, set: { self.turn(s, on: $0) }) }
}

extension Patch.Problem {
    func text(_ t: Language) -> String {
        switch self {
        case .gpuError: t("GPU 오류로 업스케일을 껐습니다. 게임을 다시 시작하면 다시 작동합니다", "Upscaling was turned off after a GPU error. It works again after a restart of the game")
        case .stalled: t("업스케일이 여러 번 멈춰 껐습니다. 게임을 다시 시작하면 다시 작동합니다", "Upscaling stalled several times and was turned off. It works again after a restart of the game")
        case .gaveUp: t("업스케일이 계속 실패해 원래 방식으로 돌아갔습니다", "Upscaling kept failing, so the game went back to its own way of drawing")
        case .skipped: t("비정상 종료가 두 번 이어져 3D 최적화 없이 시작했습니다", "The game ended abnormally twice in a row, so it started without the 3D optimization")
        case .refused: t("MetalFX가 이 화면 크기를 거부해 업스케일이 쉬고 있습니다", "MetalFX refused this screen size, so upscaling is resting")
        case .crowdChanged: t("게임이 바뀌어 관중 최적화가 쉬고 있습니다", "The game has changed, so the crowd optimization is resting")
        case .pitchChanged: t("게임이 바뀌어 잔디 최적화가 쉬고 있습니다", "The game has changed, so the pitch optimization is resting")
        }
    }
}

struct SettingToggle: View {
    let title: String, detail: String, isOn: Binding<Bool>
    init(_ title: String, _ detail: String, isOn: Binding<Bool>) { self.title = title; self.detail = detail; self.isOn = isOn }
    var body: some View { Toggle(isOn: isOn) { Text(title); Text(detail) } }
}

struct SettingPicker: View {
    let title: String, detail: String, value: Binding<Double>, options: [(Double, String)], custom: (Double) -> String
    init(_ title: String, _ detail: String, value: Binding<Double>, options: [(Double, String)], custom: @escaping (Double) -> String) { self.title = title; self.detail = detail; self.value = value; self.options = options; self.custom = custom }
    var body: some View {
        Picker(selection: value) {
            ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            if !options.contains(where: { $0.0 == value.wrappedValue }) { Divider(); Text(custom(value.wrappedValue)).tag(value.wrappedValue) } // edited by hand
        } label: { Text(title); Text(detail) }
    }
}

/// Above the settings that do nothing right now, because the 3D module is switched off.
struct RenderOffNote: View {
    @EnvironmentObject private var patch: Patch
    @EnvironmentObject private var t: Language
    @EnvironmentObject private var nav: Navigation
    var body: some View {
        if !patch.renderOn {
            if !patch.installed {
                Section { LabeledContent { Button(t("설치하러 가기", "Show Install")) { nav.open(.patch) } } label: { Text(t("FM27 최적화가 설치되어 있지 않습니다", "FM27 Optimizer is not installed")); Text(t("설치하면 아래 설정이 작동합니다.", "The settings below work once it is installed.")) } }
            } else {
                Section { LabeledContent { Button(t("켜러 가기", "Show Switch")) { nav.open(.patch) } } label: { Text(patch.isOn(.all) ? t("3D 경기 최적화가 꺼져 있습니다", "3D match optimization is off") : t("FM27 최적화가 꺼져 있습니다", "FM27 Optimizer is off")); Text(t("켜면 아래 설정이 다시 작동합니다.", "The settings below work again once it is on.")) } }
            }
        }
    }
}

struct PatchPage: View {
    @EnvironmentObject private var patch: Patch
    @EnvironmentObject private var nav: Navigation
    @EnvironmentObject private var t: Language
    var body: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                    Text(Page.patch.title(t)).font(.title2.bold())
                    Text(t("게임 파일을 바꾸지 않고 게임과 함께 실행됩니다. 끄면 언제든 원래 게임으로 돌아갑니다.", "Runs alongside the game without changing its files. Turn it off at any time to go back to the original game.")).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            if !patch.installed {
                Section { step(t("FM27 최적화 설치", "Install FM27 Optimizer"), t("필요한 파일을 홈 폴더의 라이브러리에 넣습니다. 게임 파일은 바꾸지 않습니다.", "Puts the files it needs into the Library in your home folder. The game's files are not changed."), t("설치", "Install")) { patch.install() }.disabled(patch.parts == .unavailable) }
            } else {
                if patch.parts == .different { Section { step(t("이 앱의 버전으로 업데이트", "Update to the version in this app"), t("설정은 그대로 남습니다. 다음에 게임을 시작할 때 적용됩니다.", "Your settings stay as they are. It takes effect the next time the game starts."), t("업데이트", "Update")) { patch.install() } } }
                if !patch.steamOptionSet {
                    Section { step(t("Steam 시작 옵션 넣기", "Set the Steam launch option"), t("복사를 누르고, Steam 라이브러리에서 Football Manager 27을 우클릭한 뒤 속성 > 일반 > 시작 옵션에 붙여 넣으세요. 넣은 뒤에도 이 안내가 남아 있으면 Steam을 한 번 종료해 보세요.", "Click Copy, right-click Football Manager 27 in your Steam library, and paste it into Properties > General > Launch Options. If this note is still here afterwards, quit Steam once."), nav.copied ? t("복사됨", "Copied") : t("복사", "Copy")) { NSPasteboard.general.clearContents(); nav.copied = NSPasteboard.general.setString(Patch.steamOption, forType: .string) } }
                }
                switches
            }
            Section(t("상태", "Status")) {
                LabeledContent(t("게임", "Game"), value: patch.gameRunning ? t("실행 중", "Running") : t("꺼져 있음", "Not running"))
                LabeledContent(t("마지막 3D 경기", "Last 3D match")) { lastRun }
                LabeledContent(t("게임 버전", "Game version")) { version }
                LabeledContent(t("Steam 시작 옵션", "Steam launch option"), value: patch.steamOptionSet ? t("설정됨", "Set") : t("설정 안 됨", "Not set"))
            }
        }
        .alert(t("모든 설정을 기본값으로 되돌릴까요?", "Restore all settings to their defaults?"), isPresented: $nav.askReset) {
            Button(t("되돌리기", "Restore"), role: .destructive) { patch.reset() }
            Button(t("취소", "Cancel"), role: .cancel) {}
        } message: { Text(t("모든 페이지의 설정이 처음 상태로 돌아가고, 꺼 둔 스위치도 다시 켜집니다.", "The settings on every page go back to how they were at first, and switches you turned off are on again.")) }
    }
    private func step(_ title: String, _ detail: String, _ button: String, _ action: @escaping () -> Void) -> some View {
        LabeledContent { Button(button, action: action).buttonStyle(.borderedProminent) } label: { Text(title); Text(detail) }
    }
    @ViewBuilder private var switches: some View {
        Section {
            SettingToggle(t("FM27 최적화 사용", "Use FM27 Optimizer"), t("끄면 원본 게임 그대로 시작합니다.", "When off, the original game starts unchanged."), isOn: patch.power(.all))
        }
        Section {
            SettingToggle(t("전체 화면 해상도 보정", "Fullscreen resolution fix"), t("Retina 전체 화면에서 게임에서 고른 해상도 그대로 선명하게 보여 줍니다. 켜져 있으면 게임의 픽셀 밀도 설정은 나타나지 않습니다.", "Shows the game sharply at the resolution chosen in it, in fullscreen on Retina screens. While this is on, the game does not offer its Pixel Density setting."), isOn: patch.power(.fullscreen))
            SettingToggle(t("3D 경기 최적화", "3D match optimization"), t("화면, 경기장, 끊김과 발열의 설정을 모두 작동시킵니다.", "Runs everything under Display, Stadium, and Stutter & Heat."), isOn: patch.power(.render))
        } footer: { note(patch.restartNeeded ? t("게임이 켜져 있습니다. 바꾼 내용은 게임을 다시 시작하면 적용됩니다.", "The game is running. The change applies the next time it starts.") : t("이 화면의 스위치는 게임을 시작할 때 적용됩니다.", "These switches take effect when the game starts."), urgent: patch.restartNeeded) }
            .disabled(!patch.isOn(.all))
        Section {
            LabeledContent { Button(t("되돌리기…", "Restore…")) { nav.askReset = true }.disabled(patch.isDefault) } label: {
                Text(t("기본값으로 되돌리기", "Restore defaults"))
                Text(patch.isDefault ? t("지금 모든 설정이 기본값입니다.", "Everything is at its default right now.") : t("무엇을 바꿨는지 모르겠다면 누르세요. 모든 설정이 처음 상태로 돌아갑니다.", "Not sure what you changed? This puts every setting back to how it was at first."))
            }
        }
    }
    @ViewBuilder private var lastRun: some View {
        switch patch.lastRun {
        case .none: Text(t("기록 없음", "No record"))
        case .noMatch: Text(t("3D 경기 없음", "No 3D match"))
        case .working: Text(t("정상 작동", "Worked normally") + when)
        case .resting: VStack(alignment: .trailing) { Text(t("업스케일 쉼", "Upscaling rested") + when); Text(t("게임의 픽셀 밀도가 성능이었습니다", "The game's Pixel Density was set to Performance")).font(.caption) }
        case .problem(let p): VStack(alignment: .trailing) { Text(t("확인 필요", "Needs attention") + when).foregroundStyle(.red); Text(p.text(t)).font(.caption) }
        }
    }
    private var when: String { patch.lastRunDate.map { " (" + $0.formatted(.relative(presentation: .named).locale(t.locale)) + ")" } ?? "" }
    @ViewBuilder private var version: some View {
        let tested = Bundle.main.object(forInfoDictionaryKey: "FM27TestedGame") as? String
        if let v = patch.gameVersion { Text(v == tested || tested == nil ? v : v + t(" (시험하지 않은 버전)", " (not tested)")) } else { Text(t("찾지 못함", "Not found")) }
    }
}

struct ScreenPage: View {
    @EnvironmentObject private var patch: Patch
    @EnvironmentObject private var t: Language
    @EnvironmentObject private var nav: Navigation
    var body: some View {
        Form {
            RenderOffNote()
            if patch.upscaleRests { Section { LabeledContent { Button(t("켜러 가기", "Show Switch")) { nav.open(.patch) } } label: { Text(t("Retina 화면에서는 업스케일이 쉽니다", "Upscaling rests on Retina screens")); Text(t("게임의 픽셀 밀도가 성능이라 게임이 이미 절반 해상도로 그립니다. 품질로 바꾸거나 전체 화면 해상도 보정을 켜세요.", "The game's Pixel Density is set to Performance, so the game already draws at half resolution. Choose Quality there, or turn on the fullscreen resolution fix.")) } } }
            Section {
                SettingToggle(t("3D 화면 업스케일", "3D upscaling"), t("3D 경기만 낮은 해상도로 그린 뒤 MetalFX로 복원합니다. 메뉴와 글자는 원래 해상도 그대로입니다.", "Draws only the 3D match at a lower resolution and restores it with MetalFX. Menus and text keep their full resolution."), isOn: patch.flag("upscale"))
                Group {
                    SettingPicker(t("그리는 해상도", "Drawing resolution"), t("낮출수록 빠르고, 높일수록 선명합니다.", "Lower is faster, higher is sharper."), value: patch.number("scale"), options: [(0.67, t("선명하게 (67%)", "Sharper (67%)")), (0.6, t("기본 (60%)", "Default (60%)")), (0.5, t("빠르게 (50%)", "Faster (50%)"))]) { t("직접 입력한 값", "Custom") + " (\(Int(($0 * 100).rounded()))%)" }
                    SettingToggle(t("움직임 직접 계산", "Precise motion"), t("선수와 카메라의 움직임을 정확히 계산해 잔상을 줄입니다.", "Works out exactly how players and the camera move, to reduce ghosting."), isOn: patch.flag("motion"))
                }
                .disabled(patch["upscale"] == 0)
            } footer: { note(t("게임 중에 바꿔도 바로 적용됩니다.", "Changes apply right away, even during a match.")) }
                .disabled(!patch.renderOn)
        }
    }
}

struct StadiumPage: View {
    @EnvironmentObject private var patch: Patch
    @EnvironmentObject private var t: Language
    var body: some View {
        Form {
            RenderOffNote()
            Section(t("관중과 잔디", "Crowd and pitch")) {
                SettingToggle(t("관중 자세 재사용", "Reuse crowd poses"), t("관중의 자세를 미리 계산해 두고 다시 씁니다. 인원과 움직임은 그대로입니다.", "Works out the spectators' poses once and uses them again. Their number and movements stay the same."), isOn: patch.flag("crowd"))
                SettingToggle(t("잔디 계산 줄이기", "Simpler pitch calculations"), t("지금 경기에 쓰지 않는 계산(비, 눈 등)을 건너뜁니다. 화면은 그대로입니다.", "Skips what the current match does not need, such as rain or snow. The picture stays the same."), isOn: patch.flag("pitch"))
            }
            .disabled(!patch.renderOn)
            Section {
                SettingToggle(t("경기장 그림자 재사용", "Reuse stadium shadows"), t("움직이지 않는 그림자를 매번 다시 그리지 않습니다.", "Shadows that do not move are not drawn again every time."), isOn: patch.flag("shadowcache"))
                SettingToggle(t("조명탑 그림자 맞춤", "Match floodlight shadows"), t("조명탑 그림자의 품질을 게임의 그림자 옵션에 맞춥니다.", "Floodlight shadows follow the shadow quality chosen in the game."), isOn: patch.flag("softshadow"))
            } header: { Text(t("그림자", "Shadows")) } footer: { note(t("게임 중에 바꿔도 바로 적용됩니다.", "Changes apply right away, even during a match.")) }
                .disabled(!patch.renderOn)
        }
    }
}

struct PerformancePage: View {
    @EnvironmentObject private var patch: Patch
    @EnvironmentObject private var t: Language
    private func mb(_ v: Double) -> String { t("\(Int(v))MB", "\(Int(v)) MB") }
    var body: some View {
        Form {
            RenderOffNote()
            Section {
                SettingPicker(t("게임의 오류보고", "The game's error reporting"), t("경기 중 순간 끊김의 원인 중 하나입니다.", "One of the causes of brief stutters during a match."), value: patch.number("reports"), options: [(0, t("끔", "Off")), (1, t("몰리는 호출만 줄임", "Fewer calls")), (2, t("게임 원래대로", "As in the game"))]) { "\($0)" }
            } header: { Text(t("끊김", "Stutter")) } footer: { note(t("끄면 바로 적용됩니다. 끈 채로 시작한 게임에서 다시 켜려면 게임을 재시작해야 합니다.", "Turning it off applies right away. To turn it back on in a game started with it off, restart the game.")) }
                .disabled(!patch.renderOn)
            Section {
                SettingToggle(t("얼굴과 로고 보관", "Keep faces and logos"), t("화면에서 사라진 그림을 잠시 보관해 두고 다시 씁니다.", "Pictures that left the screen are kept for a while and used again."), isOn: Binding(get: { patch["imagecache"] > 0 }, set: { patch.set("imagecache", $0 ? 128 : 0) }))
                if patch["imagecache"] > 0 {
                    SettingPicker(t("보관할 크기", "Size"), t("클수록 메모리를 더 씁니다.", "A larger size uses more memory."), value: patch.number("imagecache"), options: [64, 128, 256, 512].map { ($0, mb($0)) }) { t("직접 입력한 값", "Custom") + " (" + mb($0) + ")" }
                }
            }
            .disabled(!patch.renderOn)
            Section {
                SettingPicker(t("30fps로 제한", "Limit to 30 fps"), t("3D 경기에만 적용됩니다. 맥이 달아올랐을 때 프레임이 들쭉날쭉한 것을 막습니다.", "3D matches only. Prevents an uneven frame rate when the Mac runs hot."), value: patch.number("hotcap"), options: [(0, t("안 함", "Never")), (1, t("맥이 달아오르면", "When the Mac is hot")), (2, t("항상", "Always"))]) { "\($0)" }
            } header: { Text(t("발열", "Heat")) } footer: { note(t("게임 중에 바꿔도 바로 적용됩니다.", "Changes apply right away, even during a match.")) }
                .disabled(!patch.renderOn)
        }
    }
}

struct AdvancedPage: View {
    @EnvironmentObject private var patch: Patch
    @EnvironmentObject private var nav: Navigation
    @EnvironmentObject private var t: Language
    var body: some View {
        Form {
            Section {
                SettingToggle(t("그림자 필터 생략 (HSM)", "Skip shadow filtering (HSM)"), t("결과가 뻔한 곳의 그림자 계산을 건너뜁니다. M4에서는 이득이 없었습니다.", "Skips shadow calculations where the result is obvious. Gave no gain on an M4."), isOn: patch.flag("hsm"))
            } header: { Text(t("실험", "Experimental")) } footer: { note(t("켜려면 게임을 다시 시작해야 합니다.", "Turning it on needs a restart of the game.")) }
                .disabled(!patch.renderOn)
            Section(t("파일", "Files")) {
                file(t("설정 파일", "Settings file"), "render.cfg", patch.configURL)
                file(t("마지막 실행 기록", "Log of the last run"), "render.log", patch.logURL)
                file(t("설치 폴더", "Install folder"), "~/Library/fm27_fsfix", patch.dir)
            }
            Section {
                LabeledContent { Button(t("제거…", "Uninstall…")) { nav.askRemove = true } } label: { Text(t("FM27 최적화 제거", "Uninstall FM27 Optimizer")); Text(t("설치한 파일을 지우고 원래 게임으로 돌아갑니다.", "Deletes the installed files and goes back to the original game.")) }
            }
            .disabled(!patch.installed)
        }
        .alert(t("Steam의 시작 옵션 칸을 비웠나요?", "Did you clear the Steam launch option?"), isPresented: $nav.askRemove) {
            Button(t("비웠음, 제거", "Yes, Uninstall"), role: .destructive) { patch.remove(); if !patch.installed { nav.open(.patch) } }
            Button(t("취소", "Cancel"), role: .cancel) {}
        } message: { Text(t("칸에 글자가 남아 있으면 제거한 뒤 게임이 시작되지 않습니다. 이 앱에서 바꾼 설정도 함께 지워집니다.", "If any text is left there, the game will not start after uninstalling. The settings you changed in this app are deleted too.")) }
    }
    private func file(_ name: String, _ detail: String, _ url: URL) -> some View {
        LabeledContent { Button(t("Finder에서 보기", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }.disabled(!FileManager.default.fileExists(atPath: url.path)) } label: { Text(name); Text(detail) }
    }
}

func note(_ s: String, urgent: Bool = false) -> some View {
    Text(s).font(.callout).foregroundStyle(urgent ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary)).frame(maxWidth: .infinity, alignment: .leading)
}
