import SwiftUI
import HomeOSKit

// MARK: - Appearance settings (same options as Android's AppearanceSettings)

/// Appearance mode selected by the user.
enum ThemeMode: String, CaseIterable, Identifiable {
    case dark, light, system
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dark: tr("Oscuro", "Dark")
        case .light: tr("Claro", "Light")
        case .system: tr("Sistema", "System")
        }
    }
    var colorScheme: ColorScheme? {
        switch self { case .dark: .dark; case .light: .light; case .system: nil }
    }
}

/// HomeOS accent options; semantic success/error colors stay independent.
enum AccentTheme: String, CaseIterable, Identifiable {
    case green, blue, red, yellow
    var id: String { rawValue }
    var title: String {
        switch self {
        case .green: tr("Verde", "Green")
        case .blue: tr("Azul", "Blue")
        case .red: tr("Rojo", "Red")
        case .yellow: tr("Amarillo", "Yellow")
        }
    }
    /// Bright tone (dark mode primary).
    var primary: Color {
        switch self {
        case .green: Color(hex: 0x3FB950)
        case .blue: Color(hex: 0x58A6FF)
        case .red: Color(hex: 0xF85149)
        case .yellow: Color(hex: 0xD29922)
        }
    }
    /// Deeper tone (light mode primary).
    var secondary: Color {
        switch self {
        case .green: Color(hex: 0x238636)
        case .blue: Color(hex: 0x1F6FEB)
        case .red: Color(hex: 0xDA3633)
        case .yellow: Color(hex: 0x9E6A03)
        }
    }
    var soft: Color {
        switch self {
        case .green: Color(hex: 0x2EA043)
        case .blue: Color(hex: 0x388BFD)
        case .red: Color(hex: 0xFF7B72)
        case .yellow: Color(hex: 0xE3B341)
        }
    }
}

/// Persisted appearance preferences (dark + green by default, like Android).
@MainActor
final class AppearanceStore: ObservableObject {
    @Published var mode: ThemeMode { didSet { defaults.set(mode.rawValue, forKey: Self.modeKey) } }
    @Published var accent: AccentTheme { didSet { defaults.set(accent.rawValue, forKey: Self.accentKey) } }
    private let defaults: UserDefaults
    private static let modeKey = "appearance.mode", accentKey = "appearance.accent"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mode = ThemeMode(rawValue: defaults.string(forKey: Self.modeKey) ?? "") ?? .dark
        accent = AccentTheme(rawValue: defaults.string(forKey: Self.accentKey) ?? "") ?? .green
    }
}

// MARK: - Palette

/// Every color a screen needs. Read it with `@Environment(\.palette) private var palette`.
struct Palette: Equatable {
    var dark: Bool
    var accent: Color
    var onAccent: Color
    var accentContainer: Color
    var background: Color
    var surface: Color
    var surfaceHigh: Color
    var surfaceVariant: Color
    var text: Color
    var textMuted: Color
    var outline: Color
    var error: Color

    var income: Color { StatusColors.success }
    var expense: Color { StatusColors.danger }

    static func make(accent: AccentTheme, dark: Bool) -> Palette {
        if dark {
            return Palette(
                dark: true, accent: accent.primary,
                onAccent: .white,
                accentContainer: accent.soft.opacity(0.20),
                background: Color(hex: 0x0D1117), surface: Color(hex: 0x161B22), surfaceHigh: Color(hex: 0x1C2128),
                surfaceVariant: Color(hex: 0x21262D), text: Color(hex: 0xF0F6FC), textMuted: Color(hex: 0x8B949E),
                outline: Color(hex: 0x30363D), error: Color(hex: 0xFF7B72))
        }
        return Palette(
            dark: false, accent: accent.secondary, onAccent: .white,
            accentContainer: accent.soft.opacity(0.15),
            background: Color(hex: 0xF6F8FA), surface: .white, surfaceHigh: Color(hex: 0xF6F8FA),
            surfaceVariant: Color(hex: 0xEAEEF2), text: Color(hex: 0x1F2328), textMuted: Color(hex: 0x636C76),
            outline: Color(hex: 0xD0D7DE), error: Color(hex: 0xCF222E))
    }

    static let standard = Palette.make(accent: .green, dark: true)
}

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette.standard }
extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

/// Semantic colors, independent of the accent (same values as Android's StatusColors).
enum StatusColors {
    static let success = Color(hex: 0x3FB950)
    static let warning = Color(hex: 0xD29922)
    static let danger = Color(hex: 0xF85149)
    static let info = Color(hex: 0x58A6FF)
    static let muted = Color(hex: 0x8B949E)
    private static let palette: [String: Color] = [
        "green": Color(hex: 0x3FB950), "blue": Color(hex: 0x58A6FF), "purple": Color(hex: 0xBC8CFF), "orange": Color(hex: 0xF0883E),
        "red": Color(hex: 0xF85149), "teal": Color(hex: 0x39C5CF), "brown": Color(hex: 0xB08800), "pink": Color(hex: 0xF778BA),
        "indigo": Color(hex: 0x7D8CFF), "cyan": Color(hex: 0x56D4DD), "gray": Color(hex: 0x8B949E),
    ]
    /// Named colors offered for categories ("green", "blue"…), in a stable order.
    static let names = ["green", "blue", "purple", "orange", "red", "teal", "brown", "pink", "indigo", "cyan", "gray"]
    static func of(_ name: String?) -> Color { name.flatMap { palette[$0] } ?? muted }
    /// Green below 80 %, yellow from 80 %, red from 100 %.
    static func ratio(_ r: Double) -> Color { r >= 1 ? danger : (r >= 0.8 ? warning : success) }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// Applies the palette, color scheme and tint for the chosen appearance.
struct ThemeRoot: ViewModifier {
    @ObservedObject var appearance: AppearanceStore
    @Environment(\.colorScheme) private var system

    func body(content: Content) -> some View {
        let dark = appearance.mode == .system ? system == .dark : appearance.mode == .dark
        let palette = Palette.make(accent: appearance.accent, dark: dark)
        content
            .environment(\.palette, palette)
            .tint(palette.accent)
            .foregroundStyle(palette.text)
            .background(palette.background.ignoresSafeArea())
            .preferredColorScheme(appearance.mode.colorScheme)
            .animation(.easeInOut(duration: 0.26), value: palette)
    }
}

extension View {
    func homeTheme(_ appearance: AppearanceStore) -> some View { modifier(ThemeRoot(appearance: appearance)) }
}
