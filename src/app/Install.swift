// Installing, updating and removing from inside the app, for people who download it ready to use.
// The same steps as fm27patch.sh. Contents/Resources/patch holds the finished parts; only files this patch creates are replaced or removed.
import CoreServices
import Foundation

struct Installer {
    enum State { case unavailable, missing, different, current }
    static let bundled = Bundle.main.resourceURL.map { $0.appendingPathComponent("patch", isDirectory: true) }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    private static let parts = ["fm27_fsfix.dylib", "render/fm27_render.dylib", "FM27Fix.app"]

    static let game = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/Steam/steamapps/common/Football Manager 27/fm.app")

    let payload: URL?, dir: URL
    private var f: FileManager { .default }
    private func place(_ part: String) -> URL { dir.appendingPathComponent(part) }

    var state: State {
        guard let payload else { return .unavailable }
        if !f.fileExists(atPath: place("FM27Fix.app").path) { return .missing }
        // The installed launcher also has the game's icon and a signature of its own, so only what it consists of is compared.
        let same = Self.parts.dropLast().allSatisfy { f.contentsEqual(atPath: payload.appendingPathComponent(($0 as NSString).lastPathComponent).path, andPath: place($0).path) }
            && ["Info.plist", "MacOS/FM27Fix", "Resources/en.lproj"].allSatisfy { let p = "FM27Fix.app/Contents/" + $0; return f.contentsEqual(atPath: payload.appendingPathComponent(p).path, andPath: place(p).path) }
        return same ? .current : .different
    }

    /// Also updates. Values in an existing render.cfg stay; it only gets the settings it does not know yet.
    func install() throws {
        guard let payload else { return }
        let stamp = DateFormatter(); stamp.locale = Locale(identifier: "en_US_POSIX"); stamp.dateFormat = "yyyyMMdd-HHmmss"
        let backup = place("backup_patch_" + stamp.string(from: Date())), staging = place(".installing")
        try f.createDirectory(at: place("render"), withIntermediateDirectories: true)
        try? f.removeItem(at: staging); defer { try? f.removeItem(at: staging) }
        try f.createDirectory(at: staging, withIntermediateDirectories: true)
        for p in Self.parts { let n = (p as NSString).lastPathComponent; try copy(payload.appendingPathComponent(n), to: staging.appendingPathComponent(n)) }
        addIcon(staging.appendingPathComponent("FM27Fix.app"))

        let shipped = try String(contentsOf: payload.appendingPathComponent("render.cfg"), encoding: .utf8), cfg = place("render/render.cfg")
        if var mine = try? String(contentsOf: cfg, encoding: .utf8) {
            let known = ConfigText(mine), new = ConfigText(shipped).lines.filter { l in l.first?.isLetter == true && l.contains("=") && known.value(String(l.prefix { $0 != "=" })) == nil }
            if !new.isEmpty { if !mine.isEmpty && !mine.hasSuffix("\n") { mine += "\n" }; try (mine + new.joined(separator: "\n") + "\n").write(to: cfg, atomically: true, encoding: .utf8) }
        } else { try shipped.write(to: cfg, atomically: true, encoding: .utf8) }

        // Moved, not overwritten: a game that is still running keeps its files. If anything fails, the old parts go back.
        var undo: [() -> Void] = []
        do {
            for p in Self.parts {
                let to = place(p), old = backup.appendingPathComponent(p)
                if f.fileExists(atPath: to.path) {
                    try f.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try f.moveItem(at: to, to: old); undo.append { try? f.removeItem(at: to); try? f.moveItem(at: old, to: to) }
                } else { undo.append { try? f.removeItem(at: to) } }
                try f.moveItem(at: staging.appendingPathComponent((p as NSString).lastPathComponent), to: to)
            }
        } catch { undo.reversed().forEach { $0() }; try? f.removeItem(at: backup); throw error }
        try? f.removeItem(at: place("render/unclean_exits")) // crashes of the old module do not count against the new one
        LSRegisterURL(place("FM27Fix.app") as CFURL, true) // or macOS keeps showing the old name and icon
    }

    /// Backups and anything else in the folder stay.
    func remove() throws {
        for n in ["FM27Fix.app", "fm27_fsfix.dylib", "fm27_fsfix.log", "steam_wrapper.log", "OFF", "OFF.fullscreen",
                  "render/fm27_render.dylib", "render/render.cfg", "render/render.log", "render/unclean_exits", "render/OFF"] where f.fileExists(atPath: place(n).path) { try f.removeItem(at: place(n)) }
        rmdir(place("render").path); rmdir(dir.path) // only when empty
    }

    /// The game's icon is not ours to give away, so it comes from the game on this Mac. Without it the launcher works all the same.
    private func addIcon(_ launcher: URL) {
        let icon = Self.game.appendingPathComponent("Contents/Resources/PlayerIcon.icns"), res = launcher.appendingPathComponent("Contents/Resources")
        guard f.fileExists(atPath: icon.path), (try? f.createDirectory(at: res, withIntermediateDirectories: true)) != nil, (try? copy(icon, to: res.appendingPathComponent("PlayerIcon.icns"))) != nil else { return }
        let sign = Process(); sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign"); sign.arguments = ["-f", "-s", "-", launcher.path]; sign.standardError = FileHandle.nullDevice
        if (try? sign.run()) != nil { sign.waitUntilExit() }
    }

    /// Contents and permissions only: the notes macOS keeps on a downloaded app do not belong on the parts it installs.
    private func copy(_ from: URL, to: URL) throws {
        var folder: ObjCBool = false
        if f.fileExists(atPath: from.path, isDirectory: &folder), folder.boolValue {
            try f.createDirectory(at: to, withIntermediateDirectories: false)
            for n in try f.contentsOfDirectory(atPath: from.path) { try copy(from.appendingPathComponent(n), to: to.appendingPathComponent(n)) }
        } else {
            try Data(contentsOf: from).write(to: to)
            if let mode = try f.attributesOfItem(atPath: from.path)[.posixPermissions] { try f.setAttributes([.posixPermissions: mode], ofItemAtPath: to.path) }
        }
    }
}
