import SwiftUI
import HomeOSKit

/// Auth screen or main shell, plus the toast host. Changing the language or the household currency
/// rebuilds the whole tree (`.id`) so every text re-renders, like Android's `key(currency, lang)`.
struct RootView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var appearance: AppearanceStore
    @ObservedObject private var i18n = I18n.shared
    @ObservedObject private var money = Money.shared

    var body: some View {
        ZStack {
            Group {
                if app.session == nil {
                    AuthScreen()
                        .transition(.opacity.combined(with: .scale(scale: 1.02)))
                } else {
                    MainShell()
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
            }
            .id("\(i18n.lang.code)-\(money.currency)")

            ToastOverlay(center: app.toasts)
                .padding(.bottom, app.session == nil ? 24 : 84)
        }
        .homeTheme(appearance)
        .environment(\.locale, i18n.lang.locale)
    }
}
