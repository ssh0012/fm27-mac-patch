// English or Korean. Every text of the app is written in both languages where it is used: t("한국어", "English").
import Foundation

final class Language: ObservableObject {
    enum Code: String, CaseIterable { case en, ko
        var label: String { self == .en ? "EN" : "KR" }
    }
    /// Korean when that is the system's language, English for everybody else. A choice made here is kept where macOS keeps the language of a single app
    /// (System Settings > Language & Region > Applications), so the standard menus follow the next time the app is opened.
    @Published var code: Code { didSet { UserDefaults.standard.set([code.rawValue], forKey: "AppleLanguages") } }
    init() {
        code = Self.pick(Locale.preferredLanguages)
        // macOS would take the second system language for the standard menus when the first is neither of these two. For this run only, nothing is stored.
        let d = UserDefaults.standard, args = UserDefaults.argumentDomain
        d.setVolatileDomain(d.volatileDomain(forName: args).merging(["AppleLanguages": [code.rawValue]]) { $1 }, forName: args)
    }
    static func pick(_ preferred: [String]) -> Code { preferred.first.map { Locale.Language(identifier: $0).languageCode == .korean } == true ? .ko : .en }

    var locale: Locale { Locale(identifier: code.rawValue) }
    func callAsFunction(_ ko: String, _ en: String) -> String { code == .ko ? ko : en }
}
