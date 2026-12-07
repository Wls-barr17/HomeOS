import Foundation
import Combine

/// App languages. English is the default; Spanish is kept for users who prefer it.
public enum Lang: String, CaseIterable, Identifiable, Sendable {
    case en, es

    public var id: String { rawValue }
    public var code: String { rawValue }
    public var title: String { self == .en ? "English" : "Español" }
    public var locale: Locale { self == .en ? Locale(identifier: "en_US") : Locale(identifier: "es_CO") }

    public static func of(_ code: String?) -> Lang { Lang(rawValue: code ?? "") ?? .en }
}

/// Active UI language. Views observe `I18n.shared` and re-render when it changes.
public final class I18n: ObservableObject {
    public static let shared = I18n()
    @Published public private(set) var lang: Lang = .en
    private init() {}

    public func set(_ l: Lang) {
        if Thread.isMainThread { lang = l } else { DispatchQueue.main.sync { self.lang = l } }
    }

    public static var lang: Lang { shared.lang }
    public static var locale: Locale { shared.lang.locale }
}

/// Inline translation, Spanish first and English second, exactly as on Android: `tr("\(n) tareas", "\(n) tasks")`.
public func tr(_ es: String, _ en: String) -> String { I18n.lang == .es ? es : en }

/// "1 task" / "3 tasks". The number is included.
public func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
