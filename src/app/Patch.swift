// What the settings app reads and writes: render.cfg, the switch files next to it, and the logs of the last run.
import Foundation
import Darwin

/// render.cfg as text. Lines are "key=value  # comment"; only the value changes, so comments and unknown lines survive.
struct ConfigText {
    private(set) var lines: [String]
    init(_ s: String) { lines = s.components(separatedBy: "\n"); if lines.last == "" { lines.removeLast() } }
    var text: String { lines.joined(separator: "\n") + "\n" }

    private static func key(of line: String) -> String? { // same rule as the render module: everything after # is a comment
        let p = line.prefix { $0 != "#" }.split(separator: "=", omittingEmptySubsequences: false)
        return p.count == 2 ? p[0].trimmingCharacters(in: .whitespaces) : nil
    }
    func value(_ key: String) -> Double? { // the last line wins, as in the module
        guard let l = lines.last(where: { Self.key(of: $0) == key }), let eq = l.firstIndex(of: "=") else { return nil }
        return Double(l[l.index(after: eq)...].prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces))
    }
    mutating func set(_ key: String, _ new: String) {
        var found = false
        for i in lines.indices where Self.key(of: lines[i]) == key {
            found = true
            let l = lines[i], eq = l.firstIndex(of: "=")!, rest = l[l.index(after: eq)...]
            let lead = rest.prefix { $0 == " " }, body = rest.dropFirst(lead.count), old = body.prefix { !" \t#\r".contains($0) }
            var tail = String(body.dropFirst(old.count)); let gap = tail.prefix { $0 == " " }.count, grow = new.count - old.count
            if gap > 0 { tail = String(repeating: " ", count: max(1, gap - grow)) + tail.dropFirst(gap) } // keep the comments in one column
            lines[i] = l[...eq] + lead + new + tail
        }
        if !found { lines.append("\(key)=\(new)") }
    }
}

final class Patch: ObservableObject {
    /// The module's own defaults, in the order of config/render.cfg
    static let defaults: [(key: String, value: Double)] = [("upscale", 1), ("scale", 0.6), ("motion", 1), ("shadowcache", 1), ("softshadow", 1), ("crowd", 1), ("pitch", 1), ("hsm", 0), ("reports", 0), ("imagecache", 128), ("hotcap", 0)]
    static let steamOption = NSHomeDirectory() + "/Library/fm27_fsfix/FM27Fix.app %command%"

    enum Switch: String, CaseIterable { case all = "OFF", fullscreen = "OFF.fullscreen", render = "render/OFF" } // the file exists = switched off
    enum LastRun: Equatable { case none, noMatch, working, resting, problem(Problem) }
    enum Problem { case gpuError, stalled, gaveUp, skipped, refused, crowdChanged, pitchChanged }

    let dir: URL
    @Published private(set) var values: [String: Double] = [:]
    @Published private(set) var off: Set<String> = []
    @Published private(set) var installed = false
    @Published private(set) var parts = Installer.State.unavailable // compared with the ones in this app
    @Published private(set) var gameRunning = false
    @Published private(set) var restartNeeded = false
    @Published private(set) var gameAtHalf = false // the game's own Pixel Density setting is on Performance
    @Published private(set) var lastRun = LastRun.none
    @Published private(set) var lastRunDate: Date?
    @Published private(set) var steamOptionSet = false
    @Published private(set) var gameVersion: String?
    @Published var failure: String?

    init() {
        // FM27_FIX_DIR: another folder to work on, for trying the app without touching the installed patch
        dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FM27_FIX_DIR"] ?? NSHomeDirectory() + "/Library/fm27_fsfix", isDirectory: true)
        refresh()
    }

    var configURL: URL { dir.appendingPathComponent("render/render.cfg") }
    var logURL: URL { dir.appendingPathComponent("render/render.log") }

    // MARK: settings

    subscript(_ key: String) -> Double { values[key] ?? Self.defaults.first { $0.key == key }?.value ?? 0 }

    func set(_ key: String, _ v: Double) { write([(key, v)]) }
    /// Everything as it was right after installing: the values and the switches.
    func reset() { for s in Switch.allCases where !isOn(s) { turn(s, on: true) }; write(Self.defaults.map { ($0.key, $0.value) }) }
    var isDefault: Bool { off.isEmpty && Self.defaults.allSatisfy { self[$0.key] == $0.value } }

    private func write(_ changes: [(String, Double)]) {
        do {
            var c = ConfigText((try? String(contentsOf: configURL, encoding: .utf8)) ?? "")
            for (k, v) in changes { c.set(k, v == v.rounded() ? String(Int(v)) : String(format: "%g", v)) }
            try FileManager.default.createDirectory(at: configURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try c.text.write(to: configURL, atomically: true, encoding: .utf8)
        } catch { failure = error.localizedDescription }
        refresh()
    }

    func isOn(_ s: Switch) -> Bool { !off.contains(s.rawValue) }
    func turn(_ s: Switch, on: Bool) {
        let u = dir.appendingPathComponent(s.rawValue), f = FileManager.default
        do {
            if on { if f.fileExists(atPath: u.path) { try f.removeItem(at: u) } } else { try Data().write(to: u) }
        } catch { failure = error.localizedDescription }
        refresh()
    }
    /// The settings in render.cfg only matter while the 3D module is loaded.
    var renderOn: Bool { installed && isOn(.all) && isOn(.render) }
    /// On Retina, Performance makes the game draw everything at half size, and the upscaler rests. The fullscreen fix keeps that setting from having any effect.
    var upscaleRests: Bool { renderOn && !isOn(.fullscreen) && gameAtHalf }

    // MARK: installing

    private var installer: Installer { Installer(payload: Installer.bundled, dir: dir) }
    func install() { change { try installer.install() } }
    func remove() { change { try installer.remove() } }
    private func change(_ work: () throws -> Void) {
        do { try work() } catch { failure = error.localizedDescription }
        refresh(); refreshSlow()
    }

    // MARK: state

    func refresh() {
        let f = FileManager.default
        func put<T: Equatable>(_ k: ReferenceWritableKeyPath<Patch, T>, _ v: T) { if self[keyPath: k] != v { self[keyPath: k] = v } } // no needless redraws
        let text = (try? String(contentsOf: configURL, encoding: .utf8)) ?? "", c = ConfigText(text)
        var v: [String: Double] = [:]; for d in Self.defaults { v[d.key] = c.value(d.key) }
        put(\.values, v)
        put(\.off, Set(Switch.allCases.map(\.rawValue).filter { f.fileExists(atPath: dir.appendingPathComponent($0).path) }))
        put(\.installed, f.fileExists(atPath: dir.appendingPathComponent("FM27Fix.app/Contents/MacOS/FM27Fix").path))
        put(\.gameRunning, Self.isGameRunning())
        put(\.restartNeeded, gameRunning && loadedAtStart() != expectedModules())
        put(\.gameAtHalf, Self.isGameAtHalf())
        readLog()
    }

    /// Things that do not change while the app is in front.
    func refreshSlow() {
        let s = installer.state; if s != parts { parts = s }
        let support = NSHomeDirectory() + "/Library/Application Support/Steam"
        let users = (try? FileManager.default.contentsOfDirectory(atPath: support + "/userdata")) ?? []
        steamOptionSet = users.contains { (try? String(contentsOfFile: support + "/userdata/\($0)/config/localconfig.vdf", encoding: .utf8))?.contains("fm27_fsfix/FM27Fix.app") ?? false }
        gameVersion = NSDictionary(contentsOfFile: support + "/steamapps/common/Football Manager 27/fm.app/Contents/Info.plist")?["CFBundleShortVersionString"] as? String
    }

    /// Performance = 1, Quality = 0. Not stored yet counts as Performance.
    private static func isGameAtHalf() -> Bool {
        let game = "com.SportsInteractive.FootballManager27" as CFString; CFPreferencesAppSynchronize(game)
        return (CFPreferencesCopyAppValue("LowResolutionModeKey" as CFString, game) as? Int ?? 1) != 0
    }

    private static func isGameRunning() -> Bool {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var b = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        return pids.prefix(max(n, 0)).contains { proc_pidpath($0, &b, UInt32(b.count)) > 0 && String(cString: b).hasSuffix("/fm.app/Contents/MacOS/Football Manager 27") }
    }

    private func expectedModules() -> [String] {
        guard isOn(.all) else { return [] }
        return (isOn(.fullscreen) ? ["fm27_fsfix.dylib"] : []) + (isOn(.render) ? ["fm27_render.dylib"] : [])
    }
    /// The launcher notes which modules it handed to the game: "patch: <a>:<b>", "patch: off", ...
    private func loadedAtStart() -> [String] {
        let log = (try? String(contentsOf: dir.appendingPathComponent("steam_wrapper.log"), encoding: .utf8)) ?? ""
        guard let l = log.components(separatedBy: "\n").last(where: { $0.hasPrefix("patch: ") }) else { return expectedModules() }
        return l.dropFirst(7).split(separator: ":").map { String($0.split(separator: "/").last ?? "") }.filter { $0.hasSuffix(".dylib") }
    }

    private var logStamp: Date?
    private func readLog() {
        let d = (try? FileManager.default.attributesOfItem(atPath: logURL.path))?[.modificationDate] as? Date
        if d == logStamp { return }; logStamp = d
        guard let d, let data = try? Data(contentsOf: logURL) else { lastRun = .none; lastRunDate = nil; return }
        let all = String(decoding: data, as: UTF8.self), run = all.range(of: " loaded (", options: .backwards).map { String(all[$0.lowerBound...]) } ?? all
        lastRunDate = d; lastRun = Self.judge(run)
    }
    static func judge(_ log: String) -> LastRun {
        let bad: [(String, Problem)] = [("GPU error", .gpuError), ("upscaling off until the next start", .stalled), ("giving up", .gaveUp),
            ("ended abnormally twice", .skipped), ("REFUSED", .refused)]
        for (mark, problem) in bad where log.contains(mark) { return .problem(problem) }
        // The game also has variants of these shaders that are left alone on purpose: only a problem when none of them was recognised.
        if log.contains("crowd's shaders are not the ones"), !log.contains("vertices posed for") { return .problem(.crowdChanged) }
        if log.contains("unknown pitch shader"), !log.contains("pitch shader for this match ready") { return .problem(.pitchChanged) }
        if log.contains("UPS: resting") { return .resting }
        return log.contains("match camera found") ? .working : .noMatch
    }
}
